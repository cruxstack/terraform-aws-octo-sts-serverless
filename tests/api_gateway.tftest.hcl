mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "123456789012" } }
  mock_data "aws_region" { defaults = { region = "us-east-1", name = "us-east-1" } }
  mock_data "aws_partition" { defaults = { partition = "aws", dns_suffix = "amazonaws.com" } }
  mock_data "aws_iam_policy_document" { defaults = { json = "{}" } }
  mock_resource "aws_apigatewayv2_api" { defaults = { api_endpoint = "https://abc.execute-api.us-east-1.amazonaws.com", id = "abc", execution_arn = "arn:aws:execute-api:us-east-1:123456789012:abc" } }
  mock_resource "aws_api_gateway_rest_api" { defaults = { id = "rest123", execution_arn = "arn:aws:execute-api:us-east-1:123456789012:rest123" } }
  mock_resource "aws_api_gateway_stage" { defaults = { invoke_url = "https://rest123.execute-api.us-east-1.amazonaws.com/default" } }
  mock_resource "aws_api_gateway_domain_name" { defaults = { regional_domain_name = "d-xyz.execute-api.us-east-1.amazonaws.com", regional_zone_id = "Z1UJRXOUMOOFQ8" } }
  mock_resource "aws_iam_role" { defaults = { arn = "arn:aws:iam::123456789012:role/t" } }
  mock_resource "aws_cloudwatch_log_group" { defaults = { arn = "arn:aws:logs:us-east-1:123456789012:log-group:t" } }
}
mock_provider "buildkit" {
  mock_data "buildkit_context" { defaults = { digest = "sha256:0" } }
}
mock_provider "random" {}

variables {
  name              = "t"
  github_app_config = { app_id = "42", private_key = "key" }
}

run "rest_api_defaults" {
  command = apply

  assert {
    condition     = length(aws_api_gateway_rest_api.this) == 1 && length(aws_apigatewayv2_api.this) == 0
    error_message = "the REST API should replace the HTTP API"
  }
  assert {
    condition     = aws_api_gateway_rest_api.this[0].security_policy == "SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09" && aws_api_gateway_rest_api.this[0].endpoint_access_mode == "BASIC"
    error_message = "the REST API should use the post-quantum security policy"
  }
  assert {
    condition     = aws_api_gateway_rest_api.this[0].binary_media_types == tolist(["*/*"]) && !aws_api_gateway_rest_api.this[0].disable_execute_api_endpoint
    error_message = "the REST API should treat every body as binary and keep execute-api without a custom domain"
  }
  assert {
    condition     = aws_api_gateway_stage.this[0].stage_name == "default" && aws_api_gateway_method_settings.this[0].settings[0].logging_level == "OFF"
    error_message = "the stage should be named default with execution logging off"
  }
  assert {
    condition     = aws_lambda_permission.sts_rest_api[0].source_arn == "arn:aws:execute-api:us-east-1:123456789012:rest123/*" && aws_lambda_permission.webhook_rest_api[0].source_arn == "arn:aws:execute-api:us-east-1:123456789012:rest123/*"
    error_message = "both functions should allow the REST API"
  }
  assert {
    condition     = length(aws_api_gateway_domain_name.this) == 0 && length(aws_api_gateway_base_path_mapping.this) == 0 && length(aws_route53_record.this) == 0
    error_message = "no custom domain resources without a domain"
  }
  assert {
    condition     = output.sts_domain == "rest123.execute-api.us-east-1.amazonaws.com"
    error_message = "sts_domain should fall back to the REST API hostname"
  }
  assert {
    condition     = !contains(keys(aws_lambda_function.sts[0].environment[0].variables), "STS_ADDITIONAL_DOMAINS")
    error_message = "no additional domains by default"
  }
  assert {
    condition     = output.sts_url == "https://rest123.execute-api.us-east-1.amazonaws.com/default/sts/exchange" && output.webhook_url == "https://rest123.execute-api.us-east-1.amazonaws.com/default/webhook"
    error_message = "URLs should use the stage invoke URL"
  }
  assert {
    condition     = output.http_api_endpoint == null
    error_message = "no legacy HTTP API endpoint by default"
  }
}

run "openapi_body" {
  command = plan

  variables {
    installer_config = { enabled = true, ssm_parameter_prefix = "/octo/" }
  }

  assert {
    condition     = sort(keys(jsondecode(local.rest_api_body).paths)) == sort(["/", "/callback", "/healthz", "/setup", "/setup/{proxy+}", "/sts/{proxy+}", "/webhook", "/{proxy+}"])
    error_message = "every route should become a path"
  }
  assert {
    condition = jsondecode(local.rest_api_body).paths["/sts/{proxy+}"]["x-amazon-apigateway-any-method"]["x-amazon-apigateway-integration"] == {
      type                 = "aws_proxy"
      httpMethod           = "POST"
      uri                  = "arn:aws:apigateway:us-east-1:lambda:path/2015-03-31/functions/arn:aws:lambda:us-east-1:123456789012:function:t-sts/invocations"
      payloadFormatVersion = "1.0"
    }
    error_message = "/sts/{proxy+} should proxy any method to the STS function"
  }
  assert {
    condition     = jsondecode(local.rest_api_body).paths["/{proxy+}"]["x-amazon-apigateway-any-method"]["x-amazon-apigateway-integration"].uri == local.lambda_invoke_arns.sts
    error_message = "the catch-all should go to the STS function"
  }
  assert {
    condition     = jsondecode(local.rest_api_body).paths["/sts/{proxy+}"]["x-amazon-apigateway-any-method"].parameters == [{ name = "proxy", in = "path", required = true, schema = { type = "string" } }]
    error_message = "the greedy path parameter should be declared as proxy"
  }
  assert {
    condition     = keys(jsondecode(local.rest_api_body).paths["/"]) == ["get"] && jsondecode(local.rest_api_body).paths["/"].get["x-amazon-apigateway-integration"].uri == local.lambda_invoke_arns.webhook
    error_message = "GET / should go to the webhook function"
  }
  assert {
    condition     = jsondecode(local.rest_api_body).paths["/webhook"]["x-amazon-apigateway-any-method"]["x-amazon-apigateway-integration"].uri == local.lambda_invoke_arns.webhook && jsondecode(local.rest_api_body).paths["/webhook"]["x-amazon-apigateway-any-method"].parameters == []
    error_message = "/webhook should go to the webhook function without parameters"
  }
}

run "custom_domain" {
  command = apply

  variables {
    custom_domain_config = {
      domain_name     = "sts.example.com"
      certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
      zone_id         = "Z123"
    }
    api_gateway_config = { endpoint_access_mode = "STRICT" }
  }

  assert {
    condition     = aws_api_gateway_domain_name.this[0].regional_certificate_arn == "arn:aws:acm:us-east-1:123456789012:certificate/abc" && aws_api_gateway_domain_name.this[0].security_policy == "SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09" && aws_api_gateway_domain_name.this[0].endpoint_access_mode == "STRICT"
    error_message = "the domain should use the certificate and the TLS settings"
  }
  assert {
    condition     = aws_api_gateway_rest_api.this[0].endpoint_access_mode == "STRICT" && aws_api_gateway_rest_api.this[0].disable_execute_api_endpoint
    error_message = "the REST API should share the TLS settings and disable execute-api"
  }
  assert {
    condition     = aws_api_gateway_base_path_mapping.this[0].stage_name == "default" && aws_api_gateway_base_path_mapping.this[0].base_path == null
    error_message = "the domain should map to the stage without a base path"
  }
  assert {
    condition     = aws_route53_record.this[0].zone_id == "Z123" && one(aws_route53_record.this[0].alias).name == "d-xyz.execute-api.us-east-1.amazonaws.com"
    error_message = "the alias record should point at the regional domain"
  }
  assert {
    condition     = output.sts_domain == "sts.example.com" && aws_lambda_function.sts[0].environment[0].variables.STS_DOMAIN == "sts.example.com"
    error_message = "sts_domain should default to the custom domain"
  }
  assert {
    condition     = output.api_gateway_endpoint == "https://sts.example.com" && output.sts_url == "https://sts.example.com/sts/exchange"
    error_message = "URLs should use the custom domain"
  }
}

run "custom_domain_without_zone" {
  command = plan

  variables {
    custom_domain_config = {
      domain_name     = "sts.example.com"
      certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
    }
    sts_config = { domain = "audience.example.com" }
  }

  assert {
    condition     = length(aws_api_gateway_domain_name.this) == 1 && length(aws_route53_record.this) == 0
    error_message = "no DNS record without a zone ID"
  }
  assert {
    condition     = local.sts_domain == "audience.example.com"
    error_message = "an explicit sts_config.domain should win over the custom domain"
  }
}

run "legacy_http_api" {
  command = apply

  variables {
    http_api_enabled = true
    installer_config = { enabled = true, ssm_parameter_prefix = "/octo/" }
    custom_domain_config = {
      domain_name     = "sts.example.com"
      certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
    }
    sts_config = { additional_domains = ["old.example.com"] }
  }

  assert {
    condition     = length(aws_apigatewayv2_api.this) == 1 && length(aws_apigatewayv2_stage.this) == 1 && length(aws_apigatewayv2_route.sts_proxy) == 1 && length(aws_apigatewayv2_route.setup) == 1 && length(aws_lambda_permission.sts) == 1 && length(aws_lambda_permission.webhook) == 1
    error_message = "the legacy HTTP API should be kept"
  }
  assert {
    condition     = length(aws_api_gateway_rest_api.this) == 1 && length(aws_api_gateway_domain_name.this) == 1
    error_message = "the REST API and domain should exist alongside"
  }
  assert {
    condition     = aws_lambda_function.sts[0].environment[0].variables.STS_ADDITIONAL_DOMAINS == "old.example.com,abc.execute-api.us-east-1.amazonaws.com"
    error_message = "the legacy hostname and user domains should be accepted audiences"
  }
  assert {
    condition     = aws_lambda_function.sts[0].environment[0].variables.STS_DOMAIN == "sts.example.com"
    error_message = "STS_DOMAIN should be the custom domain"
  }
  assert {
    condition     = output.http_api_endpoint == "https://abc.execute-api.us-east-1.amazonaws.com"
    error_message = "the legacy endpoint should be exposed"
  }
}

run "additional_domains_without_http_api" {
  command = plan

  variables {
    sts_config = { additional_domains = ["old.example.com", "", "old.example.com"] }
  }

  assert {
    condition     = local.lambda_env_sts.STS_ADDITIONAL_DOMAINS == "old.example.com"
    error_message = "user domains should be passed once without the legacy hostname"
  }
}

run "domain_requires_certificate" {
  command = plan

  variables {
    custom_domain_config = { domain_name = "sts.example.com" }
  }

  expect_failures = [var.custom_domain_config]
}

run "api_disabled" {
  command = plan

  variables {
    api_gateway_config = { enabled = false }
    http_api_enabled   = true
  }

  assert {
    condition     = length(aws_api_gateway_rest_api.this) == 0 && length(aws_apigatewayv2_api.this) == 0 && local.sts_domain == ""
    error_message = "no API when api_gateway_config.enabled is false"
  }
}
