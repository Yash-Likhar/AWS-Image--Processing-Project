# AWS Serverless Image Processing Pipeline

A serverless image-processing application built with **AWS, Terraform, Node.js 22, and Sharp**. The application processes images uploaded to Amazon S3, generates optimized images and thumbnails, and routes invalid files through a rejection and notification workflow.

The project demonstrates event-driven AWS architecture, Infrastructure as Code, message-based processing, monitoring, and automated infrastructure management.

> **CI/CD and deployment:** The GitHub Actions workflows, AWS OIDC setup, Terraform remote-state bootstrap, repository configuration, deployment procedure, and destroy procedure are documented separately in the [CI/CD and Deployment Guide](CI-CD-DEPLOYMENT.md).

## Architecture

```mermaid
flowchart TD
    A[User uploads file] --> B[Original S3 bucket<br/>uploads/ prefix]
    B -->|ObjectCreated event| C[SQS main queue]
    C --> D[Lambda<br/>Node.js 22 + Sharp]
    D -->|Valid image| E[Validate and transform]
    E --> F[Processed S3 bucket]
    F --> G[optimized/ and thumbnails/]
    D -->|Invalid or unsupported file| H[rejected/ prefix]
    D -->|Rejection notification| I[SNS email]
    C -->|Repeated processing failures| J[SQS dead-letter queue]
    J --> K[CloudWatch alarm]
    K --> I
```

## Project overview

The application uses an event-driven architecture:

1. A user uploads an image to the original S3 bucket under the `uploads/` prefix.
2. Amazon S3 sends an object-created event to the SQS main queue.
3. AWS Lambda polls SQS and processes the event records.
4. Sharp reads image metadata and validates the uploaded file.
5. Valid images are resized and written to the processed S3 bucket.
6. Invalid or unsupported files are copied to the `rejected/` prefix with rejection information in object metadata.
7. Amazon SNS sends an email notification when an invalid file is rejected.
8. Messages that repeatedly fail processing can be moved to the SQS dead-letter queue (DLQ). A CloudWatch alarm monitors visible DLQ messages and notifies the SNS topic.

## AWS services

| Service | Purpose |
|---|---|
| Amazon S3 | Stores original uploads and processed images |
| Amazon SQS | Buffers S3 event notifications and decouples image processing |
| Amazon SQS DLQ | Holds messages that exceed the configured receive limit |
| AWS Lambda | Runs the Node.js image-processing application |
| AWS IAM | Controls permissions between AWS services |
| Amazon SNS | Sends rejection and DLQ alarm email notifications |
| Amazon CloudWatch | Stores Lambda logs and monitors DLQ message metrics |
| Terraform | Provisions and manages the AWS infrastructure |

## Technology stack

- **Node.js 22.x** — Lambda application runtime
- **Sharp** — image metadata inspection, resizing, and compression
- **AWS SDK for JavaScript v3** — AWS service integration
- **Terraform** — Infrastructure as Code
- **Docker** — builds native dependencies compatible with the Lambda Linux runtime
- **Git and GitHub** — source control
- **GitHub Actions** — CI/CD automation (details in the [CI/CD and Deployment Guide](CI-CD-DEPLOYMENT.md))
- **AWS OIDC** — short-lived AWS credentials for GitHub Actions

## Image processing

### Supported formats

The application accepts supported JPEG, PNG, WebP, and HEIF-family image inputs, including AVIF where recognized and supported by the installed Sharp/libvips build.

### Validation

The Lambda application performs checks before processing:

- Maximum file size: **10 MB**
- Maximum pixel count: **40 million pixels**
- Image metadata and detected-format validation
- Rejection of unsupported or corrupted files and files without usable dimensions

### Transformations

For valid images, the application:

- Resizes the optimized image within **1920 × 1920** pixels without enlarging smaller images.
- Converts optimized output to JPEG using Sharp compression settings.
- Generates a thumbnail within **300 × 300** pixels.
- Writes optimized images and thumbnails to separate prefixes in the processed bucket.

### Processed bucket layout

```text
processed S3 bucket/
├── optimized/
├── thumbnails/
└── rejected/
```

Invalid files are copied under `rejected/`. Rejection information is stored in object metadata, and an SNS notification is published.

## Error handling and monitoring

- SQS buffers events so image uploads do not invoke processing synchronously.
- The Lambda event source mapping uses a batch size of **5** and partial batch failure reporting (`ReportBatchItemFailures`).
- Failed records can be retried independently instead of retrying every record in a batch.
- The main queue uses a dead-letter queue after the configured receive limit is exceeded (**3 receives** in the current configuration).
- CloudWatch Logs stores Lambda execution logs.
- A CloudWatch alarm monitors the number of visible messages in the DLQ.
- SNS sends email notifications for rejected uploads and DLQ alarms.

## Infrastructure as Code

Terraform provisions the application resources, including:

- Original and processed S3 buckets
- S3 public-access blocks, ownership controls, encryption, versioning, and lifecycle configuration
- S3-to-SQS event notification
- Main SQS queue, DLQ, queue policy, and redrive configuration
- Lambda function, execution role, and inline permissions policy
- Lambda event source mapping
- SNS topic and email subscription
- CloudWatch log group and DLQ alarm

The current application configuration manages **26 AWS and supporting resources**. The count can change as the configuration evolves.

The application uses an S3 remote backend for Terraform state. The backend bucket is a separate bootstrap resource and is not managed by the application Terraform state. It is retained when the application infrastructure is destroyed. See the [CI/CD and Deployment Guide](CI-CD-DEPLOYMENT.md) for the backend setup and safety details.

## Repository structure

```text
AWS-Image--Processing-Project/
├── .github/
│   └── workflows/
│       ├── terraform.yaml
│       └── terraform-destroy.yaml
│
├── image_processing_application/
│   ├── src/
│   │   └── index.js
│   ├── package.json
│   └── package-lock.json
│
├── terraform/
│   ├── backend.tf
│   ├── versions.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── s3-security.tf
│   ├── s3-lifecycle.tf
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
├── .gitignore
├── CI-CD-DEPLOYMENT.md
└── README.md
```

The generated `function.zip`, `node_modules/`, local Terraform state, and actual `terraform.tfvars` file are intentionally not committed. The CI workflow builds or restores the Lambda ZIP and transfers it between jobs as an artifact.

## Testing

1. Upload a supported image to the original S3 bucket under `uploads/`.
2. Verify that the S3 event reaches the SQS main queue and that Lambda processes it.
3. Check the processed bucket for optimized images and thumbnails.
4. Upload an unsupported or corrupt file and verify that it appears under `rejected/` with rejection metadata.
5. Verify that the rejection notification is received by email.
6. For DLQ monitoring, use a controlled test that causes repeated message failures and verify the DLQ metric and CloudWatch alarm. Avoid testing with important data.

The image-processing flow has been manually smoke-tested by uploading an image and verifying the processed output in S3. Automated unit tests for the Node.js application are a possible future improvement.

## Security considerations

- Application S3 buckets block public access.
- S3 server-side encryption is enabled and bucket ownership is set to Bucket owner enforced.
- S3 versioning is enabled for application buckets.
- IAM permissions are scoped to project resources where supported by the AWS API.
- GitHub Actions obtains short-lived AWS credentials through OIDC; no long-lived AWS access keys are stored in GitHub.
- The remote Terraform state bucket is separate from application infrastructure and is protected with encryption, versioning, and public-access blocks.
- `.tfstate` files, actual `.tfvars` files, generated ZIP packages, `node_modules/`, and local secrets must not be committed.
- Terraform state and plan files can contain sensitive values. Treat saved plan files and their text reviews as sensitive. Do not place credentials or secret values in Terraform outputs, logs, or resources unnecessarily.

More detail about CI/CD permissions, plan artifacts, OIDC, and repository security is in the [CI/CD and Deployment Guide](CI-CD-DEPLOYMENT.md).


## Author

**Yash Likhar**

[GitHub Profile](https://github.com/Yash-Likhar)

---

*This project was built as a hands-on learning project to understand AWS serverless architecture, event-driven processing, Infrastructure as Code, and cloud operations.*
