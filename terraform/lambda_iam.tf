resource "aws_iam_role" "image_processor" {
  name = "${var.project_name}-${var.environment}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Principal = {
          Service = "lambda.amazonaws.com"
        }

        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "image_processor" {
  name = "/aws/lambda/${var.project_name}-${var.environment}-image-processor"

  retention_in_days = 14

  tags = local.common_tags
}


resource "aws_iam_role_policy" "image_processor" {
  name = "${var.project_name}-${var.environment}-lambda-policy"
  role = aws_iam_role.image_processor.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid    = "ReadOriginalImages"
        Effect = "Allow"

        Action = [
          "s3:GetObject"
        ]

        Resource = "${aws_s3_bucket.images["original"].arn}/*"
      },
      {
        Sid    = "WriteProcessedImages"
        Effect = "Allow"

        Action = [
          "s3:PutObject"
        ]

        Resource = "${aws_s3_bucket.images["processed"].arn}/*"
      },
      {
        Sid    = "ConsumeSQSMessages"
        Effect = "Allow"

        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility"
        ]

        Resource = aws_sqs_queue.image_processing.arn
      },
      {
        Sid    = "WriteLambdaLogs"
        Effect = "Allow"

        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]

        Resource = "${aws_cloudwatch_log_group.image_processor.arn}:*"
      },
      {
        Sid    = "AllowSNSNotifications"
        Effect = "Allow"

        Action = [
          "sns:Publish"
        ]

        Resource = aws_sns_topic.image_processing_notifications.arn
      }

    ]
  })
}
