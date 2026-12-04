variable "aws_region" {
  description = "AWS region to deploy resources into."
  type        = string
  default     = "us-east-1"
}

variable "github_org" {
  description = "GitHub organization to create the GitHub App under. Leave empty for a personal account."
  type        = string
  default     = ""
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
