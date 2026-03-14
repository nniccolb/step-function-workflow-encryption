import os
import hashlib
from datetime import datetime, timezone

import boto3

dynamodb = boto3.resource("dynamodb")
TABLE_NAME = os.environ["DDB_TABLE_NAME"]
table = dynamodb.Table(TABLE_NAME)


def lambda_handler(event, context):
    message = event["message"]
    user_id = event["userId"]

    sha256_hash = hashlib.sha256(message.encode("utf-8")).hexdigest()

    execution_id = event.get("executionId", context.aws_request_id)

    item = {
        "executionId": execution_id,
        "userId": user_id,
        "sha256": sha256_hash,
        "signatureValid": bool(event["signatureValid"]),
        "status": "SUCCESS",
        "createdAt": datetime.now(timezone.utc).isoformat(),
    }

    table.put_item(Item=item)

    return {
        "status": "SUCCESS",
        "storedItem": item,
    }