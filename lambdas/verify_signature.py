import os
import json
import hmac
import hashlib
import base64



def make_signature(user_id: str, message: str, secret: str) -> str:
    payload = f"{user_id}:{message}".encode("utf-8")
    digest = hmac.new(secret.encode("utf-8"), payload, hashlib.sha256).digest()
    return base64.b64encode(digest).decode("utf-8")


def lambda_handler(event, context):
    secret = os.environ["SHARED_SECRET"]

    user_id = event["userId"]
    message = event["message"]
    provided_signature = event["signature"]

    expected_signature = make_signature(user_id, message, secret)



    if not hmac.compare_digest(provided_signature, expected_signature):
       raise Exception("Invalid signature provided")   

    return {
        "userId": user_id,
        "message": message,
        "signatureValid": True,
        "signature": provided_signature
    }