import json
import boto3
import uuid
import os
import re
from datetime import datetime

dynamodb = boto3.resource("dynamodb")
sns = boto3.client("sns")

TABLE_NAME = os.environ["DYNAMODB_TABLE"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]


def validate_email(email: str) -> bool:
    pattern = r"^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$"
    return bool(re.match(pattern, email))


def send_welcome_email(student: dict):
    """
    Subscribe the student's email to SNS topic and send a welcome notification.
    For production, use SES directly for richer HTML emails.
    """
    email = student["email"]
    name = student["name"]
    course = student["course"]
    student_id = student["studentId"]

    # Subscribe the email to the SNS topic (they'll receive a confirmation first)
    try:
        sns.subscribe(
            TopicArn=SNS_TOPIC_ARN,
            Protocol="email",
            Endpoint=email,
            Attributes={
                "FilterPolicy": json.dumps({"studentId": [student_id]})
            }
        )
    except Exception as e:
        print(f"SNS subscribe warning: {e}")

    # Publish welcome message to topic (admin notification copy)
    welcome_message = f"""
🎓 NEW STUDENT ENROLLMENT - {datetime.utcnow().strftime('%Y-%m-%d %H:%M UTC')}
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Welcome to the program, {name}!

ENROLLMENT DETAILS
──────────────────
Student ID  : {student_id}
Name        : {name}
Email       : {email}
Course      : {course}
Phone       : {student.get('phone', 'Not provided')}
Enrolled On : {student['enrolledAt']}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
This is an automated enrollment confirmation.
Student Enrollment System
    """

    subject = f"🎓 Enrollment Confirmed: {name} - {course}"

    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Message=welcome_message,
        Subject=subject,
        MessageAttributes={
            "notificationType": {
                "DataType": "String",
                "StringValue": "enrollment"
            }
        }
    )


def check_duplicate_email(table, email: str) -> bool:
    response = table.query(
        IndexName="EmailIndex",
        KeyConditionExpression="email = :email",
        ExpressionAttributeValues={":email": email}
    )
    return response["Count"] > 0


def handler(event, context):
    headers = {
        "Content-Type": "application/json",
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "Content-Type",
        "Access-Control-Allow-Methods": "POST,OPTIONS"
    }

    # Handle preflight
    if event.get("requestContext", {}).get("http", {}).get("method") == "OPTIONS":
        return {"statusCode": 200, "headers": headers, "body": ""}

    try:
        body = json.loads(event.get("body", "{}"))
    except json.JSONDecodeError:
        return {
            "statusCode": 400,
            "headers": headers,
            "body": json.dumps({"error": "Invalid JSON in request body"})
        }

    # Required fields
    required = ["name", "email", "course"]
    for field in required:
        if not body.get(field, "").strip():
            return {
                "statusCode": 400,
                "headers": headers,
                "body": json.dumps({"error": f"Field '{field}' is required"})
            }

    name = body["name"].strip()
    email = body["email"].strip().lower()
    course = body["course"].strip()
    phone = body.get("phone", "").strip()
    address = body.get("address", "").strip()

    if not validate_email(email):
        return {
            "statusCode": 400,
            "headers": headers,
            "body": json.dumps({"error": "Invalid email address format"})
        }

    table = dynamodb.Table(TABLE_NAME)

    if check_duplicate_email(table, email):
        return {
            "statusCode": 409,
            "headers": headers,
            "body": json.dumps({"error": "A student with this email is already enrolled"})
        }

    student_id = str(uuid.uuid4())
    enrolled_at = datetime.utcnow().isoformat() + "Z"

    student = {
        "studentId": student_id,
        "name": name,
        "email": email,
        "course": course,
        "phone": phone,
        "address": address,
        "enrolledAt": enrolled_at,
        "status": "active"
    }

    table.put_item(Item=student)

    # Send SNS notification/email
    try:
        send_welcome_email(student)
    except Exception as e:
        print(f"SNS notification error (non-fatal): {e}")

    return {
        "statusCode": 201,
        "headers": headers,
        "body": json.dumps({
            "message": "Enrollment successful! A confirmation email has been sent.",
            "studentId": student_id,
            "name": name,
            "email": email,
            "course": course,
            "enrolledAt": enrolled_at
        })
    }
