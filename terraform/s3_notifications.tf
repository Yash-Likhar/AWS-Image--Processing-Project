
resource "aws_s3_bucket_notification" "image_upload" {
  bucket = aws_s3_bucket.images["original"].id

  queue {
    queue_arn = aws_sqs_queue.image_processing.arn
    events    = ["s3:ObjectCreated:*"]

    filter_prefix = "uploads/"
  }

  depends_on = [
    aws_sqs_queue_policy.allow_s3_to_send
  ]
}
