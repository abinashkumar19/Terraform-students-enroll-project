# 🎓 Student Enrollment System — Full AWS Stack

Complete serverless enrollment portal with CloudFront CDN.

## Architecture

```
User Browser
    │
    ▼
CloudFront (CDN — global edge locations)
    │
    ├── /* (S3 origin) ──────► S3 Bucket (index.html)
    │
    └── /api/* (API origin) ─► API Gateway (HTTP API)
                                    │
                                    ├── POST /register ─► Lambda: register.py
                                    │                         │
                                    │                         ├── DynamoDB.putItem()
                                    │                         └── SNS.publish()
                                    │                             └── Email → Student 📧
                                    │
                                    └── GET  /students ─► Lambda: list_students.py
                                                              │
                                                              └── DynamoDB.scan()
```

## AWS Resources Created

| Resource | Name | Purpose |
|---|---|---|
| CloudFront Distribution | `student-enrollment-*` | CDN — global HTTPS access |
| S3 Bucket | `student-enrollment-frontend-****` | Hosts index.html (private, OAC) |
| API Gateway v2 | `student-enrollment-api` | HTTP API with CORS |
| Lambda | `student-enrollment-register-student` | Register + send SNS email |
| Lambda | `student-enrollment-list-students` | List all students |
| DynamoDB | `student-enrollment-students` | Student records + EmailIndex GSI |
| SNS Topic | `student-enrollment-enrollment-notifications` | Email notifications |
| IAM Role | `student-enrollment-lambda-role` | Lambda execution permissions |

## Deploy in 3 Steps

### 1. Prerequisites
```bash
terraform --version   # >= 1.3
aws configure         # set access key, secret, region=us-east-1
```

### 2. Deploy Everything
```bash
cd terraform/
terraform init
terraform plan
terraform apply
```

⏱ Takes ~3–5 minutes (CloudFront distribution creation takes longest).

### 3. Access the App
After apply completes, Terraform prints:
```
cloudfront_url = "https://d1abc123xyz.cloudfront.net"
```

Open that URL in any browser — it works globally via CloudFront edge locations. ✅

> **Note:** The first CloudFront deployment can take up to 15 minutes to propagate globally. The URL works immediately but may be slow in some regions initially.

## Email Flow (SNS)

1. Student registers → Lambda runs
2. Lambda calls `SNS.subscribe(email)` → student's email joins the topic
3. **Student receives:** AWS subscription confirmation email → they click "Confirm"
4. Lambda calls `SNS.publish()` → enrollment notification sent
5. After confirmation, all future notifications go to that email

> For production with instant HTML emails (no subscription confirm step), replace SNS with **Amazon SES**.

## Re-deploy Frontend After Edits

```bash
cd terraform/
terraform apply -target=aws_s3_object.index

# Invalidate CloudFront cache so users get the new version immediately
aws cloudfront create-invalidation \
  --distribution-id $(terraform output -raw cloudfront_distribution_id) \
  --paths "/*"
```

## Variables (terraform.tfvars)

```hcl
aws_region   = "us-east-1"
project_name = "student-enrollment"
environment  = "dev"
```

## Destroy Everything

```bash
cd terraform/
terraform destroy
```

## Project Structure

```
terraform-student-enrollment/
├── terraform/
│   ├── main.tf          ← All AWS resources (S3, CloudFront, API GW, Lambda, DynamoDB, SNS)
│   ├── variables.tf     ← Input variables
│   └── outputs.tf       ← CloudFront URL, S3 bucket, API endpoint, etc.
├── lambda/
│   ├── register.py      ← POST /register handler + SNS email
│   └── list_students.py ← GET /students handler
├── frontend/
│   └── index.html       ← Advanced UI (auto API URL injected by Terraform)
└── README.md
```
