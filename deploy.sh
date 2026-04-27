#!/bin/bash
# ═══════════════════════════════════════════════════════════
# Amazon Connect Cases Manager — Deploy
# S3 + CloudFront + API Gateway + Lambda
# ═══════════════════════════════════════════════════════════
set -euo pipefail

STACK_NAME="connect-cases-manager"

echo "╔══════════════════════════════════════════╗"
echo "║  Connect Cases Manager — Deploy          ║"
echo "╚══════════════════════════════════════════╝"
echo ""
read -rp "Enter your AWS Region (e.g. us-east-1): " REGION
if [[ -z "$REGION" ]]; then
  echo "Error: AWS Region is required."
  exit 1
fi

read -rp "Enter your Amazon Connect Cases Domain ID: " CASES_DOMAIN_ID
if [[ -z "$CASES_DOMAIN_ID" ]]; then
  echo "Error: Cases Domain ID is required."
  exit 1
fi

echo ""
echo "Select deployment method:"
echo "  1) CloudFormation (SAM)"
echo "  2) CDK"
echo ""
read -rp "Choice [1/2]: " CHOICE

case "$CHOICE" in
  1)
    echo ""
    echo "▸ Building and deploying via SAM to ${REGION}..."

    sam build \
      --template-file cloudformation/template.yaml \
      --build-dir .aws-sam/build

    sam deploy \
      --template-file .aws-sam/build/template.yaml \
      --stack-name "$STACK_NAME" \
      --region "$REGION" \
      --capabilities CAPABILITY_NAMED_IAM \
      --parameter-overrides \
        ProjectName="$STACK_NAME" \
        CasesDomainId="$CASES_DOMAIN_ID" \
      --no-fail-on-empty-changeset \
      --resolve-s3

    echo ""
    echo "▸ Getting outputs..."
    BUCKET=$(aws cloudformation describe-stacks \
      --stack-name "$STACK_NAME" --region "$REGION" \
      --query "Stacks[0].Outputs[?OutputKey=='BucketName'].OutputValue" --output text)

    DIST_ID=$(aws cloudformation describe-stacks \
      --stack-name "$STACK_NAME" --region "$REGION" \
      --query "Stacks[0].Outputs[?OutputKey=='DistributionId'].OutputValue" --output text)

    API_URL=$(aws cloudformation describe-stacks \
      --stack-name "$STACK_NAME" --region "$REGION" \
      --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" --output text)

    SITE_URL=$(aws cloudformation describe-stacks \
      --stack-name "$STACK_NAME" --region "$REGION" \
      --query "Stacks[0].Outputs[?OutputKey=='SiteURL'].OutputValue" --output text)

    echo "▸ Injecting API URL into index.html..."
    sed "s|{{API_GATEWAY_URL}}|${API_URL}|g" index.html > /tmp/index.html

    echo "▸ Uploading index.html..."
    aws s3 cp /tmp/index.html "s3://${BUCKET}/index.html" --content-type "text/html; charset=utf-8"
    rm -f /tmp/index.html

    echo "▸ Invalidating CloudFront cache..."
    aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" > /dev/null

    echo ""
    echo "════════════════════════════════════════"
    echo "✅ Deployed!"
    echo "   Site URL : ${SITE_URL}"
    echo "   API URL  : ${API_URL} (auto-configured)"
    echo "════════════════════════════════════════"
    ;;

  2)
    echo ""
    echo "▸ Deploying via CDK to ${REGION}..."
    cd cdk
    npm install
    npx cdk bootstrap --region "$REGION" 2>/dev/null || true
    npx cdk deploy --require-approval never --outputs-file cdk-outputs.json \
      -c casesDomainId="$CASES_DOMAIN_ID"

    echo ""
    echo "▸ Injecting API URL into index.html..."
    CDK_STACK_KEY=$(node -e "const o=require('./cdk-outputs.json'); console.log(Object.keys(o)[0])")
    API_URL=$(node -e "const o=require('./cdk-outputs.json'); console.log(o['${CDK_STACK_KEY}']['ApiUrl'])")
    BUCKET=$(node -e "const o=require('./cdk-outputs.json'); console.log(o['${CDK_STACK_KEY}']['BucketName'])")
    DIST_ID=$(node -e "const o=require('./cdk-outputs.json'); console.log(o['${CDK_STACK_KEY}']['DistributionId'])")
    SITE_URL=$(node -e "const o=require('./cdk-outputs.json'); console.log(o['${CDK_STACK_KEY}']['SiteURL'])")

    cd ..
    sed "s|{{API_GATEWAY_URL}}|${API_URL}|g" index.html > /tmp/index.html
    aws s3 cp /tmp/index.html "s3://${BUCKET}/index.html" --content-type "text/html; charset=utf-8"
    rm -f /tmp/index.html

    echo "▸ Invalidating CloudFront cache..."
    aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" > /dev/null

    echo ""
    echo "════════════════════════════════════════"
    echo "✅ CDK deploy complete!"
    echo "   Site URL : ${SITE_URL}"
    echo "   API URL  : ${API_URL} (auto-configured)"
    echo "════════════════════════════════════════"
    ;;

  *)
    echo "Invalid choice."
    exit 1
    ;;
esac
