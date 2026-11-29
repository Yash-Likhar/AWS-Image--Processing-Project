
resource "aws_lambda_function" "image_processor" {
  function_name = "${var.project_name}-${var.environment}-image-processor"

  role = aws_iam_role.image_processor.arn

  runtime       = "nodejs22.x"
  handler       = "src/index.handler"
  architectures = ["x86_64"]


  filename         = "${path.module}/../image_processing_application/function.zip"
  source_code_hash = filebase64sha256("${path.module}/../image_processing_application/function.zip")


  memory_size = 1024
  timeout     = 120

  environment {
    variables = {
      ORIGINAL_BUCKET  = aws_s3_bucket.images["original"].bucket
      PROCESSED_BUCKET = aws_s3_bucket.images["processed"].bucket
      SNS_TOPIC_ARN    = aws_sns_topic.image_processing_notifications.arn
    }
  }

  tags = local.common_tags

  depends_on = [
    aws_cloudwatch_log_group.image_processor
  ]
}
