resource "aws_lambda_event_source_mapping" "image_processing" {
  event_source_arn = aws_sqs_queue.image_processing.arn
  function_name    = aws_lambda_function.image_processor.arn

  batch_size = 5

  function_response_types = [
    "ReportBatchItemFailures"
  ]

  enabled = true
}
