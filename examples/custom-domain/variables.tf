variable "aws_region" {
  description = "AWS region to deploy resources into."
  type        = string
  default     = "us-east-1"
}

variable "github_app_id" {
  description = "GitHub App ID."
  type        = string
}

variable "github_app_private_key" {
  description = "GitHub App private key in PEM format."
  type        = string
  sensitive   = true
}

variable "domain_name" {
  description = "Hostname for the STS, e.g. sts.example.com."
  type        = string
}

variable "certificate_arn" {
  description = "ARN of an ACM certificate for the hostname, in aws_region."
  type        = string
}

variable "zone_id" {
  description = "Route 53 hosted zone ID for the alias record. Leave empty to manage DNS elsewhere."
  type        = string
  default     = ""
}

variable "http_api_enabled" {
  description = "Keep the legacy HTTP API while callers move to the custom domain."
  type        = bool
  default     = false
}
