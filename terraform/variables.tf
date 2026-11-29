variable "aws_region" {
  description = "AWS deployment region"
  type        = string

}

variable "project_name" {
  description = "Project name"
  type        = string

}

variable "environment" {
  description = "Deployment environment"
  type        = string

}


variable "notification_email" {
  description = "Email address for image processing notifications"
  type        = string
}
