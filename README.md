<div align="center">

# 🎓 Student Enrollment System — Serverless on AWS (Terraform)

### A fully **serverless** enrollment portal: **CloudFront** + **S3** static site → **API Gateway** → **Lambda** → **DynamoDB** + **SNS**, all provisioned with **Terraform**

<p>
<img src="https://img.shields.io/badge/Terraform-IaC-7B42BC?style=for-the-badge&logo=terraform&logoColor=white"/>
<img src="https://img.shields.io/badge/AWS%20Lambda-Serverless-FF9900?style=for-the-badge&logo=awslambda&logoColor=white"/>
<img src="https://img.shields.io/badge/API%20Gateway-HTTP%20API-CC2264?style=for-the-badge&logo=amazonapigateway&logoColor=white"/>
<img src="https://img.shields.io/badge/DynamoDB-NoSQL-4053D6?style=for-the-badge&logo=amazondynamodb&logoColor=white"/>
</p>
<p>
<img src="https://img.shields.io/badge/CloudFront-CDN-8C4FFF?style=for-the-badge&logo=amazoncloudfront&logoColor=white"/>
<img src="https://img.shields.io/badge/Amazon%20S3-Static%20Site-569A31?style=for-the-badge&logo=amazons3&logoColor=white"/>
<img src="https://img.shields.io/badge/Amazon%20SNS-Notifications-CC2264?style=for-the-badge&logo=amazonsns&logoColor=white"/>
<img src="https://img.shields.io/badge/Python-Lambda-3776AB?style=for-the-badge&logo=python&logoColor=white"/>
</p>

</div>

---

## 🎯 Overview

A student can register through a static web page; the request flows through CloudFront to an API-Gateway-fronted Lambda that stores the record in DynamoDB and publishes a welcome notification via SNS. No servers to manage.

| 🧩 Component | 📄 Source | 📝 Role |
|:--|:--|:--|
| 🌐 CDN | Terraform | CloudFront distribution (global edge) |
| 🪣 Static site | `frontend/index.html` | Enrollment form (served from S3 via CloudFront) |
| 🌐 API | Terraform | API Gateway **HTTP API** (`/api/*`) |
| 🪄 register | `lambda/register.py` | Validates email → `DynamoDB.putItem` + `SNS.publish` |
| 🪄 list | `lambda/list_students.py` | Returns all enrolled students |
| 🗄 Data | Terraform | DynamoDB `students` table (`PAY_PER_REQUEST`, `studentId` key) |

---

## 🏗 Architecture

```mermaid
flowchart TD
    U["🌍 User Browser"] -->|"HTTPS"| CF["🌐 CloudFront (CDN)"]

    CF -->|"/*  static"| S3[("🪣 S3 Bucket<br/>index.html")]
    CF -->|"/api/*"| APIGW["🌐 API Gateway<br/>HTTP API"]

    APIGW -->|"POST /register"| REG["🪄 Lambda: register.py"]
    APIGW -->|"GET /students"| LIST["🪄 Lambda: list_students.py"]

    REG -->|"putItem"| DDB[("🗄 DynamoDB: students")]
    REG -->|"publish"| SNS["📣 SNS topic<br/>welcome email"]
    LIST -->|"scan"| DDB

    style U fill:#4285F4,color:#fff
    style CF fill:#8C4FFF,color:#fff
    style S3 fill:#569A31,color:#fff
    style APIGW fill:#CC2264,color:#fff
    style REG fill:#FF9900,color:#fff
    style LIST fill:#FF9900,color:#fff
    style DDB fill:#4053D6,color:#fff
    style SNS fill:#CC2264,color:#fff
```

---

## 🚀 Setup — Step by Step

### 1️⃣ Prerequisites

- AWS CLI configured · Terraform ≥ 1.3

### 2️⃣ Provision the infrastructure

```bash
cd terraform
terraform init
terraform apply          # creates DynamoDB, Lambdas, API Gateway, S3, CloudFront, SNS
```

> ℹ️ CloudFront ACM certificates must live in `us-east-1`; the config already declares a `us_east_1` provider alias for that.

### 3️⃣ Deploy the frontend

Upload `frontend/index.html` to the S3 bucket from `terraform output`, then invalidate the CloudFront cache:

```bash
aws s3 cp frontend/index.html s3://<bucket-from-output>/
aws cloudfront create-invalidation --distribution-id <id> --paths "/*"
```

### 4️⃣ Use it

Open the CloudFront URL, submit the form, and confirm the SNS subscription email to receive welcome notifications.

---

## 🔌 API Reference

| Method | Endpoint | Lambda | Purpose |
|:--|:--|:--|:--|
| `POST` | `/register` | `register.py` | Validate + store student, publish SNS |
| `GET` | `/students` | `list_students.py` | List enrolled students |

Lambda config via environment variables: `DYNAMODB_TABLE`, `SNS_TOPIC_ARN`.

---

## 📁 Repository Layout

```text
.
├── terraform/
│   ├── main.tf          # DynamoDB, Lambda, API Gateway, S3, CloudFront, SNS
│   ├── variables.tf
│   └── outputs.tf
├── lambda/
│   ├── register.py      # POST /register → DynamoDB + SNS
│   └── list_students.py # GET /students
└── frontend/
    └── index.html       # enrollment form
```

---

<div align="center">

### ⭐ 100% Serverless — Terraform · Lambda · API Gateway · DynamoDB · CloudFront

</div>
