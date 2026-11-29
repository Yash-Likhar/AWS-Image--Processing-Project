resource "aws_sqs_queue" "image_processing_dlq" {
  name = "${var.project_name}-${var.environment}-dlq-${random_id.suffix.hex}"

  message_retention_seconds = 1209600
  receive_wait_time_seconds = 20

  sqs_managed_sse_enabled = true

  tags = local.common_tags
}

resource "aws_sqs_queue" "image_processing" {
  name = "${var.project_name}-${var.environment}-queue-${random_id.suffix.hex}"

  message_retention_seconds  = 345600
  visibility_timeout_seconds = 720
  receive_wait_time_seconds  = 20

  sqs_managed_sse_enabled = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.image_processing_dlq.arn
    maxReceiveCount     = 3
  })

  tags = local.common_tags
}


resource "aws_sqs_queue_redrive_allow_policy" "image_processing_dlq" {
  queue_url = aws_sqs_queue.image_processing_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns = [
      aws_sqs_queue.image_processing.arn
    ]
  })
}
