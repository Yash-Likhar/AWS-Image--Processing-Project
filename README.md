# AWS Serverless Image Processing Pipeline

A serverless image processing application built using AWS, Terraform, Node.js, and Sharp. The project automatically processes uploaded images, generates optimized versions and thumbnails, and handles invalid files through a rejection workflow.

## Architecture

```mermaid
flowchart TD
    A[User uploads image] --> B[Original S3 Bucket]
    B -->|S3 Event| C[SQS Main Queue]
    C --> D[Lambda - Node.js + Sharp]

    D -->|Valid image| E[Image Optimization]
    E --> F[Processed S3 Bucket]

    D -->|Invalid image| G[Rejected Folder]
    D -->|Publish notification| H[SNS Email]

    C -->|Repeated failures| I[SQS DLQ]
    I --> J[CloudWatch Alarm]
    J --> H
```

## Project Overview

The application uses an event-driven architecture:

1. A user uploads an image to the original S3 bucket under the `uploads/` prefix.
2. Amazon S3 sends an event notification to an SQS queue.
3. AWS Lambda polls the queue and processes incoming messages.
4. Sharp validates and processes supported images.
5. Optimized images and thumbnails are saved to the processed S3 bucket.
6. Invalid or unsupported files are copied to the `rejected/` folder.
7. Amazon SNS sends email notifications when an invalid file is rejected.
8. Failed messages can be moved to a Dead Letter Queue (DLQ), monitored by a CloudWatch alarm that sends an SNS notification.

## AWS Services Used

| Service | Purpose |
|---|---|
| Amazon S3 | Stores original and processed images |
| Amazon SQS | Buffers image-processing events |
| SQS Dead Letter Queue | Stores messages that exceed the retry limit |
| AWS Lambda | Runs the image-processing application |
| AWS IAM | Manages permissions between AWS services |
| Amazon SNS | Sends email notifications |
| Amazon CloudWatch | Stores Lambda logs and monitors DLQ messages |
| Terraform | Provisions AWS infrastructure |

## Technology Stack

- **Node.js 22.x** – Lambda application runtime
- **Sharp** – Image resizing, optimization, and thumbnail generation
- **AWS SDK for JavaScript v3** – AWS service integration
- **Terraform** – Infrastructure as Code
- **Docker** – Builds dependencies compatible with the Lambda runtime
- **Git and GitHub** – Source-code management

## Image Processing Workflow

### Supported Image Formats

- JPEG
- PNG
- WebP
- HEIF / AVIF (supported through Sharp)

### Image Validation

The application performs validation before processing:

- Maximum file size: 10 MB
- Maximum pixel count: 40 million
- Checks image metadata and format
- Rejects unsupported or corrupted files

### Image Transformations

For valid images, the application:

- Resizes images within a maximum dimension of 1920 × 1920 pixels.
- Converts optimized output to JPEG.
- Generates thumbnails within a maximum dimension of 300 × 300 pixels.
- Uses Sharp compression settings to reduce image size.

### Processed Bucket Structure

```text
Processed S3 Bucket
├── optimized/
├── thumbnails/
└── rejected/
```

Invalid files are copied into the `rejected/` folder with rejection information stored in object metadata.

## Error Handling and Monitoring

- SQS provides buffering and retry handling.
- Lambda uses partial batch failure reporting so failed messages can be retried independently.
- Messages that exceed the configured receive limit are moved to the DLQ.
- CloudWatch monitors visible DLQ messages.
- SNS sends email notifications for rejected files and DLQ alerts.

## Infrastructure as Code

Terraform provisions the AWS resources, including:

- S3 buckets and security configurations
- S3 event notifications
- SQS queue and DLQ
- SQS queue policies
- Lambda function and IAM roles
- Lambda event source mapping
- SNS topic and email subscription
- CloudWatch log group and alarm

## Project Structure

```text
AWS-Image-Processing-Project/
│
├── image_processing_application/
│   ├── src/
│   │   └── index.js
│   ├── package.json
│   └── package-lock.json
│
├── terraform/
│   ├── versions.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── s3-security.tf
│   ├── s3-notifications.tf
│   ├── sqs.tf
│   ├── sqs-policy.tf
│   ├── lambda.tf
│   ├── lambda-iam.tf
│   ├── lambda-sqs.tf
│   ├── sns.tf
│   ├── cloudwatch.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
│
└── .gitignore
```

## Prerequisites

- An active AWS account
- AWS CLI configured with appropriate credentials
- Terraform installed
- Node.js and npm
- Docker Desktop
- Git

## Deployment

### 1. Clone the Repository

```bash
git clone https://github.com/Yash-Likhar/AWS-Image--Processing-Project.git
cd AWS-Image--Processing-Project
```

### 2. Configure Terraform Variables

Navigate to the Terraform directory:

```bash
cd terraform
```

Create your local variables file from the example:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Update the values in `terraform.tfvars`, including your notification email address.

### 3. Prepare the Lambda Deployment Package

The Lambda application uses Node.js dependencies, including Sharp and AWS SDK packages.

Build the deployment ZIP using the Docker-based dependency packaging workflow. Ensure that the ZIP contains the application source, `package.json`, and the required `node_modules` directory.

The deployment package must be available at the path configured in `lambda.tf` before deploying the infrastructure.

### 4. Initialize Terraform

```bash
terraform init
```

### 5. Validate the Configuration

```bash
terraform validate
```

### 6. Review the Infrastructure Plan

```bash
terraform plan
```

### 7. Deploy the Infrastructure

```bash
terraform apply
```

Review and approve the Terraform changes.

## Testing

1. Upload a supported image to the original S3 bucket under `uploads/`.
2. Verify that the Lambda function processes the message.
3. Check the processed S3 bucket for optimized images and thumbnails.
4. Upload an unsupported file and verify that it appears under `rejected/`.
5. Verify that the rejection email notification is received.
6. Test DLQ monitoring by observing the CloudWatch alarm when messages reach the DLQ.

## Security Considerations

- S3 public access is blocked.
- S3 server-side encryption is enabled.
- S3 bucket ownership is configured with Bucket Owner Enforced.
- IAM permissions follow resource-specific access policies.
- Terraform state files, local variables files, and generated deployment packages are excluded from Git.

## Project Status

### Implemented

- AWS infrastructure provisioned using Terraform.
- S3 to SQS event-driven integration.
- Node.js Lambda image processing using Sharp.
- Image optimization and thumbnail generation.
- Invalid file rejection and SNS email notifications.
- SQS Dead Letter Queue configuration.
- CloudWatch alarm for DLQ monitoring.
- SNS email notification for DLQ alerts.

### Planned

- GitHub Actions pipeline for Terraform validation, planning, and deployment.
- AWS authentication through GitHub Actions OIDC.
- Improved application testing and deployment automation.

## Future Improvements

- Automate infrastructure deployment using GitHub Actions.
- Implement secure AWS authentication using OIDC.
- Add automated testing for image validation and processing.

## Author

**Yash Likhar**

[GitHub Profile](https://github.com/Yash-Likhar)

---

*This project was built as a hands-on learning project to understand AWS serverless architecture, event-driven processing, Infrastructure as Code, and cloud operations.*