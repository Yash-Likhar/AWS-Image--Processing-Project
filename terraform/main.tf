resource "random_id" "suffix" {
  byte_length = 4
}

locals {
  bucket_names = {
    original = "${var.project_name}-${var.environment}-original-${random_id.suffix.hex}"

    processed = "${var.project_name}-${var.environment}-processed-${random_id.suffix.hex}"
  }

  common_tags = {
    Application = "ImageProcessing"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket" "images" {
  for_each = local.bucket_names

  bucket = each.value

  force_destroy = false

  tags = merge(local.common_tags, {
    Name       = each.value
    BucketType = each.key
  })
}
