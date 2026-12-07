terraform {
  required_version = ">= 1.3"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.53.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# -----------------------------------------------------------------------------
# Example: Serve Octo-STS on a custom domain with a post-quantum TLS policy.
#
# The ACM certificate must be in the same region as the API. With zone_id set,
# the module creates the Route 53 alias record. The domain becomes the STS
# domain, which callers pass as the `domain` input of the octo-sts action.
#
# When upgrading from the HTTP API, set http_api_enabled = true to keep the old
# API and accept its hostname as an audience until callers have moved.
# -----------------------------------------------------------------------------

module "octo_sts" {
  source = "../../"

  name = "octo-sts"

  github_app_config = {
    app_id      = var.github_app_id
    private_key = var.github_app_private_key
  }

  custom_domain_config = {
    domain_name     = var.domain_name
    certificate_arn = var.certificate_arn
    zone_id         = var.zone_id
  }

  http_api_enabled = var.http_api_enabled
}
