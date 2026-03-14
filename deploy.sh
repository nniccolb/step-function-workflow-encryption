#!/usr/bin/env bash
set -euo pipefail

# -----------------------------
# CONFIG
# -----------------------------

if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
fi

VERIFY_LAMBDA_NAME="verify_signature"
HASH_LAMBDA_NAME="hash_message"
STATE_MACHINE_NAME="SignedWorkflowDemo"

# -----------------------------
# HELPERS
# -----------------------------
lambda_exists() {
  aws lambda get-function \
    --function-name "$1" \
    --region "$AWS_REGION" \
    >/dev/null 2>&1
}

state_machine_arn() {
  aws stepfunctions list-state-machines \
    --region "$AWS_REGION" \
    --query "stateMachines[?name=='${STATE_MACHINE_NAME}'].stateMachineArn | [0]" \
    --output text
}

zip_lambda() {
  local source_file="lambdas/$1"
  local zip_file="$2"
  rm -f "$zip_file"
  zip -j "$zip_file" "$source_file" >/dev/null
}

# -----------------------------
# ZIP LAMBDAS
# -----------------------------
echo "Packaging Lambdas..."
zip_lambda "verify_signature.py" "verify_signature.zip"
zip_lambda "hash_message.py" "hash_message.zip"

# -----------------------------
# DEPLOY verify_signature
# -----------------------------
if lambda_exists "$VERIFY_LAMBDA_NAME"; then
  echo "Updating Lambda: $VERIFY_LAMBDA_NAME"
  aws lambda update-function-code \
    --function-name "$VERIFY_LAMBDA_NAME" \
    --zip-file "fileb://verify_signature.zip" \
    --region "$AWS_REGION" \
    >/dev/null
  sleep 3
  aws lambda update-function-configuration \
    --function-name "$VERIFY_LAMBDA_NAME" \
    --environment "Variables={SHARED_SECRET=${SHARED_SECRET}}" \
    --region "$AWS_REGION" \
    >/dev/null
else
  echo "Creating Lambda: $VERIFY_LAMBDA_NAME"
  aws lambda create-function \
    --function-name "$VERIFY_LAMBDA_NAME" \
    --runtime python3.11 \
    --role "$LAMBDA_ROLE_ARN" \
    --handler verify_signature.lambda_handler \
    --zip-file "fileb://verify_signature.zip" \
    --environment "Variables={SHARED_SECRET=${SHARED_SECRET}}" \
    --region "$AWS_REGION" \
    >/dev/null
fi

# -----------------------------
# DEPLOY hash_message
# -----------------------------
if lambda_exists "$HASH_LAMBDA_NAME"; then
  echo "Updating Lambda: $HASH_LAMBDA_NAME"
  aws lambda update-function-code \
    --function-name "$HASH_LAMBDA_NAME" \
    --zip-file "fileb://hash_message.zip" \
    --region "$AWS_REGION" \
    >/dev/null

    sleep 3
    aws lambda update-function-configuration \
        --function-name "$HASH_LAMBDA_NAME" \
        --environment "Variables={DDB_TABLE_NAME=${DDB_TABLE_NAME}}" \
        --region "$AWS_REGION" \
        >/dev/null
else
  echo "Creating Lambda: $HASH_LAMBDA_NAME"
  aws lambda create-function \
    --function-name "$HASH_LAMBDA_NAME" \
    --runtime python3.11 \
    --role "$LAMBDA_ROLE_ARN" \
    --handler hash_message.lambda_handler \
    --zip-file "fileb://hash_message.zip" \
    --environment "Variables={DDB_TABLE_NAME=${DDB_TABLE_NAME}}" \
    --region "$AWS_REGION" \
    >/dev/null
fi

# -----------------------------
# BUILD STEP FUNCTION JSON
# -----------------------------
VERIFY_LAMBDA_ARN="arn:aws:lambda:${AWS_REGION}:${ACCOUNT_ID}:function:${VERIFY_LAMBDA_NAME}"
HASH_LAMBDA_ARN="arn:aws:lambda:${AWS_REGION}:${ACCOUNT_ID}:function:${HASH_LAMBDA_NAME}"

cat > state_machine_rendered.json <<EOF
{
  "Comment": "Signed workflow demo",
  "StartAt": "VerifySignature",
  "States": {
    "VerifySignature": {
      "Type": "Task",
      "Resource": "${VERIFY_LAMBDA_ARN}",
      "Next": "HashMessage"
    },
    "HashMessage": {
      "Type": "Task",
      "Resource": "${HASH_LAMBDA_ARN}",
      "End": true
    }
  }
}
EOF

# -----------------------------
# DEPLOY STEP FUNCTION
# -----------------------------
STATE_MACHINE_ARN="$(state_machine_arn)"

if [[ "$STATE_MACHINE_ARN" == "None" || -z "$STATE_MACHINE_ARN" ]]; then
  echo "Creating Step Function: $STATE_MACHINE_NAME"
  aws stepfunctions create-state-machine \
    --name "$STATE_MACHINE_NAME" \
    --definition file://state_machine_rendered.json \
    --role-arn "$STEP_FUNCTION_ROLE_ARN" \
    --type STANDARD \
    --region "$AWS_REGION" \
    >/dev/null
else
  echo "Updating Step Function: $STATE_MACHINE_NAME"
  aws stepfunctions update-state-machine \
    --state-machine-arn "$STATE_MACHINE_ARN" \
    --definition file://state_machine_rendered.json \
    --role-arn "$STEP_FUNCTION_ROLE_ARN" \
    --region "$AWS_REGION" \
    >/dev/null
fi

echo "Done."
echo "Lambdas and Step Function deployed."