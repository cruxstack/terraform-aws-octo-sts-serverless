# ============================================================== validation ===

check "github_app_config_validation" {
  assert {
    condition = (
      var.installer_config.enabled ||
      var.installer_config.ssm_parameter_prefix != "" ||
      (var.github_app_config.app_id != "" && var.github_app_config.private_key != "")
    )
    error_message = "GitHub App ID and private key are required when installer is disabled and no SSM parameter prefix is configured."
  }
}

# =================================================================== locals ===

locals {
  enabled = module.this.enabled

  aws_account_id  = data.aws_caller_identity.current.account_id
  aws_region_name = data.aws_region.current.region
  aws_partition   = data.aws_partition.current.partition
  aws_dns_suffix  = data.aws_partition.current.dns_suffix

  ssm_credentials = var.installer_config.enabled || (var.installer_config.ssm_parameter_prefix != "" && var.github_app_config.app_id == "")

  github_webhook_secret = local.ssm_credentials ? (
    "${local.ssm_arn_prefix}GITHUB_WEBHOOK_SECRET"
    ) : (
    var.github_app_config.webhook_secret != "" ? var.github_app_config.webhook_secret : random_password.webhook_secret[0].result
  )

  sts_domain = var.sts_config.domain != "" ? var.sts_config.domain : (
    local.domain_enabled ? var.custom_domain_config.domain_name : (
      local.api_enabled ? "${aws_api_gateway_rest_api.this[0].id}.execute-api.${local.aws_region_name}.${local.aws_dns_suffix}" : ""
    )
  )

  sts_additional_domains = distinct(compact(concat(
    var.sts_config.additional_domains,
    local.http_api_enabled ? [replace(aws_apigatewayv2_api.this[0].api_endpoint, "https://", "")] : [],
  )))

  ssm_arn_prefix = "arn:${local.aws_partition}:ssm:${local.aws_region_name}:${local.aws_account_id}:parameter${var.installer_config.ssm_parameter_prefix}"

  # GitHub App ID value (a literal ID, or an SSM ARN when the installer manages
  # credentials). Emitted as both GITHUB_APP_ID and GITHUB_APP_IDS to support the
  # upstream octo-sts/app env contract across versions: <= v0.5.4 reads the
  # singular GITHUB_APP_ID, while >= v0.7.x (current Chainguard package) requires
  # the plural GITHUB_APP_IDS.
  github_app_id = local.ssm_credentials ? "${local.ssm_arn_prefix}GITHUB_APP_ID" : var.github_app_config.app_id

  lambda_env_common = {
    PORT                   = "8080"
    METRICS                = "false"
    LOG_LEVEL              = var.lambda_config.log_level
    GITHUB_APP_ID          = local.github_app_id
    GITHUB_APP_IDS         = local.github_app_id
    GITHUB_APP_PRIVATE_KEY = local.ssm_credentials ? "${local.ssm_arn_prefix}GITHUB_APP_PRIVATE_KEY" : var.github_app_config.private_key
  }

  lambda_env_policy = { for k, v in {
    ORG_POLICY_REPO    = var.sts_config.org_policy_repo
    OCTOSTS_POLICY_DIR = var.sts_config.policy_dir
  } : k => v if v != "" }

  lambda_env_sts = merge(local.lambda_env_common, local.lambda_env_policy, { for k, v in {
    OCTOSTS_ALLOWED_ISSUERS = join(",", var.sts_config.allowed_issuers)
    OCTOSTS_REQUIRE_APP_PIN = var.sts_config.require_app_pin ? "true" : ""
    STS_ADDITIONAL_DOMAINS  = join(",", local.sts_additional_domains)
    } : k => v if v != "" }, {
    STS_DOMAIN                   = local.sts_domain
    GITHUB_APP_INSTALLER_ENABLED = tostring(var.installer_config.enabled)
  }, var.lambda_environment_variables)

  lambda_env_webhook = merge(local.lambda_env_common, local.lambda_env_policy, {
    AWS_SSM_KMS_KEY_ID                 = var.installer_config.kms_key_id
    AWS_SSM_PARAMETER_PREFIX           = var.installer_config.ssm_parameter_prefix
    GITHUB_APP_INSTALLER_ENABLED       = tostring(var.installer_config.enabled)
    GITHUB_ORG                         = var.installer_config.github_org
    GITHUB_URL                         = var.installer_config.github_url
    GITHUB_WEBHOOK_ORGANIZATION_FILTER = var.webhook_config.organization_filter
    GITHUB_WEBHOOK_SECRET              = local.github_webhook_secret
    STORAGE_MODE                       = var.installer_config.enabled ? "aws-ssm" : ""
  }, var.lambda_environment_variables)
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

resource "random_password" "webhook_secret" {
  count = local.enabled && !local.ssm_credentials && var.github_app_config.webhook_secret == "" ? 1 : 0

  length  = 32
  special = false
}

# ================================================================ artifacts ===

locals {
  lambda_build_context = abspath("${path.module}/assets/lambda-functions")

  lambda_build_args = {
    DISTRO_VERSION = var.distro_version
    DISTRO_REPO    = var.distro_repo
    TARGET_GOARCH  = var.lambda_config.architecture == "x86_64" ? "amd64" : "arm64"
  }

  # Force a rebuild when the build inputs or the force_rebuild_id change. The
  # build context itself is tracked via the buildkit_context digest.
  lambda_build_triggers = {
    architecture     = var.lambda_config.architecture
    context          = data.buildkit_context.lambda.digest
    distro_repo      = var.distro_repo
    distro_version   = var.distro_version
    force_rebuild_id = var.force_rebuild_id
  }
}

data "buildkit_context" "lambda" {
  path = local.lambda_build_context
}

resource "buildkit_artifact" "sts" {
  count = local.enabled ? 1 : 0

  build_context     = local.lambda_build_context
  dockerfile        = "Dockerfile"
  target            = "package-sts"
  artifact_src_path = "/tmp/package.zip"
  artifact_src_type = "zip"
  artifact_dst_path = "${path.module}/dist/sts/package.zip"
  build_args        = local.lambda_build_args
  triggers          = local.lambda_build_triggers
}

resource "buildkit_artifact" "webhook" {
  count = local.enabled ? 1 : 0

  build_context     = local.lambda_build_context
  dockerfile        = "Dockerfile"
  target            = "package-webhook"
  artifact_src_path = "/tmp/package.zip"
  artifact_src_type = "zip"
  artifact_dst_path = "${path.module}/dist/webhook/package.zip"
  build_args        = local.lambda_build_args
  triggers          = local.lambda_build_triggers
}

# ================================================================== lambda ===

resource "aws_lambda_function" "sts" {
  count = local.enabled ? 1 : 0

  function_name                  = local.lambda_function_names.sts
  description                    = "Octo-STS - Security Token Service for GitHub App token exchange"
  role                           = aws_iam_role.lambda[0].arn
  handler                        = "bootstrap"
  runtime                        = var.lambda_config.runtime
  memory_size                    = var.lambda_config.memory_size
  timeout                        = var.lambda_config.timeout
  reserved_concurrent_executions = var.lambda_config.reserved_concurrent_executions
  architectures                  = [var.lambda_config.architecture]

  filename         = buildkit_artifact.sts[0].artifact_path
  source_code_hash = buildkit_artifact.sts[0].artifact_sha256

  environment {
    variables = local.lambda_env_sts
  }

  depends_on = [
    aws_cloudwatch_log_group.sts,
    aws_iam_role_policy.lambda,
    buildkit_artifact.sts,
  ]

  tags = module.this.tags
}

resource "aws_lambda_function" "webhook" {
  count = local.enabled ? 1 : 0

  function_name                  = local.lambda_function_names.webhook
  description                    = "Octo-STS - Webhook validator for trust policy changes"
  role                           = aws_iam_role.lambda[0].arn
  handler                        = "bootstrap"
  runtime                        = var.lambda_config.runtime
  memory_size                    = var.lambda_config.memory_size
  timeout                        = var.lambda_config.timeout
  reserved_concurrent_executions = var.lambda_config.reserved_concurrent_executions
  architectures                  = [var.lambda_config.architecture]

  filename         = buildkit_artifact.webhook[0].artifact_path
  source_code_hash = buildkit_artifact.webhook[0].artifact_sha256

  environment {
    variables = local.lambda_env_webhook
  }

  depends_on = [
    aws_cloudwatch_log_group.webhook,
    aws_iam_role_policy.lambda,
    buildkit_artifact.webhook,
  ]

  tags = module.this.tags
}

# ============================================================= cloudwatch ===

resource "aws_cloudwatch_log_group" "sts" {
  count = local.enabled ? 1 : 0

  name              = "/aws/lambda/${module.this.id}-sts"
  retention_in_days = var.lambda_log_retention_days
  kms_key_id        = var.kms_key_arn
  tags              = module.this.tags
}

resource "aws_cloudwatch_log_group" "webhook" {
  count = local.enabled ? 1 : 0

  name              = "/aws/lambda/${module.this.id}-webhook"
  retention_in_days = var.lambda_log_retention_days
  kms_key_id        = var.kms_key_arn
  tags              = module.this.tags
}

resource "aws_cloudwatch_log_group" "api_gateway" {
  count = local.api_enabled ? 1 : 0

  name              = "/aws/apigateway/${module.this.id}"
  retention_in_days = var.lambda_log_retention_days
  kms_key_id        = var.kms_key_arn
  tags              = module.this.tags
}

# ============================================================= api gateway ===

locals {
  api_enabled      = local.enabled && var.api_gateway_config.enabled
  domain_enabled   = local.api_enabled && var.custom_domain_config.domain_name != ""
  http_api_enabled = local.api_enabled && var.http_api_enabled

  lambda_function_names = {
    sts     = "${module.this.id}-sts"
    webhook = "${module.this.id}-webhook"
  }

  # Built from the function names so the API does not depend on the functions,
  # whose STS_DOMAIN can be the API's own hostname.
  lambda_invoke_arns = { for k, name in local.lambda_function_names : k =>
    "arn:${local.aws_partition}:apigateway:${local.aws_region_name}:lambda:path/2015-03-31/functions/arn:${local.aws_partition}:lambda:${local.aws_region_name}:${local.aws_account_id}:function:${name}/invocations"
  }

  rest_api_routes = merge({
    "ANY /sts/{proxy+}" = "sts"
    "ANY /{proxy+}"     = "sts"
    "ANY /webhook"      = "webhook"
    "GET /"             = "webhook"
    "GET /healthz"      = "webhook"
    }, var.installer_config.enabled ? {
    "GET /setup"          = "webhook"
    "ANY /setup/{proxy+}" = "webhook"
    "GET /callback"       = "webhook"
  } : {})

  rest_api_paths = {
    for path in distinct([for route in keys(local.rest_api_routes) : split(" ", route)[1]]) : path => {
      for route, fn in local.rest_api_routes :
      (split(" ", route)[0] == "ANY" ? "x-amazon-apigateway-any-method" : lower(split(" ", route)[0])) => {
        parameters = [for m in regexall("\\{([^}+]+)\\+?\\}", path) : {
          name     = m[0]
          in       = "path"
          required = true
          schema   = { type = "string" }
        }]
        "x-amazon-apigateway-integration" = {
          type                 = "aws_proxy"
          httpMethod           = "POST"
          uri                  = local.lambda_invoke_arns[fn]
          payloadFormatVersion = "1.0"
        }
      } if split(" ", route)[1] == path
    }
  }

  rest_api_body = jsonencode({
    openapi = "3.0.1"
    info    = { title = module.this.id, version = "1.0" }
    paths   = local.rest_api_paths
  })

  api_base_url = local.domain_enabled ? "https://${var.custom_domain_config.domain_name}" : (
    local.api_enabled ? trimsuffix(aws_api_gateway_stage.this[0].invoke_url, "/") : null
  )
}

resource "aws_api_gateway_rest_api" "this" {
  count = local.api_enabled ? 1 : 0

  name                         = module.this.id
  description                  = "API Gateway for Octo-STS - Security Token Service for GitHub"
  body                         = local.rest_api_body
  binary_media_types           = ["*/*"]
  disable_execute_api_endpoint = local.domain_enabled
  security_policy              = var.api_gateway_config.security_policy
  endpoint_access_mode         = var.api_gateway_config.endpoint_access_mode

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = module.this.tags
}

resource "aws_api_gateway_deployment" "this" {
  count = local.api_enabled ? 1 : 0

  rest_api_id = aws_api_gateway_rest_api.this[0].id

  triggers = {
    redeployment = sha1(aws_api_gateway_rest_api.this[0].body)
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "this" {
  count = local.api_enabled ? 1 : 0

  rest_api_id   = aws_api_gateway_rest_api.this[0].id
  deployment_id = aws_api_gateway_deployment.this[0].id
  stage_name    = "default"

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway[0].arn
    format = jsonencode({
      requestId         = "$context.requestId"
      ip                = "$context.identity.sourceIp"
      requestTime       = "$context.requestTime"
      httpMethod        = "$context.httpMethod"
      routeKey          = "$context.resourcePath"
      status            = "$context.status"
      protocol          = "$context.protocol"
      responseLength    = "$context.responseLength"
      integrationStatus = "$context.integration.status"
    })
  }

  tags = module.this.tags
}

resource "aws_api_gateway_method_settings" "this" {
  count = local.api_enabled ? 1 : 0

  rest_api_id = aws_api_gateway_rest_api.this[0].id
  stage_name  = aws_api_gateway_stage.this[0].stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = false
    logging_level          = "OFF"
    throttling_burst_limit = -1
    throttling_rate_limit  = -1
  }
}

resource "aws_lambda_permission" "sts_rest_api" {
  count = local.api_enabled ? 1 : 0

  statement_id  = "AllowExecutionFromRestApi"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sts[0].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this[0].execution_arn}/*"
}

resource "aws_lambda_permission" "webhook_rest_api" {
  count = local.api_enabled ? 1 : 0

  statement_id  = "AllowExecutionFromRestApi"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.webhook[0].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this[0].execution_arn}/*"
}

# ----------------------------------------------------------- custom domain ---

resource "aws_api_gateway_domain_name" "this" {
  count = local.domain_enabled ? 1 : 0

  domain_name              = var.custom_domain_config.domain_name
  regional_certificate_arn = var.custom_domain_config.certificate_arn
  security_policy          = var.api_gateway_config.security_policy
  endpoint_access_mode     = var.api_gateway_config.endpoint_access_mode

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = module.this.tags
}

resource "aws_api_gateway_base_path_mapping" "this" {
  count = local.domain_enabled ? 1 : 0

  api_id      = aws_api_gateway_rest_api.this[0].id
  stage_name  = aws_api_gateway_stage.this[0].stage_name
  domain_name = aws_api_gateway_domain_name.this[0].domain_name
}

resource "aws_route53_record" "this" {
  count = local.domain_enabled && var.custom_domain_config.zone_id != "" ? 1 : 0

  zone_id = var.custom_domain_config.zone_id
  name    = aws_api_gateway_domain_name.this[0].domain_name
  type    = "A"

  alias {
    name                   = aws_api_gateway_domain_name.this[0].regional_domain_name
    zone_id                = aws_api_gateway_domain_name.this[0].regional_zone_id
    evaluate_target_health = false
  }
}

# ========================================================= legacy http api ===

resource "aws_apigatewayv2_api" "this" {
  count = local.http_api_enabled ? 1 : 0

  name          = module.this.id
  protocol_type = "HTTP"
  description   = "API Gateway for Octo-STS - Security Token Service for GitHub"

  cors_configuration {
    allow_origins = var.api_gateway_cors_config.allow_origins
    allow_methods = var.api_gateway_cors_config.allow_methods
    allow_headers = var.api_gateway_cors_config.allow_headers
    max_age       = var.api_gateway_cors_config.max_age
  }

  tags = module.this.tags
}

resource "aws_apigatewayv2_stage" "this" {
  count = local.http_api_enabled ? 1 : 0

  api_id      = aws_apigatewayv2_api.this[0].id
  name        = var.api_gateway_config.stage_name
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway[0].arn
    format = jsonencode({
      requestId         = "$context.requestId"
      ip                = "$context.identity.sourceIp"
      requestTime       = "$context.requestTime"
      httpMethod        = "$context.httpMethod"
      routeKey          = "$context.routeKey"
      status            = "$context.status"
      protocol          = "$context.protocol"
      responseLength    = "$context.responseLength"
      integrationStatus = "$context.integrationStatus"
    })
  }

  tags = module.this.tags
}

resource "aws_apigatewayv2_integration" "sts" {
  count = local.http_api_enabled ? 1 : 0

  api_id                 = aws_apigatewayv2_api.this[0].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.sts[0].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "sts_proxy" {
  count = local.http_api_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "ANY /sts/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.sts[0].id}"
}

resource "aws_apigatewayv2_route" "catch_all" {
  count = local.http_api_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "ANY /{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.sts[0].id}"
}

resource "aws_apigatewayv2_integration" "webhook" {
  count = local.http_api_enabled ? 1 : 0

  api_id                 = aws_apigatewayv2_api.this[0].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.webhook[0].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "webhook" {
  count = local.http_api_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "ANY /webhook"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_apigatewayv2_route" "root" {
  count = local.http_api_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "GET /"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_apigatewayv2_route" "healthz" {
  count = local.http_api_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "GET /healthz"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_apigatewayv2_route" "setup" {
  count = local.http_api_enabled && var.installer_config.enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "GET /setup"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_apigatewayv2_route" "setup_proxy" {
  count = local.http_api_enabled && var.installer_config.enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "ANY /setup/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_apigatewayv2_route" "callback" {
  count = local.http_api_enabled && var.installer_config.enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.this[0].id
  route_key = "GET /callback"
  target    = "integrations/${aws_apigatewayv2_integration.webhook[0].id}"
}

resource "aws_lambda_permission" "sts" {
  count = local.http_api_enabled ? 1 : 0

  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sts[0].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this[0].execution_arn}/*/*"
}

resource "aws_lambda_permission" "webhook" {
  count = local.http_api_enabled ? 1 : 0

  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.webhook[0].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this[0].execution_arn}/*/*"
}

# ====================================================================== iam ===

resource "aws_iam_role" "lambda" {
  count = local.enabled ? 1 : 0

  name        = module.this.id
  description = "IAM role for Octo-STS Lambda functions"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect    = "Allow"
      Principal = { "Service" : "lambda.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })

  tags = module.this.tags
}

data "aws_iam_policy_document" "lambda" {
  count = local.enabled ? 1 : 0

  statement {
    sid    = "CloudWatchLogsAccess"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]
    resources = [
      "arn:${local.aws_partition}:logs:${local.aws_region_name}:${local.aws_account_id}:log-group:/aws/lambda/${module.this.id}-*:*"
    ]
  }

  dynamic "statement" {
    for_each = length(var.ssm_parameter_arns) > 0 ? [1] : []

    content {
      sid    = "SSMParameterReadAccess"
      effect = "Allow"
      actions = [
        "ssm:GetParameter",
        "ssm:GetParameters"
      ]
      resources = var.ssm_parameter_arns
    }
  }

  dynamic "statement" {
    for_each = local.ssm_credentials && var.installer_config.ssm_parameter_prefix != "" ? [1] : []

    content {
      sid    = "SSMParameterInstallerReadAccess"
      effect = "Allow"
      actions = [
        "ssm:GetParameter",
        "ssm:GetParameters"
      ]
      resources = [
        "arn:${local.aws_partition}:ssm:${local.aws_region_name}:${local.aws_account_id}:parameter${var.installer_config.ssm_parameter_prefix}*"
      ]
    }
  }

  dynamic "statement" {
    for_each = var.installer_config.enabled && var.installer_config.ssm_parameter_prefix != "" ? [1] : []

    content {
      sid    = "SSMParameterWriteAccess"
      effect = "Allow"
      actions = [
        "ssm:PutParameter",
        "ssm:AddTagsToResource"
      ]
      resources = [
        "arn:${local.aws_partition}:ssm:${local.aws_region_name}:${local.aws_account_id}:parameter${var.installer_config.ssm_parameter_prefix}*"
      ]
    }
  }
}

resource "aws_iam_role_policy" "lambda" {
  count = local.enabled ? 1 : 0

  name   = module.this.id
  role   = aws_iam_role.lambda[0].id
  policy = data.aws_iam_policy_document.lambda[0].json
}
