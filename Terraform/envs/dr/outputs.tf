# App-tier outputs are null while dr_app_stack_enabled = false.

output "alb_url" {
  value = var.dr_app_stack_enabled ? "http://${module.alb[0].alb_dns_name}" : null
}

output "ecs_cluster_name" {
  value = one(module.ecs[*].cluster_name)
}

output "ecs_service_name" {
  value = one(module.ecs[*].service_name)
}

output "task_definition_family" {
  value = one(module.ecs[*].task_definition_family)
}

output "rds_endpoint" {
  value = one(module.rds[*].db_address)
}

output "db_secret_arn" {
  value = one(module.rds[*].master_user_secret_arn)
}

output "application_dashboard_url" {
  value = one(module.monitoring[*].application_dashboard_url)
}

output "infrastructure_dashboard_url" {
  value = one(module.monitoring[*].infrastructure_dashboard_url)
}
