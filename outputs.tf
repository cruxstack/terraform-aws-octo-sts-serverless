# ================================================================== lambda ===

output "lambda_sts_function_arn" {
  description = "ARN of the STS Lambda function"
  value       = try(aws_lambda_function.sts[0].arn, null)
}

output "lambda_sts_function_name" {
  description = "Name of the STS Lambda function"
  value       = try(aws_lambda_function.sts[0].function_name, null)
}

output "lambda_sts_function_qualified_arn" {
  description = "Qualified ARN of the STS Lambda function"
  value       = try(aws_lambda_function.sts[0].qualified_arn, null)
}

output "lambda_sts_function_invoke_arn" {
  description = "Invoke ARN of the STS Lambda function"
  value       = try(aws_lambda_function.sts[0].invoke_arn, null)
}

output "lambda_webhook_function_arn" {
  description = "ARN of the Webhook Lambda function"
  value       = try(aws_lambda_function.webhook[0].arn, null)
}

output "lambda_webhook_function_name" {
  description = "Name of the Webhook Lambda function"
  value       = try(aws_lambda_function.webhook[0].function_name, null)
}

output "lambda_webhook_function_qualified_arn" {
  description = "Qualified ARN of the Webhook Lambda function"
  value       = try(aws_lambda_function.webhook[0].qualified_arn, null)
}

output "lambda_webhook_function_invoke_arn" {
  description = "Invoke ARN of the Webhook Lambda function"
  value       = try(aws_lambda_function.webhook[0].invoke_arn, null)
}

# --------------------------------------------------------------------- iam ---

output "lambda_role_arn" {
  description = "ARN of the IAM role used by Lambda functions"
  value       = try(aws_iam_role.lambda[0].arn, null)
}

output "lambda_role_name" {
  description = "Name of the IAM role used by Lambda functions"
  value       = try(aws_iam_role.lambda[0].name, null)
}

# --------------------------------------------------------------- cloudwatch ---

output "cloudwatch_log_group_sts_name" {
  description = "Name of the CloudWatch Log Group for STS Lambda"
  value       = try(aws_cloudwatch_log_group.sts[0].name, null)
}

output "cloudwatch_log_group_sts_arn" {
  description = "ARN of the CloudWatch Log Group for STS Lambda"
  value       = try(aws_cloudwatch_log_group.sts[0].arn, null)
}

output "cloudwatch_log_group_webhook_name" {
  description = "Name of the CloudWatch Log Group for Webhook Lambda"
  value       = try(aws_cloudwatch_log_group.webhook[0].name, null)
}

output "cloudwatch_log_group_webhook_arn" {
  description = "ARN of the CloudWatch Log Group for Webhook Lambda"
  value       = try(aws_cloudwatch_log_group.webhook[0].arn, null)
}

# -------------------------------------------------------------- api gateway ---

output "api_gateway_id" {
  description = "ID of the API Gateway REST API"
  value       = try(aws_api_gateway_rest_api.this[0].id, null)
}

output "api_gateway_arn" {
  description = "ARN of the API Gateway REST API"
  value       = try(aws_api_gateway_rest_api.this[0].arn, null)
}

output "api_gateway_endpoint" {
  description = "Base URL of the API Gateway REST API: the custom domain URL when set, otherwise the stage invoke URL"
  value       = local.api_base_url
}

output "api_gateway_execution_arn" {
  description = "Execution ARN of the API Gateway REST API"
  value       = try(aws_api_gateway_rest_api.this[0].execution_arn, null)
}

output "custom_domain_regional_domain_name" {
  description = "Regional domain name to alias the custom domain to when DNS is managed elsewhere"
  value       = try(aws_api_gateway_domain_name.this[0].regional_domain_name, null)
}

output "custom_domain_regional_zone_id" {
  description = "Hosted zone ID of the custom domain's regional domain name"
  value       = try(aws_api_gateway_domain_name.this[0].regional_zone_id, null)
}

output "http_api_endpoint" {
  description = "Base URL of the legacy API Gateway HTTP API (only when http_api_enabled is true)"
  value       = try(aws_apigatewayv2_api.this[0].api_endpoint, null)
}

output "sts_url" {
  description = "Full URL for STS token exchange endpoint"
  value       = try("${local.api_base_url}/sts/exchange", null)
}

output "webhook_url" {
  description = "Full webhook URL to configure in GitHub App settings"
  value       = try("${local.api_base_url}/webhook", null)
}

output "webhook_secret" {
  description = "Webhook secret to configure in GitHub App (generated if not provided)"
  value       = try(local.github_webhook_secret, null)
  sensitive   = true
}

# ---------------------------------------------------------------- sts domain ---

output "sts_domain" {
  description = "The STS domain used for audience validation"
  value       = local.sts_domain
}

output "sts_additional_domains" {
  description = "More domains accepted as the token audience, including the legacy HTTP API hostname while http_api_enabled is true"
  value       = local.sts_additional_domains
}

# ---------------------------------------------------------------- installer ---

output "setup_url" {
  description = "URL for the setup wizard (only available when installer is enabled)"
  value       = var.installer_config.enabled ? try("${local.api_base_url}/setup", null) : null
}

output "healthz_url" {
  description = "URL for health check endpoint"
  value       = try("${local.api_base_url}/healthz", null)
}
