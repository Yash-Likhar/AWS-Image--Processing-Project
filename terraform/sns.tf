resource "aws_sns_topic" "image_processing_notifications" {
  name = "${var.project_name}-${var.environment}-notifications"

  tags = local.common_tags
}


resource "aws_sns_topic_subscription" "email_notification" {
  topic_arn = aws_sns_topic.image_processing_notifications.arn
  protocol  = "email"
  endpoint  = var.notification_email
}
