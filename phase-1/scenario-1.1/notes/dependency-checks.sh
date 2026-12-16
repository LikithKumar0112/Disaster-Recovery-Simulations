#!/usr/bin/env bash
#
# Scenario 1.1 - prove each row of dependency-matrix.md.
# Runs every check as the responder and saves the raw output as evidence.
# Some checks are EXPECTED to fail (AccessDenied); that failure is the evidence.

set -uo pipefail   # no -e: failing checks are results, not script errors

if [[ "${AWS_PROFILE:-}" != "responder" ]]; then
  echo "ERROR: run as the responder first:  export AWS_PROFILE=responder" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$SCRIPT_DIR/../evidence/dependency-checks.txt"
DR="ap-southeast-1"
PRIMARY="ap-south-1"

check() {
  local title="$1"
  shift
  {
    echo
    echo "=== $title"
    echo "--- $(date -u +%H:%M:%S) UTC: $*"
    "$@" 2>&1
    echo "--- exit code: $?"
  } | tee -a "$OUT"
}

echo "Dependency checks - $(date -u) - $(aws sts get-caller-identity --query Arn --output text)" | tee "$OUT"

# shellcheck disable=SC2016  # backticks are JMESPath literals, not shell
check "1 Network: VPCs in Singapore" \
  aws ec2 describe-vpcs --region "$DR" \
  --query 'Vpcs[].[VpcId,CidrBlock,Tags[?Key==`Name`]|[0].Value]' --output text

check "2 Compute: ECS clusters in Singapore" \
  aws ecs list-clusters --region "$DR"

check "3a Container image: Singapore ECR" \
  aws ecr describe-images --region "$DR" --repository-name octabyte-assignment-dr

check "3b Container image: Mumbai ECR" \
  aws ecr describe-images --region "$PRIMARY" --repository-name octabyte-assignment-ecr-repo

check "4 Secrets: Singapore Secrets Manager" \
  aws secretsmanager list-secrets --region "$DR" --query 'SecretList[].Name'

check "5 Database: snapshots in Singapore" \
  aws rds describe-db-snapshots --region "$DR" --snapshot-type manual \
  --query 'DBSnapshots[].[DBSnapshotIdentifier,OriginalSnapshotCreateTime,Status]' --output text

check "6 Object storage: S3 buckets" \
  aws s3 ls

check "7 DNS: api record in Route 53" \
  aws route53 list-resource-record-sets --hosted-zone-id Z05160452TVCRLHPWGEY6 \
  --query "ResourceRecordSets[?Name=='api.octabyte-drlab.test.']"

check "8a Terraform state: state bucket (ap-south-1)" \
  aws s3 ls s3://octabyte-tfstate/ --region "$PRIMARY"

check "8b Terraform state: can we plan the DR environment?" \
  terraform -chdir="$SCRIPT_DIR/../../../Terraform/envs/dr" plan -input=false -lock=false -no-color

check "9 IAM: DR ECS roles" \
  aws iam list-roles --query "Roles[?starts_with(RoleName,'octabyte-dr')].RoleName"

echo
echo "Saved to $OUT"
