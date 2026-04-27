# ═══════════════════════════════════════════════════════════
# Amazon Connect Cases Manager — Deploy (PowerShell)
# S3 + CloudFront + API Gateway + Lambda
# ═══════════════════════════════════════════════════════════
$ErrorActionPreference = "Stop"

$STACK_NAME = "connect-cases-manager"

Write-Host ""
Write-Host "+===========================================+" -ForegroundColor Cyan
Write-Host "|  Connect Cases Manager - Deploy           |" -ForegroundColor Cyan
Write-Host "+===========================================+" -ForegroundColor Cyan
Write-Host ""

$REGION = Read-Host "Enter your AWS Region (e.g. us-west-2)"
if ([string]::IsNullOrWhiteSpace($REGION)) {
    Write-Host "Error: AWS Region is required." -ForegroundColor Red
    exit 1
}

$CASES_DOMAIN_ID = Read-Host "Enter your Amazon Connect Cases Domain ID"
if ([string]::IsNullOrWhiteSpace($CASES_DOMAIN_ID)) {
    Write-Host "Error: Cases Domain ID is required." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Select deployment method:"
Write-Host "  1) CloudFormation (SAM)"
Write-Host "  2) CDK"
Write-Host ""
$CHOICE = Read-Host "Choice [1/2]"

function Invoke-InjectAndUpload {
    param($ApiUrl, $Bucket, $DistId, $SiteUrl)

    Write-Host ">> Injecting API URL into index.html..."
    $tempFile = Join-Path $env:TEMP "index.html"
    $content = [System.IO.File]::ReadAllText("index.html", [System.Text.Encoding]::UTF8)
    $content = $content.Replace("{{API_GATEWAY_URL}}", $ApiUrl)
    [System.IO.File]::WriteAllText($tempFile, $content, (New-Object System.Text.UTF8Encoding $false))

    Write-Host ">> Uploading index.html..."
    aws s3 cp $tempFile "s3://$Bucket/index.html" --content-type "text/html; charset=utf-8" --region $REGION

    Remove-Item $tempFile -Force -ErrorAction SilentlyContinue

    Write-Host ">> Invalidating CloudFront cache..."
    aws cloudfront create-invalidation --distribution-id $DistId --paths "/*" --region $REGION | Out-Null

    Write-Host ""
    Write-Host "========================================" -ForegroundColor Green
    Write-Host "  Deployed!" -ForegroundColor Green
    Write-Host "  Site URL : $SiteUrl" -ForegroundColor Green
    Write-Host "  API URL  : $ApiUrl (auto-configured)" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Green
}

function Get-StackOutput {
    param($OutputKey)
    $result = aws cloudformation describe-stacks `
        --stack-name $STACK_NAME --region $REGION `
        --query "Stacks[0].Outputs[?OutputKey=='$OutputKey'].OutputValue" --output text
    return $result
}

switch ($CHOICE) {
    "1" {
        Write-Host ""
        Write-Host ">> Building and deploying via SAM to $REGION..."

        sam build `
            --template-file cloudformation/template.yaml `
            --build-dir .aws-sam/build

        sam deploy `
            --template-file .aws-sam/build/template.yaml `
            --stack-name $STACK_NAME `
            --region $REGION `
            --capabilities CAPABILITY_NAMED_IAM `
            --parameter-overrides "ProjectName=$STACK_NAME" "CasesDomainId=$CASES_DOMAIN_ID" `
            --no-fail-on-empty-changeset `
            --resolve-s3

        Write-Host ""
        Write-Host ">> Getting outputs..."
        $BUCKET   = Get-StackOutput "BucketName"
        $DIST_ID  = Get-StackOutput "DistributionId"
        $API_URL  = Get-StackOutput "ApiUrl"
        $SITE_URL = Get-StackOutput "SiteURL"

        Invoke-InjectAndUpload -ApiUrl $API_URL -Bucket $BUCKET -DistId $DIST_ID -SiteUrl $SITE_URL
    }
    "2" {
        Write-Host ""
        Write-Host ">> Deploying via CDK to $REGION..."

        Push-Location cdk
        npm install
        npx cdk bootstrap --region $REGION 2>$null
        npx cdk deploy --require-approval never --outputs-file cdk-outputs.json `
            -c "casesDomainId=$CASES_DOMAIN_ID"

        Write-Host ""
        Write-Host ">> Injecting API URL into index.html..."
        $outputs = Get-Content "cdk-outputs.json" -Raw | ConvertFrom-Json
        $stackKey = ($outputs.PSObject.Properties | Select-Object -First 1).Name
        $API_URL  = $outputs.$stackKey.ApiUrl
        $BUCKET   = $outputs.$stackKey.BucketName
        $DIST_ID  = $outputs.$stackKey.DistributionId
        $SITE_URL = $outputs.$stackKey.SiteURL

        Pop-Location

        Invoke-InjectAndUpload -ApiUrl $API_URL -Bucket $BUCKET -DistId $DIST_ID -SiteUrl $SITE_URL
    }
    default {
        Write-Host "Invalid choice." -ForegroundColor Red
        exit 1
    }
}
