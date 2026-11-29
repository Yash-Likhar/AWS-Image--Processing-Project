resource "aws_cloudwatch_metric_alarm" "dlq_messages" {
  alarm_name        = "${var.project_name}-${var.environment}-dlq-messages"
  alarm_description = "Alert when messages arrive in the image processing DLQ"

  namespace   = "AWS/SQS"
  metric_name = "ApproximateNumberOfMessagesVisible"

  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"

  dimensions = {
    QueueName = aws_sqs_queue.image_processing_dlq.name
  }

  alarm_actions = [
    aws_sns_topic.image_processing_notifications.arn
  ]

  treat_missing_data = "notBreaching"
}
