data "aws_caller_identity" "current" {}

# ECR

resource "aws_ecr_repository" "octabyte_assignment" {
  name                 = "${var.project}-ecr-repo"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
  tags = {
    Name = "${var.project}-ecr-repo"
  }
}
resource "aws_ecr_lifecycle_policy" "octabyte_assignment" {
  repository = aws_ecr_repository.octabyte_assignment.name

  policy = <<EOF
{
  "rules": [
    {
      "rulePriority": 1,
      "description": "Expire untagged images older than 30 days",
      "selection": {
        "tagStatus": "untagged",
        "countType": "sinceImagePushed",
        "countUnit": "days",
        "countNumber": 30
      },
      "action": {
        "type": "expire"
      }
    },
    {
    "rulePriority": 2,
      "description": "keep only the last 20 tagged images",
      "selection": {
        "tagStatus": "tagged",
        "tagPrefixList": ["staging-", "production-", "shared-"],
        "countType": "imageCountMoreThan",
        "countNumber": 20
      },
      "action": {
        "type": "expire"
      }
    }
  ]
}
EOF
}

#Github OIDC

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

resource "aws_iam_role" "deploy" {
  for_each = toset(["staging", "production"])
  name     = "${var.project}-github-deploy-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:${var.github_organization}/${var.github_repository}:environment:${each.key}"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "deploy" {
  for_each = aws_iam_role.deploy
  name     = "${var.project}-deploy-permissions"
  role     = each.value.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "EcrPushPull"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:BatchGetImage",
        ]
        Resource = aws_ecr_repository.octabyte_assignment.arn
      },
      {
        Sid    = "EcsDeploy"
        Effect = "Allow"
        Action = [
          "ecs:DescribeTaskDefinition",
          "ecs:RegisterTaskDefinition",
          "ecs:UpdateService",
          "ecs:DescribeServices",
        ]
        Resource = "*"
      },
      {
        Sid      = "PassEcsRoles"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project}-${each.key}-ecs-*"
      },
    ]
  })
}

# Cost guardrails (assignment pack 0.2): monthly account-wide budgets.
# Each alerts at 80% of actual spend and at 100% of forecasted spend.
resource "aws_budgets_budget" "lab_guardrail" {
  for_each = toset([for l in var.budget_limits_usd : tostring(l)])

  name         = "${var.project}-lab-budget-usd-${each.key}"
  budget_type  = "COST"
  limit_amount = each.key
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }
}

# Incident-responder role (assignment pack 9.1).
# Scenario 1.1 is executed while working ONLY as this role. The fault injection
# attaches a region-deny inline policy to it (see phase-1/scenario-1.1/chaos),
# so it is deliberately separate from the admin/workstation identity.
resource "aws_iam_role" "incident_responder" {
  name                 = "${var.project}-incident-responder"
  description          = "DR lab incident responder. Assumed from the workstation role."
  max_session_duration = 3600 # role chaining from an instance role is capped at 1 h anyway

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = var.responder_trusted_role_arns }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

# Broad rights: the responder must be able to rebuild network, IAM, ECS, RDS,
# ALB and DNS in the DR region from Terraform.
resource "aws_iam_role_policy_attachment" "incident_responder_admin" {
  role       = aws_iam_role.incident_responder.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# Guard: an explicit Deny beats AdministratorAccess. Stops the responder from
# removing the injected region-deny policy (or editing the workstation role),
# which would make the simulation meaningless.
resource "aws_iam_role_policy" "incident_responder_self_protection" {
  name = "deny-self-and-admin-role-modification"
  role = aws_iam_role.incident_responder.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DenyEditingResponderAndAdminRoles"
        Effect = "Deny"
        Action = [
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:UpdateAssumeRolePolicy",
          "iam:PutRolePermissionsBoundary",
          "iam:DeleteRolePermissionsBoundary",
          "iam:UpdateRole",
          "iam:DeleteRole",
          "iam:TagRole",
          "iam:UntagRole",
        ]
        Resource = concat(
          [aws_iam_role.incident_responder.arn],
          var.responder_trusted_role_arns,
        )
      }
    ]
  })
}
