# terraform-aws-octo-sts-serverless

This Terraform module deploys [Octo-STS](https://github.com/octo-sts/app) to AWS
Lambda with an API Gateway REST API for webhook handling and token exchange.

## Features

- **Serverless Deployment** - Runs on AWS Lambda with an API Gateway REST API
- **Post-Quantum TLS** - The REST API and its custom domain default to the
  `SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09` security policy, which negotiates
  hybrid post-quantum key exchange (X25519MLKEM768)
- **Custom Domain** - Optional regional custom domain with a Route 53 alias
  record
- **Cost Optimized** - Uses ARM64 architecture by default for better
  price/performance
- **SSM Integration** - Environment variables can reference SSM Parameter Store
  ARNs for automatic resolution at runtime
- **Separate Functions** - STS and Webhook services run as separate Lambda
  functions for independent scaling
- **Setup Wizard** - Built-in web UI to create and configure your GitHub App
  automatically
- **Health Checks** - `/healthz` endpoint for load balancer and monitoring
  integration

## Architecture

```
                                    +------------------+
                                    |   GitHub App     |
                                    +--------+---------+
                                             |
                                             | Webhooks / OAuth
                                             v
                                  +----------+---------+
                                  |    API Gateway     |
                                  |    REST API        |
                                  +----------+---------+
                                             |
        +------------------------------------+---------------------------+
        |                                    |                           |
        |  /sts/*                            |  /webhook                 |  /setup/*
        |  /{proxy+}                         |  /healthz                 |  /callback
        |                                    |  /                        |
        v                                    v                           |
+-------+--------+                  +--------+--------+                  |
| Lambda (STS)   |                  | Lambda (Webhook)|<-----------------+
| Token Exchange |                  | + Installer     |
+-------+--------+                  +--------+--------+
        |                                    |
        +----------------+-------------------+
                         |
                         v
                  +------+------+
                  |  GitHub API |
                  +-------------+
                         |
                         v
               +---------+---------+
               | SSM Parameter     |
               | Store (secrets)   |
               +-------------------+
```

## Usage

### Quick Start with Setup Wizard (Recommended)

The easiest way to get started is using the built-in setup wizard. This deploys
the infrastructure first, then guides you through creating the GitHub App via a
web UI. The wizard needs a custom domain (see
[With a Custom Domain](#with-a-custom-domain)).

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.0.0"

  name = "octo-sts"

  # Point to SSM parameters (will be created by the setup wizard)
  github_app_config = {
    app_id         = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/prod/GITHUB_APP_ID"
    private_key    = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/prod/GITHUB_APP_PRIVATE_KEY"
    webhook_secret = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/prod/GITHUB_WEBHOOK_SECRET"
  }

  custom_domain_config = {
    domain_name     = "sts.example.com"
    certificate_arn = "arn:aws:acm:us-east-1:123456789:certificate/..."
    zone_id         = "Z0123456789"
  }

  # Enable the setup wizard
  installer_config = {
    enabled              = true
    ssm_parameter_prefix = "/octo-sts/prod/"
  }

  # Grant Lambda access to SSM parameters
  ssm_parameter_arns = [
    "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/prod/*"
  ]
}

output "setup_url" {
  value = module.octo_sts.setup_url
}
```

After `terraform apply`:

1. Open the `setup_url` output in your browser
2. Follow the wizard to create your GitHub App
3. Install the GitHub App on your organization(s)
4. Optionally disable the installer by setting
   `installer_config.enabled = false` and redeploying

### Basic Usage (Pre-existing GitHub App)

If you already have a GitHub App configured:

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.0.0"

  name = "octo-sts"

  github_app_config = {
    app_id      = "123456"
    private_key = var.github_app_private_key
    # webhook_secret is auto-generated if not provided
  }

  sts_config = {
    domain = ""  # Empty = use the custom domain, else the API Gateway endpoint hostname
  }
}
```

### With a Custom Domain

The REST API's invoke URL includes its stage (`/default`), so the
[octo-sts action](https://github.com/octo-sts/action), which calls
`https://<domain>/sts/exchange`, and the setup wizard, which builds its callback
URL from the request host, need a custom domain. The ACM certificate must be in
the module's region. With `zone_id` set, the module creates the Route 53 alias
record; otherwise point the hostname at the `custom_domain_regional_domain_name`
output.

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.0.0"

  name = "octo-sts"

  github_app_config = {
    app_id      = "123456"
    private_key = var.github_app_private_key
  }

  custom_domain_config = {
    domain_name     = "sts.example.com"
    certificate_arn = "arn:aws:acm:us-east-1:123456789:certificate/..."
    zone_id         = "Z0123456789"
  }
}
```

With a custom domain the `execute-api` endpoint is disabled and the domain is
the STS domain (the token audience) unless `sts_config.domain` is set.

### With SSM Parameter Store

Store secrets in SSM Parameter Store and reference them by ARN:

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.0.0"

  name = "octo-sts"

  github_app_config = {
    app_id      = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/GITHUB_APP_ID"
    private_key = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/GITHUB_APP_PRIVATE_KEY"
  }

  # Grant Lambda access to SSM parameters
  ssm_parameter_arns = [
    "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/*"
  ]
}
```

## Inputs

| Name                           | Description                    | Type           | Default    | Required |
| ------------------------------ | ------------------------------ | -------------- | ---------- | :------: |
| `name`                         | Name for the resources         | `string`       | n/a        |   yes    |
| `github_app_config`            | GitHub App configuration       | `object`       | n/a        |   yes    |
| `sts_config`                   | STS service configuration      | `object`       | `{}`       |    no    |
| `webhook_config`               | Webhook service configuration  | `object`       | `{}`       |    no    |
| `installer_config`             | Setup wizard configuration     | `object`       | `{}`       |    no    |
| `lambda_config`                | Lambda function configuration  | `object`       | `{}`       |    no    |
| `lambda_log_retention_days`    | CloudWatch log retention       | `number`       | `30`       |    no    |
| `lambda_environment_variables` | Additional env vars            | `map(string)`  | `{}`       |    no    |
| `api_gateway_config`           | API Gateway configuration      | `object`       | `{}`       |    no    |
| `custom_domain_config`         | Custom domain for the REST API | `object`       | `{}`       |    no    |
| `http_api_enabled`             | Keep the legacy HTTP API       | `bool`         | `false`    |    no    |
| `ssm_parameter_arns`           | SSM Parameter ARNs for Lambda  | `list(string)` | `[]`       |    no    |
| `distro_repo`                  | Distros repository URL         | `string`       | (default)  |    no    |
| `distro_version`               | Distros version to deploy      | `string`       | `"latest"` |    no    |
| `force_rebuild_id`             | Force rebuild Lambda artifacts | `string`       | `""`       |    no    |
| `api_gateway_cors_config`      | CORS configuration             | `object`       | `{}`       |    no    |
| `kms_key_arn`                  | KMS key for CloudWatch Logs    | `string`       | `null`     |    no    |

### GitHub App Config

```hcl
github_app_config = {
  app_id         = string  # GitHub App ID (required when installer disabled)
  private_key    = string  # GitHub App private key PEM (required when installer disabled) - can be SSM ARN
  webhook_secret = string  # Webhook secret (optional) - auto-generated if not provided
}
```

When `installer_config.enabled = true`, these values can be omitted as
credentials will be created via the setup wizard and stored in SSM.

### STS Config

```hcl
sts_config = {
  domain             = string        # Domain for audience validation (optional). If empty, uses the custom domain, else the API Gateway endpoint hostname
  additional_domains = list(string)  # More domains accepted as the audience (optional), such as a previous hostname while callers move
  org_policy_repo    = string        # Repository holding org-scoped trust policies (optional). If empty, uses `.github`
  policy_dir         = string        # Directory holding trust policies (optional). If empty, uses `.github/chainguard`
  allowed_issuers    = list(string)  # OIDC issuers allowed to exchange tokens (optional). If empty, any issuer a policy names
  require_app_pin    = bool          # Refuse policies that don't pin this app with `app` or `app_pattern` (default: false)
}
```

`additional_domains` are passed to the STS as `STS_ADDITIONAL_DOMAINS`. They
only apply to trust policies that set neither `audience` nor `audience_pattern`.
While `http_api_enabled` is true, the legacy HTTP API hostname is added
automatically.

### Webhook Config

```hcl
webhook_config = {
  organization_filter = string  # Comma-separated list of orgs to process (optional). Empty means process all.
}
```

### Installer Config

```hcl
installer_config = {
  enabled              = bool    # Enable the setup wizard (default: false)
  ssm_parameter_prefix = string  # SSM prefix, e.g., "/octo-sts/prod/"
                                 # (required when enabled)
  kms_key_id           = string  # KMS key for SSM encryption (optional)
  github_url           = string  # GitHub URL for GHES
                                 # (default: "https://github.com")
  github_org           = string  # Organization to create app under (optional)
}
```

When the installer is enabled:

- `/setup` serves the setup wizard UI
- `/callback` handles GitHub OAuth redirects after app creation
- `/` redirects to `/setup` until the GitHub App is configured
- Credentials are automatically saved to SSM Parameter Store

**Disabling the installer:** After setup is complete, set
`installer_config.enabled = false` and redeploy, keeping `ssm_parameter_prefix`
set. This removes the `/setup` and `/callback` routes and the SSM write
permission, and the Lambdas keep reading the stored credentials from the prefix
(unless `github_app_config.app_id` is set).

The success page's "Disable Installer" button only sets
`GITHUB_APP_INSTALLER_ENABLED=false` in SSM, which stops `/` from redirecting to
`/setup`. `/callback` stays reachable and still saves the credentials for any
app-manifest code it receives, so prefer the Terraform setting.

### Lambda Config

```hcl
lambda_config = {
  memory_size                    = number  # Memory in MB (default: 256)
  timeout                        = number  # Timeout in seconds (default: 30)
  runtime                        = string  # Runtime (default: "provided.al2023")
  architecture                   = string  # CPU arch (default: "arm64")
  reserved_concurrent_executions = number  # Reserved concurrency (default: -1)
}
```

### API Gateway Config

```hcl
api_gateway_config = {
  enabled              = bool    # Enable API Gateway (default: true)
  stage_name           = string  # Stage of the legacy HTTP API (default: "$default"). The REST API stage is `default`
  security_policy      = string  # TLS security policy for the REST API and custom domain
                                 # (default: "SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09")
  endpoint_access_mode = string  # BASIC or STRICT (default: "BASIC")
}
```

The REST API sends every request body to the Lambdas base64 encoded
(`binaryMediaTypes = ["*/*"]`), which the Lambda code decodes. Stage throttling
is left at the account defaults and execution logging is off.

REST API access logs need the region's API Gateway account settings to name a
CloudWatch Logs role (`aws_api_gateway_account`). HTTP APIs did not, so set it
before upgrading if the region has none, or creating the stage fails.

### Custom Domain Config

```hcl
custom_domain_config = {
  domain_name     = string  # Hostname, e.g. "sts.example.com" (optional)
  certificate_arn = string  # ACM certificate ARN in the module's region (required with domain_name)
  zone_id         = string  # Route 53 hosted zone ID for an alias record (optional)
}
```

The domain uses the `api_gateway_config` security policy and endpoint access
mode and maps to the REST API stage without a base path.

### API Gateway CORS Config

Applies to the legacy HTTP API only. The REST API sends preflight requests to
the Lambdas and sets no CORS headers; Octo-STS is not called from browsers.

```hcl
api_gateway_cors_config = {
  allow_origins = list(string)  # Allowed origins (default: ["*"])
  allow_methods = list(string)  # Allowed HTTP methods
                                # (default: ["POST", "GET", "OPTIONS"])
  allow_headers = list(string)  # Allowed headers (see variables.tf)
  max_age       = number        # Preflight cache max age (default: 300)
}
```

## Outputs

| Name                                 | Description                                           |
| ------------------------------------ | ----------------------------------------------------- |
| `api_gateway_endpoint`               | Base URL of the REST API (custom domain or stage URL) |
| `api_gateway_id`                     | ID of the REST API                                    |
| `api_gateway_arn`                    | ARN of the REST API                                   |
| `api_gateway_execution_arn`          | Execution ARN of the REST API                         |
| `custom_domain_regional_domain_name` | Alias target for the custom domain                    |
| `custom_domain_regional_zone_id`     | Hosted zone ID of the alias target                    |
| `http_api_endpoint`                  | Legacy HTTP API URL (when enabled)                    |
| `webhook_url`                        | Webhook URL for GitHub App settings                   |
| `sts_url`                            | URL for STS token exchange endpoint                   |
| `sts_domain`                         | STS domain for audience validation                    |
| `sts_additional_domains`             | Other accepted audience domains                       |
| `webhook_secret`                     | Webhook secret (generated if not set)                 |
| `setup_url`                          | Setup wizard URL (when enabled)                       |
| `healthz_url`                        | Health check endpoint URL                             |
| `lambda_sts_function_arn`            | ARN of the STS Lambda function                        |
| `lambda_sts_function_name`           | Name of the STS Lambda function                       |
| `lambda_webhook_function_arn`        | ARN of the Webhook Lambda function                    |
| `lambda_webhook_function_name`       | Name of the Webhook Lambda function                   |
| `lambda_role_arn`                    | ARN of the IAM role for Lambda                        |
| `lambda_role_name`                   | Name of the IAM role for Lambda                       |

## API Endpoints

| Route             | Method | Lambda  | Description                            |
| ----------------- | ------ | ------- | -------------------------------------- |
| `/sts/{proxy+}`   | ANY    | STS     | Token exchange service routes          |
| `/webhook`        | ANY    | Webhook | GitHub webhook endpoint                |
| `/healthz`        | GET    | Webhook | Health check endpoint                  |
| `/setup`          | GET    | Webhook | Setup wizard UI (when enabled)         |
| `/setup/{proxy+}` | ANY    | Webhook | Setup wizard sub-routes (when enabled) |
| `/callback`       | GET    | Webhook | GitHub OAuth callback (when enabled)   |
| `/`               | GET    | Webhook | Root (redirects to /setup or 404)      |
| `/{proxy+}`       | ANY    | STS     | Catch-all fallback to STS              |

## Upgrading from v1 (HTTP API)

v2 replaces the API Gateway HTTP API with a REST API, because HTTP APIs only
offer the `TLS_1_2` security policy. The new API has a new URL, and its hostname
becomes the default STS domain (token audience). To move without downtime:

1. Rebuild the Lambdas from an `octo-sts-distros` release that accepts REST API
   events: set `distro_version` to it, or change `force_rebuild_id` when
   `distro_version` is `latest`. The build only reruns when these inputs or the
   Dockerfile change.
2. Make sure the region's API Gateway account settings name a CloudWatch Logs
   role (see [API Gateway Config](#api-gateway-config)).
3. Apply with `http_api_enabled = true` and, ideally, a `custom_domain_config`.
   The HTTP API keeps its resource addresses and URL, and its hostname is
   accepted as an STS audience next to the new domain.
4. Point the GitHub App webhook at the new `webhook_url` and move callers to the
   new domain (the `domain` input of the octo-sts action).
5. Remove `http_api_enabled` and apply again to delete the HTTP API.

If `sts_config.domain` was set before, the audience does not change.

## SSM ARN Resolution

Environment variables that contain SSM Parameter Store ARNs are automatically
resolved at Lambda cold start. This allows you to:

1. Store secrets securely in SSM Parameter Store
2. Reference them by ARN in Terraform
3. Lambda automatically fetches the actual values at runtime

ARN format: `arn:aws:ssm:<region>:<account>:parameter/<path>`

Example:

```hcl
github_app_config = {
  app_id      = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/GITHUB_APP_ID"
  private_key = "arn:aws:ssm:us-east-1:123456789:parameter/octo-sts/GITHUB_APP_PRIVATE_KEY"
}
```

### SSM Parameters Created by Setup Wizard

When using the setup wizard (`installer_config.enabled = true`), the following
SSM parameters are created automatically under the configured prefix:

| Parameter                      | Description                         |
| ------------------------------ | ----------------------------------- |
| `GITHUB_APP_ID`                | GitHub App ID                       |
| `GITHUB_WEBHOOK_SECRET`        | Webhook secret for signature check  |
| `GITHUB_CLIENT_ID`             | GitHub OAuth client ID              |
| `GITHUB_CLIENT_SECRET`         | GitHub OAuth client secret          |
| `GITHUB_APP_PRIVATE_KEY`       | GitHub App private key (PEM format) |
| `GITHUB_APP_SLUG`              | GitHub App slug (optional)          |
| `GITHUB_APP_HTML_URL`          | GitHub App URL (optional)           |
| `STS_DOMAIN`                   | STS domain for audience (optional)  |
| `GITHUB_APP_INSTALLER_ENABLED` | Set to "false" when disabled        |

All parameters are stored as `SecureString` type with encryption.

## Requirements

| Name      | Version   |
| --------- | --------- |
| terraform | >= 1.3    |
| aws       | >= 6.53.0 |

## Building

The Lambda functions are built using Docker during Terraform apply. The build
process:

1. Clones the Octo-STS distros repository (`distro_repo` / `distro_version`)
2. Fetches the `octo-sts/app` dependency via Go modules
3. Builds the Lambda wrapper binaries for ARM64
4. Packages them as ZIP files for Lambda deployment

To force a rebuild, change the `force_rebuild_id` variable.

## License

MIT Licensed. See [LICENSE](./LICENSE) for full details.
