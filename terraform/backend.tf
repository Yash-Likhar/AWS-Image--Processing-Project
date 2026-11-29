terraform {
  backend "s3" {
    bucket       = "image-processing-tfstate-240671460066-cc6099ef"
    key          = "image-processing/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
