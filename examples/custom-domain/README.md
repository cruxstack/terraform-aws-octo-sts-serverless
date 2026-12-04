# Custom Domain Example

Serve Octo-STS on a custom domain with a post-quantum TLS security policy.

The REST API's own URL includes its stage (`/default`), so callers that build
`https://<domain>/sts/exchange`, such as the octo-sts action, need a custom
domain. The ACM certificate must be in the same region as the API. With
`zone_id` set, the module creates the Route 53 alias record; otherwise point the
hostname at the `custom_domain_regional_domain_name` output.

When upgrading from the HTTP API, set `http_api_enabled = true` to keep the old
API, and accept its hostname as an audience, until callers have moved to the
custom domain.

## Usage

```sh
terraform init
terraform apply \
  -var 'github_app_id=123456' \
  -var "github_app_private_key=$(cat path/to/private-key.pem)" \
  -var 'domain_name=sts.example.com' \
  -var 'certificate_arn=arn:aws:acm:us-east-1:123456789:certificate/...' \
  -var 'zone_id=Z0123456789'
```

## Inputs

| Name                     | Description                                   | Type     | Default       | Required |
| ------------------------ | --------------------------------------------- | -------- | ------------- | :------: |
| `aws_region`             | AWS region to deploy resources into.          | `string` | `"us-east-1"` |    no    |
| `github_app_id`          | GitHub App ID.                                | `string` | n/a           |   yes    |
| `github_app_private_key` | GitHub App private key (PEM format).          | `string` | n/a           |   yes    |
| `domain_name`            | Hostname for the STS.                         | `string` | n/a           |   yes    |
| `certificate_arn`        | ACM certificate for the hostname.             | `string` | n/a           |   yes    |
| `zone_id`                | Route 53 hosted zone ID for the alias record. | `string` | `""`          |    no    |
| `http_api_enabled`       | Keep the legacy HTTP API while callers move.  | `bool`   | `false`       |    no    |

## Outputs

| Name                                 | Description                                      |
| ------------------------------------ | ------------------------------------------------ |
| `api_gateway_endpoint`               | Base URL of the API Gateway (the custom domain). |
| `sts_domain`                         | STS domain, the audience callers request.        |
| `sts_url`                            | STS token exchange URL.                          |
| `webhook_url`                        | Webhook URL for the GitHub App settings.         |
| `webhook_secret`                     | Webhook secret (auto-generated if not provided). |
| `custom_domain_regional_domain_name` | Alias target when DNS is managed elsewhere.      |
| `http_api_endpoint`                  | Legacy HTTP API URL while enabled.               |
