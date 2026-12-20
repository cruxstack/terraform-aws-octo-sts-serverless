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

run "arm64_build" {
  command = plan

  assert {
    condition     = buildkit_artifact.sts[0].build_args.TARGET_GOARCH == "arm64" && buildkit_artifact.webhook[0].build_args.TARGET_GOARCH == "arm64"
    error_message = "the default build should target arm64"
  }
}

run "x86_64_build" {
  command = plan

  variables {
    lambda_config = { architecture = "x86_64" }
  }

  assert {
    condition     = buildkit_artifact.sts[0].build_args.TARGET_GOARCH == "amd64" && buildkit_artifact.webhook[0].build_args.TARGET_GOARCH == "amd64"
    error_message = "x86_64 functions should be built for amd64"
  }
  assert {
    condition     = aws_lambda_function.sts[0].architectures == tolist(["x86_64"]) && aws_lambda_function.webhook[0].architectures == tolist(["x86_64"])
    error_message = "both functions should run on x86_64"
  }
}
