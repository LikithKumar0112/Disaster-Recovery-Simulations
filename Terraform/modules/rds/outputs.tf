output "db_endpoint" {
  value = aws_db_instance.this.endpoint
}

output "db_address" {
  value = aws_db_instance.this.address
}

output "db_port" {
  value = aws_db_instance.this.port
}

output "db_name" {
  value = aws_db_instance.this.db_name
}

output "db_instance_identifier" {
  value = aws_db_instance.this.identifier
}

output "master_user_secret_arn" {
  description = "RDS managed master user secret ARN"
  value       = try(aws_db_instance.this.master_user_secret[0].secret_arn, null)
}

output "db_username" {
  value = aws_db_instance.this.username
}
