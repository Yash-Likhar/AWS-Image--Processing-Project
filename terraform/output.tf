output "bucket_names" {
  description = "Created image storage buckets"

  value = {
    for name, bucket in aws_s3_bucket.images :
    name => bucket.bucket
  }
}

output "bucket_arns" {
  value = {
    for name, bucket in aws_s3_bucket.images :
    name => bucket.arn
  }
}


output "sqs_main_queue_url" {
  description = "Image processing main SQS queue URL"
  value       = aws_sqs_queue.image_processing.url
}

output "sqs_main_queue_arn" {
  description = "Image processing main SQS queue ARN"
  value       = aws_sqs_queue.image_processing.arn
}

output "sqs_dlq_url" {
  description = "Image processing DLQ URL"
  value       = aws_sqs_queue.image_processing_dlq.url
}

output "sqs_dlq_arn" {
  description = "Image processing DLQ ARN"
  value       = aws_sqs_queue.image_processing_dlq.arn
}

output "lambda_execution_role_arn" {
  description = "IAM execution role ARN for image processor Lambda"
  value       = aws_iam_role.image_processor.arn
}