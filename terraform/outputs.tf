output "cloudfront_url" {
  description = "CloudFront URL — open this in your browser"
  value       = "https://${aws_cloudfront_distribution.frontend.domain_name}"
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID (used to invalidate cache)"
  value       = aws_cloudfront_distribution.frontend.id
}

output "api_endpoint" {
  description = "API Gateway direct endpoint"
  value       = aws_apigatewayv2_api.enrollment_api.api_endpoint
}

output "s3_bucket_name" {
  description = "S3 bucket name for frontend files"
  value       = aws_s3_bucket.frontend.bucket
}

output "dynamodb_table_name" {
  description = "DynamoDB table name"
  value       = aws_dynamodb_table.students.name
}

output "sns_topic_arn" {
  description = "SNS Topic ARN"
  value       = aws_sns_topic.student_enrollment.arn
}

output "lock_cors_cmd" {
  description = "Run this after first deploy to restrict CORS to CloudFront only"
  value       = "terraform apply -var='cors_origin=https://${aws_cloudfront_distribution.frontend.domain_name}'"
}

output "redeploy_frontend_cmd" {
  description = "Run this after editing index.html to push changes"
  value       = "terraform apply -target=aws_s3_object.index && aws cloudfront create-invalidation --distribution-id ${aws_cloudfront_distribution.frontend.id} --paths '/*'"
}
