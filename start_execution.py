import os
import json
import uuid
import hmac
import time
import base64
import boto3
import hashlib
from dotenv import load_dotenv

load_dotenv()

AWS_REGION = os.environ["AWS_REGION"]
ACCOUNT_ID = os.environ["ACCOUNT_ID"]
STATE_MACHINE_NAME = "SignedWorkflowDemo"
STATE_MACHINE_ARN = f"arn:aws:states:{AWS_REGION}:{ACCOUNT_ID}:stateMachine:{STATE_MACHINE_NAME}"
SHARED_SECRET = os.environ["SHARED_SECRET"]


def make_signature(user_id: str, message: str, secret: str) -> str:
    payload = f"{user_id}:{message}".encode("utf-8")
    digest = hmac.new(secret.encode("utf-8"), payload, hashlib.sha256).digest()
    return base64.b64encode(digest).decode("utf-8")


def main():
    client = boto3.client("stepfunctions", region_name=AWS_REGION)

    user_id = "nick123"
    message = "release funds"

    signature = make_signature(user_id, message, SHARED_SECRET)

    execution_id = f"demo-{int(time.time())}-{uuid.uuid4().hex[:8]}"

    payload = {
        "executionId": execution_id,
        "userId": user_id,
        "message": message,
        "signature": signature,
    }

    start_resp = client.start_execution(
        stateMachineArn=STATE_MACHINE_ARN,
        name=execution_id,
        input=json.dumps(payload),
    )

    execution_arn = start_resp["executionArn"]
    print("Started execution:", execution_arn)

    while True:
        desc = client.describe_execution(executionArn=execution_arn)
        status = desc["status"]

        if status == "RUNNING":
            time.sleep(1)
            continue

        if status == "SUCCEEDED":
            output = json.loads(desc["output"])
            print("\nStep Function output:")
            print(json.dumps(output, indent=2))
            return

        print("\nExecution failed:")
        print(json.dumps(desc, indent=2, default=str))
        return


if __name__ == "__main__":
    main()