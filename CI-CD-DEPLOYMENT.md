# CI/CD and Deployment Guide

This document explains how the GitHub Actions workflows deploy and destroy the AWS Serverless Image Processing Pipeline, how AWS authentication and Terraform remote state are bootstrapped, and how to configure the repository before running the workflows.

For the application architecture, image-processing behavior, AWS services, and project overview, see the [main README](README.md).

## 1. CI/CD architecture

The repository contains two workflows:

| Workflow file | Purpose | Trigger |
|---|---|---|
| `.github/workflows/terraform.yaml` | Build Lambda package, validate Terraform, create a plan, and apply approved changes | Push/PR targeting `master`, or manual dispatch (workflow conditions determine which jobs run) |
| `.github/workflows/terraform-destroy.yaml` | Generate and apply an approved destroy plan | Manual dispatch only; requires confirmation and the `master` branch |

### Deployment workflow

```mermaid
flowchart TD
    A[Push or pull request to master] --> B[Build or restore Lambda package]
    B --> C[Terraform format and validation]
    C --> D{Eligible for AWS plan?}
    D -->|Pull request| E[Validation only]
    D -->|Push to master or manual run on master| F[AWS authentication through OIDC]
    F --> G[Terraform init and plan]
    G --> H[Upload saved plan and tfplan.txt]
    H --> I{Terraform changes detected?}
    I -->|No| J[Skip Apply]
    I -->|Yes| K[production environment approval]
    K --> L[Apply the reviewed saved plan]
```

The deployment workflow has four jobs:

1. **`lambda-package`** — checks the GitHub Actions cache. On a cache miss, it installs production dependencies inside the AWS Lambda Node.js 22 container and creates `function.zip`. On a cache hit, it restores the existing ZIP. It uploads the ZIP as an artifact for downstream jobs.
2. **`terraform-validation`** — runs `terraform fmt -check -recursive`, initializes with `terraform init -backend=false`, and runs `terraform validate`. It does not need AWS credentials.
3. **`terraform-plan`** — on eligible runs from `master`, authenticates to AWS using OIDC, initializes the S3 backend, and creates a saved plan. It generates `tfplan.txt` for human review and uploads both the binary plan and readable text as an artifact.
4. **`terraform-apply`** — runs only when Terraform reports changes. It uses the protected GitHub environment `production`, downloads the saved plan artifact, and applies that exact plan. It does not generate a new plan after approval.

Pull requests run validation without AWS credentials. The plan job is restricted to eligible runs on `master`.

### Terraform exit-code handling and conditional Apply

The plan step uses:

```bash
terraform plan -input=false -detailed-exitcode -out=tfplan
```

The Terraform setup action's wrapper is disabled in the plan job (`terraform_wrapper: false`) so the shell receives Terraform's actual exit code.

| Exit code | Meaning | Workflow result |
|---|---|---|
| `0` | Plan succeeded with no changes | `has_changes=false`; Apply is skipped |
| `1` | Terraform plan failed | Plan job fails; Apply does not run |
| `2` | Plan succeeded and changes were found | `has_changes=true`; Apply can proceed to the approval gate |

The plan job exposes `has_changes` as a job output. The Apply job checks that output and does not request approval when there are no changes.

### Lambda package cache and artifact transfer

The Lambda package cache key is based on:

- `image_processing_application/src/**`
- `image_processing_application/package.json`
- `image_processing_application/package-lock.json`
- The Node.js 22/Linux AMD64 package identifier in the key

When these inputs remain unchanged, the workflow restores the existing `function.zip` and skips dependency installation and ZIP creation. When the cache key changes or the cache is unavailable, the workflow rebuilds the package in the Lambda Node.js container.

The ZIP is uploaded as a workflow artifact on every run, including cache-hit runs. This is intentional: GitHub Actions jobs run on separate runners, and artifacts transfer the package from the package job to the validation, plan, and apply jobs.

The Lambda package artifact is retained for **5 days**. Artifact retention is separate from cache retention and eviction. If the cache is unavailable, the workflow builds the ZIP again.

### Destroy workflow

The separate `.github/workflows/terraform-destroy.yaml` workflow is manual-only. It requires the `confirm_destroy` input to be set to `yes` and restricts execution to `master`.

Its process is:

1. Prepare or restore the Lambda ZIP required during Terraform configuration evaluation.
2. Authenticate to AWS through OIDC and initialize the existing remote backend.
3. Generate a saved destroy plan using `terraform plan -destroy`.
4. Generate `destroy-plan.txt` and upload it with the binary `destroy.tfplan` artifact.
5. If managed resources are found, wait for approval through the protected `production` GitHub environment.
6. Apply the exact saved destroy plan using `terraform apply destroy.tfplan`.

If there are no managed resources to destroy, the Apply job is skipped.

**Destructive behavior:** Both application S3 buckets are configured with `force_destroy = true`. Destroying the application infrastructure empties and deletes those buckets, including object versions and delete markers. This is intended for this practice project. The separate Terraform state bucket is not managed by the application Terraform state and must be retained.

## 2. Bootstrap prerequisites

The pipeline depends on a few resources that must be created before the application workflow can run. These are bootstrap resources and are intentionally managed separately from the application Terraform configuration.

### AWS account and region

- An active AWS account with permissions to create the bootstrap resources and the project infrastructure.
- The project region used in this configuration is `ap-south-1` (Mumbai).
- The GitHub Actions IAM role must have the permissions required for Terraform state access and for managing the application resources. Scope permissions to project resources wherever the AWS API supports resource-level authorization.

### Terraform remote-state bucket

Create a dedicated S3 bucket for Terraform state before running `terraform init` with the S3 backend. Configure the bucket with:

- S3 versioning enabled
- Server-side encryption enabled
- All S3 Block Public Access settings enabled
- Bucket owner enforced object ownership

The bucket name must match the `bucket` value in `terraform/backend.tf`. The configured backend uses:

```hcl
terraform {
  backend "s3" {
    bucket       = "<YOUR_TERRAFORM_STATE_BUCKET>"
    key          = "image-processing/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

The state bucket is a bootstrap resource. Do not add it to the application Terraform state or include it in the application destroy workflow. Keep it after destroying the application resources. S3 versioning provides recovery options for previous state object versions; it is not a replacement for access control or backups.

### GitHub OIDC identity provider

Create an IAM identity provider in AWS with:

- Provider URL: `https://token.actions.githubusercontent.com`
- Audience: `sts.amazonaws.com`

The GitHub Actions workflow requests an OIDC token and uses it to assume an AWS IAM role. This avoids storing long-lived AWS access keys in GitHub repository secrets.

### GitHub Actions IAM role

Create an IAM role for GitHub Actions and configure its trust policy to allow only the intended GitHub repository and workflow contexts. The trust policy must match:

- The repository owner and repository
- The deployment branch (`master` in the current workflow)
- The GitHub environment (`production`) used by the protected Apply and Destroy Apply jobs
- The `sts.amazonaws.com` audience

Use the exact OIDC subject format shown by your configured GitHub trust policy. If the repository is renamed, transferred, or the branch/environment changes, update and test the trust policy.

Attach a permissions policy that allows the role to:

- Read, write, and lock the configured Terraform state and lock object in the dedicated state bucket
- Read the required AWS resource metadata during Terraform refresh and planning
- Create, update, read, and delete the application resources during Apply and Destroy
- Perform required service-specific operations, such as managing S3, SQS, Lambda, IAM, SNS, and CloudWatch resources

Keep permissions as narrow as practical. Some AWS APIs require `Resource: "*"`; use conditions or other supported restrictions where possible. Do not assume that a policy that permits Plan automatically permits Apply or Destroy. Actual API calls during creation and deletion can reveal additional required permissions. Add permissions based on the specific AccessDenied action and resource rather than granting unrestricted account-wide access.

The current project uses one IAM role for Plan, Apply, and Destroy. This is simpler for a learning project, but means the Plan job's role also has deployment permissions. A separate read-only planning role is a possible hardening improvement.

## 3. GitHub repository configuration

Add the following repository-level Actions variables under **Settings → Secrets and variables → Actions → Variables**:

| Variable | Value / purpose |
|---|---|
| `TF_VERSION` | Terraform CLI version used by the workflows |
| `AWS_REGION` | `ap-south-1` |
| `PROJECT_NAME` | `image-processing` |
| `ENVIRONMENT` | `dev` |

Add the following Actions secrets under **Settings → Secrets and variables → Actions → Secrets**:

| Secret | Purpose |
|---|---|
| `AWS_ROLE_ARN` | ARN of the GitHub Actions IAM role assumed through OIDC; this is a role ARN, not an AWS access key |
| `NOTIFICATION_EMAIL` | Email endpoint used for the SNS email subscription |

Do not put actual credentials, access keys, personal email addresses, or account-specific sensitive values in the README or workflow YAML. Keep secrets in GitHub Actions secrets and Terraform variable values in the appropriate secure configuration.

### Configure the `production` environment

Create a GitHub Actions environment named **`production`**:

1. Open repository **Settings → Environments**.
2. Create an environment named `production`.
3. Add required reviewers.
4. Restrict deployment branches to the intended branch, currently `master`.

Both the normal Apply job and Destroy Apply job reference this environment. The environment approval gate prevents those jobs from proceeding until an authorized reviewer approves the deployment.

## 4. Deploy the infrastructure

### First-time deployment through GitHub Actions

Before triggering the workflow, confirm that the Terraform backend bucket, OIDC provider, IAM role, permissions policy, repository variables/secrets, and `production` environment are ready.

1. Push the project to the `master` branch, or manually start **Terraform Infrastructure Pipeline** from the Actions tab.
2. The Lambda package job builds or restores `function.zip` and uploads it as an artifact.
3. The validation job runs formatting and configuration validation.
4. The plan job authenticates through OIDC, initializes the remote backend, and generates the Terraform plan.
5. Download the `terraform-plan` artifact and inspect `tfplan.txt`. Review every resource action and check that the remote-state bucket is not being created, changed, or destroyed by the application configuration.
6. If changes exist and the plan is correct, approve the `production` deployment.
7. The Apply job downloads and applies the same saved `tfplan` artifact that you reviewed.

If the plan reports no changes, the Apply job is skipped automatically.

### Local Terraform commands (optional)

For local validation or investigation, use the Terraform directory:

```bash
cd terraform
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan
```

The remote backend bucket must already exist before `terraform init`. The Lambda `function.zip` must also exist at the path referenced by `lambda.tf`; the GitHub Actions workflow prepares it automatically. If building locally, use the Lambda-compatible packaging approach described in the project workflow.

## 5. Destroy the application infrastructure

Use the separate **Terraform Destroy Pipeline** workflow only when you intentionally want to remove the application infrastructure.

1. Open **Actions → Terraform Destroy Pipeline**.
2. Select the `master` branch.
3. Set `confirm_destroy` to `yes` and manually start the workflow.
4. Wait for the Destroy Plan job to complete.
5. Download the `terraform-destroy-plan` artifact and inspect `destroy-plan.txt` carefully.
6. Confirm that only the intended application resources are listed. The dedicated Terraform state bucket must not appear in the destroy plan.
7. If the plan is correct, approve the `production` deployment.
8. The Destroy Apply job downloads and applies the exact saved `destroy.tfplan` file.

The destroy workflow can partially fail if the IAM role is missing permissions or if AWS rejects an operation. After any failed or partial destroy, update the IAM permissions based on the actual error, then run the workflow again to generate a fresh destroy plan from the current remote state. Do not reuse an old saved plan after the infrastructure or state has changed.

### S3 data deletion warning

The application S3 buckets use `force_destroy = true`. This allows Terraform to remove bucket contents, including object versions and delete markers, when deleting the buckets. This is destructive and the content is not recoverable after permanent deletion. Back up or replicate any data that must be retained before running the destroy workflow.

### Preserve the Terraform backend

The dedicated state bucket is separate from the application state and is not part of the application Terraform configuration. Do not manually delete the bucket, its state object, or its lock object as part of application cleanup. After a successful destroy, the remote state should still exist, while the application's managed resource list is empty.



Return to the [main project README](README.md) for the application architecture and image-processing details.
