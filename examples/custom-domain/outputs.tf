output "api_gateway_endpoint" {
  description = "Base URL of the API Gateway (the custom domain)."
  value       = module.octo_sts.api_gateway_endpoint
}

output "sts_domain" {
  description = "STS domain, the audience callers request tokens for."
  value       = module.octo_sts.sts_domain
}

output "sts_url" {
  description = "STS token exchange URL."
  value       = module.octo_sts.sts_url
}

output "webhook_url" {
  description = "Webhook URL to configure in the GitHub App settings."
  value       = module.octo_sts.webhook_url
}

output "webhook_secret" {
  description = "Webhook secret to configure in the GitHub App (auto-generated if not provided)."
  value       = module.octo_sts.webhook_secret
  sensitive   = true
}

output "custom_domain_regional_domain_name" {
  description = "Alias target for the hostname when DNS is managed elsewhere."
  value       = module.octo_sts.custom_domain_regional_domain_name
}

output "http_api_endpoint" {
  description = "URL of the legacy HTTP API while http_api_enabled is true."
  value       = module.octo_sts.http_api_endpoint
}
