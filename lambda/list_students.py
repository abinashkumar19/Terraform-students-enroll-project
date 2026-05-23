import json
import boto3
import os

dynamodb = boto3.resource("dynamodb")
TABLE_NAME = os.environ["DYNAMODB_TABLE"]


def handler(event, context):
    headers = {
        "Content-Type": "application/json",
        "Access-Control-Allow-Origin": "*",
    }

    try:
        table = dynamodb.Table(TABLE_NAME)
        response = table.scan()
        students = response.get("Items", [])

        # Handle pagination
        while "LastEvaluatedKey" in response:
            response = table.scan(ExclusiveStartKey=response["LastEvaluatedKey"])
            students.extend(response.get("Items", []))

        # Sort by enrollment date descending
        students.sort(key=lambda x: x.get("enrolledAt", ""), reverse=True)

        return {
            "statusCode": 200,
            "headers": headers,
            "body": json.dumps({
                "students": students,
                "count": len(students)
            })
        }

    except Exception as e:
        print(f"Error: {e}")
        return {
            "statusCode": 500,
            "headers": headers,
            "body": json.dumps({"error": "Internal server error"})
        }
