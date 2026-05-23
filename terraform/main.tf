terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# CloudFront requires ACM certs in us-east-1 — separate provider alias
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
  s3_origin_id = "${var.project_name}-s3-origin"
}

# ═══════════════════════════════════════════════════════════
# DynamoDB
# ═══════════════════════════════════════════════════════════
resource "aws_dynamodb_table" "students" {
  name         = "${var.project_name}-students"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "studentId"

  attribute {
    name = "studentId"
    type = "S"
  }

  attribute {
    name = "email"
    type = "S"
  }

  global_secondary_index {
    name            = "EmailIndex"
    hash_key        = "email"
    projection_type = "ALL"
  }

  tags = local.common_tags
}

# ═══════════════════════════════════════════════════════════
# SNS
# ═══════════════════════════════════════════════════════════
resource "aws_sns_topic" "student_enrollment" {
  name         = "${var.project_name}-enrollment-notifications"
  display_name = "Student Enrollment Notifications"
  tags         = local.common_tags
}

resource "aws_sns_topic_policy" "enrollment_policy" {
  arn = aws_sns_topic.student_enrollment.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "SNS:Publish"
      Resource  = aws_sns_topic.student_enrollment.arn
    }]
  })
}

# ═══════════════════════════════════════════════════════════
# IAM for Lambda
# ═══════════════════════════════════════════════════════════
resource "aws_iam_role" "lambda_role" {
  name = "${var.project_name}-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
  tags = local.common_tags
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "${var.project_name}-lambda-policy"
  role = aws_iam_role.lambda_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:Scan",
          "dynamodb:Query", "dynamodb:UpdateItem", "dynamodb:DeleteItem"
        ]
        Resource = [
          aws_dynamodb_table.students.arn,
          "${aws_dynamodb_table.students.arn}/index/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish", "sns:Subscribe"]
        Resource = aws_sns_topic.student_enrollment.arn
      }
    ]
  })
}

# ═══════════════════════════════════════════════════════════
# Lambda Functions
# ═══════════════════════════════════════════════════════════
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda"
  output_path = "${path.module}/lambda_function.zip"
}

resource "aws_lambda_function" "register_student" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "${var.project_name}-register-student"
  role             = aws_iam_role.lambda_role.arn
  handler          = "register.handler"
  runtime          = "python3.11"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      DYNAMODB_TABLE  = aws_dynamodb_table.students.name
      SNS_TOPIC_ARN   = aws_sns_topic.student_enrollment.arn
      AWS_REGION_NAME = var.aws_region
    }
  }
  tags = local.common_tags
}

resource "aws_lambda_function" "list_students" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "${var.project_name}-list-students"
  role             = aws_iam_role.lambda_role.arn
  handler          = "list_students.handler"
  runtime          = "python3.11"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      DYNAMODB_TABLE = aws_dynamodb_table.students.name
    }
  }
  tags = local.common_tags
}

# ═══════════════════════════════════════════════════════════
# API Gateway v2 (HTTP API)
# ═══════════════════════════════════════════════════════════
resource "aws_apigatewayv2_api" "enrollment_api" {
  name          = "${var.project_name}-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_headers = ["Content-Type", "Authorization"]
    allow_methods = ["GET", "POST", "OPTIONS"]
    # Cannot reference CloudFront here — that would create a dependency cycle.
    # API Gateway sits behind CloudFront and is not exposed directly to browsers,
    # so "*" is safe. Lock this down to the CloudFront domain after first deploy
    # by running: terraform apply -var='cors_origin=https://<cf-domain>'
    allow_origins = [var.cors_origin]
    max_age       = 300
  }
  tags = local.common_tags
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.enrollment_api.id
  name        = "$default"
  auto_deploy = true
  tags        = local.common_tags
}

resource "aws_apigatewayv2_integration" "register" {
  api_id             = aws_apigatewayv2_api.enrollment_api.id
  integration_type   = "AWS_PROXY"
  integration_uri    = aws_lambda_function.register_student.invoke_arn
  integration_method = "POST"
}

resource "aws_apigatewayv2_route" "register" {
  api_id    = aws_apigatewayv2_api.enrollment_api.id
  route_key = "POST /register"
  target    = "integrations/${aws_apigatewayv2_integration.register.id}"
}

resource "aws_apigatewayv2_integration" "list" {
  api_id             = aws_apigatewayv2_api.enrollment_api.id
  integration_type   = "AWS_PROXY"
  integration_uri    = aws_lambda_function.list_students.invoke_arn
  integration_method = "POST"
}

resource "aws_apigatewayv2_route" "list" {
  api_id    = aws_apigatewayv2_api.enrollment_api.id
  route_key = "GET /students"
  target    = "integrations/${aws_apigatewayv2_integration.list.id}"
}

resource "aws_lambda_permission" "register_apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.register_student.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.enrollment_api.execution_arn}/*/*"
}

resource "aws_lambda_permission" "list_apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.list_students.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.enrollment_api.execution_arn}/*/*"
}

# ═══════════════════════════════════════════════════════════
# S3 Bucket — Frontend Hosting
# ═══════════════════════════════════════════════════════════
resource "aws_s3_bucket" "frontend" {
  bucket        = "${var.project_name}-frontend-${random_id.bucket_suffix.hex}"
  force_destroy = true
  tags          = local.common_tags
}

resource "random_id" "bucket_suffix" {
  byte_length = 4
}

resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket                  = aws_s3_bucket.frontend.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "frontend" {
  bucket = aws_s3_bucket.frontend.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  bucket = aws_s3_bucket.frontend.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# ── OAC (Origin Access Control) — modern replacement for OAI ──
resource "aws_cloudfront_origin_access_control" "frontend" {
  name                              = "${var.project_name}-oac"
  description                       = "OAC for ${var.project_name} frontend"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Allow CloudFront to read S3
resource "aws_s3_bucket_policy" "frontend" {
  bucket = aws_s3_bucket.frontend.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowCloudFrontServicePrincipal"
      Effect = "Allow"
      Principal = {
        Service = "cloudfront.amazonaws.com"
      }
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.frontend.arn}/*"
      Condition = {
        StringEquals = {
          "AWS:SourceArn" = aws_cloudfront_distribution.frontend.arn
        }
      }
    }]
  })
}

# ═══════════════════════════════════════════════════════════
# CloudFront Distribution
# ═══════════════════════════════════════════════════════════
resource "aws_cloudfront_distribution" "frontend" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  comment             = "${var.project_name} frontend"
  price_class         = "PriceClass_100"   # US, Canada, Europe (cheapest)

  # ── Origin 1: S3 (frontend files) ──
  origin {
    domain_name              = aws_s3_bucket.frontend.bucket_regional_domain_name
    origin_id                = local.s3_origin_id
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend.id
  }

  # ── Origin 2: API Gateway ──
  origin {
    domain_name = replace(aws_apigatewayv2_api.enrollment_api.api_endpoint, "https://", "")
    origin_id   = "${var.project_name}-api-origin"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  # ── Default behaviour: serve S3 frontend ──
  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = local.s3_origin_id
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }

    min_ttl     = 0
    default_ttl = 3600
    max_ttl     = 86400
  }

  # ── /api/* path → API Gateway ──
  ordered_cache_behavior {
    path_pattern           = "/api/*"
    allowed_methods        = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "${var.project_name}-api-origin"
    viewer_protocol_policy = "https-only"
    compress               = true

    forwarded_values {
      query_string = true
      headers      = ["Origin", "Authorization", "Content-Type"]
      cookies { forward = "none" }
    }

    min_ttl     = 0
    default_ttl = 0
    max_ttl     = 0
  }

  # SPA fallback — return index.html on 403/404
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = local.common_tags
}

# ═══════════════════════════════════════════════════════════
# S3 Object — upload index.html with API URL injected
# ═══════════════════════════════════════════════════════════
resource "aws_s3_object" "index" {
  bucket       = aws_s3_bucket.frontend.id
  key          = "index.html"
  content_type = "text/html"

  content = templatefile("${path.module}/../frontend/index.html", {
    api_endpoint = aws_apigatewayv2_api.enrollment_api.api_endpoint
  })

  etag = md5(templatefile("${path.module}/../frontend/index.html", {
    api_endpoint = aws_apigatewayv2_api.enrollment_api.api_endpoint
  }))

  tags = local.common_tags
}
