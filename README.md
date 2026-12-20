# terraform-aws-octo-sts-serverless

Terraform module to deploy [Octo-STS](https://github.com/octo-sts/app), a
security token service that trades OIDC tokens for short-lived GitHub App
tokens, on AWS Lambda behind an API Gateway REST API.

## Features

- Serverless and pay-per-use, with nothing to patch or keep running
- TLS 1.3 with hybrid post-quantum key exchange by default
- Optional custom domain, with a Route 53 alias record when given a zone
- Setup wizard that creates the GitHub App and saves its credentials to SSM
- GitHub App secrets can stay in SSM Parameter Store, referenced by ARN
- Org-wide trust policies, allowed OIDC issuers and required app pins
- Pin an Octo-STS distros release, or build from the tip of its main branch

## Usage

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.x.x"

  name = "octo-sts"

  github_app_config = {
    app_id      = "123456"
    private_key = var.github_app_private_key
  }

  custom_domain_config = {
    domain_name     = "sts.example.com"
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/12345678-1234-1234-1234-123456789012"
    zone_id         = "Z0123456789ABCDEFGHIJ"
  }
}
```

The machine running Terraform needs Docker or another BuildKit endpoint, which
builds the Lambda functions. The certificate must be in the module's region, and
the region's API Gateway account settings must name a CloudWatch Logs role
(`aws_api_gateway_account`), or creating the stage fails.

Set the GitHub App's webhook URL and secret from the `webhook_url` and
`webhook_secret` outputs. Callers pass the custom domain as the `domain` input
of the [octo-sts action](https://github.com/octo-sts/action). See
[`examples/`](examples) for the setup wizard, SSM and no-domain setups.

## Inputs

This module also accepts the [`cloudposse/label/null`](https://registry.terraform.io/modules/cloudposse/label/null/latest) context inputs, such as `name`, `tags` and `context`.

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | --- |
| `github_app_config` | GitHub App configuration. Private key and webhook secret values can be SSM ARNs for automatic resolution at runtime. When installer_config.enabled is true, or it is false with ssm_parameter_prefix set, these can be empty as credentials are read from the prefix. | `object` | `{}` | no |
| `custom_domain_config` | Custom domain for the REST API. When set, the execute-api endpoint is disabled and the domain is the default STS domain. | `object` | `{}` | no |
| `installer_config` | Configuration for the GitHub App setup wizard. When enabled, the Lambda serves an installer UI at /setup that guides users through creating a GitHub App and saves credentials to AWS SSM Parameter Store. When enabled: - /setup serves the installer UI - /callback handles GitHub OAuth redirects - / redirects to /setup until the GitHub App is configured - Credentials are automatically saved to SSM Parameter Store After setup is complete, disable the installer by setting enabled=false and redeploying. Credentials keep loading from ssm_parameter_prefix unless github_app_config.app_id is set. | `object` | `{}` | no |
| `sts_config` | STS service configuration. | `object` | `{}` | no |
| `webhook_config` | Webhook service configuration. | `object` | `{}` | no |
| `ssm_parameter_arns` | List of SSM Parameter Store ARNs that Lambda functions can access for secrets resolution at runtime. | `list(string)` | `[]` | no |
| `api_gateway_config` | Configuration for the API Gateway REST API. | `object` | `{}` | no |
| `lambda_config` | Configuration for the Lambda functions. | `object` | `{}` | no |
| `lambda_environment_variables` | Additional environment variables for Lambda functions. Values can be SSM ARNs for automatic resolution at runtime. | `map(string)` | `{}` | no |
| `lambda_log_retention_days` | Number of days to retain Lambda function logs in CloudWatch Logs. | `number` | `30` | no |
| `kms_key_arn` | KMS key ARN for encrypting CloudWatch Logs. If not provided, AWS managed keys are used. | `string` | `null` | no |
| `distro_version` | Version of Octo-STS distros to deploy. Use 'latest' for main branch or a specific version tag. | `string` | `"latest"` | no |
| `force_rebuild_id` | Change this value to force rebuilding Lambda artifacts. | `string` | `""` | no |
| `http_api_enabled` | Keep the legacy API Gateway HTTP API next to the REST API so callers can move to the new URL before it is removed. Its hostname is accepted as an STS audience while enabled. | `bool` | `false` | no |

See the [registry](https://registry.terraform.io/modules/cruxstack/octo-sts-serverless/aws/latest?tab=inputs)
for every input.

## Outputs

| Name | Description |
| --- | --- |
| `api_gateway_arn` | ARN of the API Gateway REST API |
| `api_gateway_endpoint` | Base URL of the API Gateway REST API: the custom domain URL when set, otherwise the stage invoke URL |
| `api_gateway_execution_arn` | Execution ARN of the API Gateway REST API |
| `api_gateway_id` | ID of the API Gateway REST API |
| `cloudwatch_log_group_sts_arn` | ARN of the CloudWatch Log Group for STS Lambda |
| `cloudwatch_log_group_sts_name` | Name of the CloudWatch Log Group for STS Lambda |
| `cloudwatch_log_group_webhook_arn` | ARN of the CloudWatch Log Group for Webhook Lambda |
| `cloudwatch_log_group_webhook_name` | Name of the CloudWatch Log Group for Webhook Lambda |
| `custom_domain_regional_domain_name` | Regional domain name to alias the custom domain to when DNS is managed elsewhere |
| `custom_domain_regional_zone_id` | Hosted zone ID of the custom domain's regional domain name |
| `healthz_url` | URL for health check endpoint |
| `http_api_endpoint` | Base URL of the legacy API Gateway HTTP API (only when http_api_enabled is true) |
| `lambda_role_arn` | ARN of the IAM role used by Lambda functions |
| `lambda_role_name` | Name of the IAM role used by Lambda functions |
| `lambda_sts_function_arn` | ARN of the STS Lambda function |
| `lambda_sts_function_invoke_arn` | Invoke ARN of the STS Lambda function |
| `lambda_sts_function_name` | Name of the STS Lambda function |
| `lambda_sts_function_qualified_arn` | Qualified ARN of the STS Lambda function |
| `lambda_webhook_function_arn` | ARN of the Webhook Lambda function |
| `lambda_webhook_function_invoke_arn` | Invoke ARN of the Webhook Lambda function |
| `lambda_webhook_function_name` | Name of the Webhook Lambda function |
| `lambda_webhook_function_qualified_arn` | Qualified ARN of the Webhook Lambda function |
| `setup_url` | URL for the setup wizard (only available when installer is enabled) |
| `sts_additional_domains` | More domains accepted as the token audience, including the legacy HTTP API hostname while http_api_enabled is true |
| `sts_domain` | The STS domain used for audience validation |
| `sts_url` | Full URL for STS token exchange endpoint |
| `webhook_secret` | Webhook secret to configure in GitHub App (generated if not provided) |
| `webhook_url` | Full webhook URL to configure in GitHub App settings |

## Routes

The REST API sends each route to one of two Lambda functions.

| Route | Function | Purpose |
| --- | --- | --- |
| `ANY /sts/{proxy+}` | STS | Token exchange, such as `/sts/exchange` |
| `ANY /{proxy+}` | STS | Catch-all |
| `ANY /webhook` | Webhook | GitHub App webhooks |
| `GET /healthz` | Webhook | Health check |
| `GET /` | Webhook | Redirects to `/setup` until the app is set up, else 404 |
| `GET /setup`, `ANY /setup/{proxy+}` | Webhook | Setup wizard, only with the installer enabled |
| `GET /callback` | Webhook | GitHub redirect after app creation, only with the installer enabled |

The API sends every request body to the functions base64 encoded. Stage
throttling stays at the account defaults, execution logging is off, and access
logs go to CloudWatch Logs.

## Custom domain

The REST API's invoke URL ends in its stage (`/default`). The octo-sts action
calls `https://<domain>/sts/exchange`, and the setup wizard builds its callback
URL from the request host, so both need a custom domain.

With a custom domain, the module disables the `execute-api` endpoint and maps
the domain to the stage with no base path, using the `api_gateway_config`
security policy and access mode. The domain becomes the STS domain (the token
audience) unless `sts_config.domain` is set. With `zone_id` set, the module
creates the Route 53 alias record; otherwise point the hostname at the
`custom_domain_regional_domain_name` output.

## Setup wizard

The wizard creates the GitHub App from a web page and saves its credentials to
SSM Parameter Store, so Terraform never holds them.

```hcl
module "octo_sts" {
  source = "github.com/cruxstack/terraform-aws-octo-sts-serverless?ref=v2.x.x"

  name = "octo-sts"

  custom_domain_config = {
    domain_name     = "sts.example.com"
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/12345678-1234-1234-1234-123456789012"
    zone_id         = "Z0123456789ABCDEFGHIJ"
  }

  installer_config = {
    enabled              = true
    ssm_parameter_prefix = "/octo-sts/prod/"
  }
}
```

After `terraform apply`, open the `setup_url` output, follow the wizard to
create the app, then install it on your organizations.

The wizard writes `SecureString` parameters under the prefix: `GITHUB_APP_ID`,
`GITHUB_APP_PRIVATE_KEY`, `GITHUB_WEBHOOK_SECRET`, `GITHUB_CLIENT_ID`,
`GITHUB_CLIENT_SECRET`, `GITHUB_APP_SLUG`, `GITHUB_APP_HTML_URL`, `STS_DOMAIN`
and `GITHUB_APP_INSTALLER_ENABLED`. The module grants the functions read and
write access to the prefix and reads the credentials from it, ignoring
`github_app_config`.

When setup is done, set `installer_config.enabled = false`, keep
`ssm_parameter_prefix`, and apply. This removes the `/setup` and `/callback`
routes and the SSM write permission. The functions keep reading the credentials
from the prefix unless `github_app_config.app_id` is set.

The success page's "Disable Installer" button only sets
`GITHUB_APP_INSTALLER_ENABLED=false` in SSM, which stops `/` from redirecting to
`/setup`. `/callback` stays reachable and still saves credentials for any
app-manifest code it receives, so prefer the Terraform setting.

## Secrets in SSM Parameter Store

Any `github_app_config` or `lambda_environment_variables` value can be an SSM
parameter ARN. The functions resolve it at cold start. Grant read access with
`ssm_parameter_arns`:

```hcl
github_app_config = {
  app_id      = "arn:aws:ssm:us-east-1:123456789012:parameter/octo-sts/GITHUB_APP_ID"
  private_key = "arn:aws:ssm:us-east-1:123456789012:parameter/octo-sts/GITHUB_APP_PRIVATE_KEY"
}

ssm_parameter_arns = ["arn:aws:ssm:us-east-1:123456789012:parameter/octo-sts/*"]
```

## Configuration objects

The object inputs and their defaults:

```hcl
github_app_config = {
  app_id         = "" # needed unless the installer's SSM prefix supplies it
  private_key    = "" # PEM private key
  webhook_secret = "" # generated when empty
}

sts_config = {
  domain             = ""    # token audience; empty means the custom domain, else the API hostname
  additional_domains = []    # more accepted audiences, such as an old hostname while callers move
  org_policy_repo    = ""    # repository with org-wide trust policies; empty means `.github`
  policy_dir         = ""    # trust policy directory; empty means `.github/chainguard`
  allowed_issuers    = []    # OIDC issuers allowed to exchange tokens; empty means any a policy names
  require_app_pin    = false # refuse policies that don't pin this app with `app` or `app_pattern`
}

webhook_config = {
  organization_filter = "" # comma-separated organizations to process; empty means all
}

installer_config = {
  enabled              = false
  ssm_parameter_prefix = ""                   # required when enabled, such as "/octo-sts/prod/"
  kms_key_id           = ""                   # KMS key for the SSM parameters
  github_url           = "https://github.com" # change for GitHub Enterprise Server
  github_org           = ""                   # organization to create the app under; empty means a personal account
}

lambda_config = {
  memory_size                    = 256
  timeout                        = 30
  runtime                        = "provided.al2023"
  architecture                   = "arm64" # or "x86_64"
  reserved_concurrent_executions = -1
  log_level                      = "info" # debug, info, warn or error
}

api_gateway_config = {
  enabled              = true
  security_policy      = "SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09" # REST API and custom domain
  endpoint_access_mode = "BASIC"                                    # BASIC or STRICT
  stage_name           = "$default"                                 # legacy HTTP API only
}

custom_domain_config = {
  domain_name     = "" # empty means no custom domain
  certificate_arn = "" # ACM certificate in the module's region; required with domain_name
  zone_id         = "" # Route 53 zone for an alias record; empty means DNS is managed elsewhere
}
```

`additional_domains` only apply to trust policies that set neither `audience`
nor `audience_pattern`.

## Lambda builds

Terraform builds both functions with BuildKit from
[`assets/lambda-functions/Dockerfile`](assets/lambda-functions/Dockerfile). It
clones `distro_repo` at `distro_version`, which pulls in `octo-sts/app` as a Go
module, and compiles the STS and webhook binaries for
`lambda_config.architecture`. The build reruns only when those inputs,
`force_rebuild_id` or the Dockerfile change, so with
`distro_version = "latest"`, change `force_rebuild_id` to pick up new commits.

## Upgrading from v1

v2 replaces the API Gateway HTTP API with a REST API, because HTTP APIs only
offer the `TLS_1_2` security policy. The new API has a new URL, and its hostname
becomes the default STS domain. To move without downtime:

1. Rebuild the functions from an `octo-sts-distros` release that accepts REST
   API events: set `distro_version` to it, or change `force_rebuild_id` when
   `distro_version` is `latest`.
2. Make sure the region's API Gateway account settings name a CloudWatch Logs
   role. HTTP APIs did not need one.
3. Apply with `http_api_enabled = true` and, ideally, a `custom_domain_config`.
   The HTTP API keeps its resource addresses and URL, and its hostname is
   accepted as an STS audience next to the new domain. `api_gateway_cors_config`
   and `api_gateway_config.stage_name` apply to it only.
4. Point the GitHub App webhook at the new `webhook_url` and move callers to the
   new domain.
5. Remove `http_api_enabled` and apply again to delete the HTTP API.

If `sts_config.domain` was set before, the audience does not change.

## License

Apache-2.0. See [LICENSE](LICENSE).
