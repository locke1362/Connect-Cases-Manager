# Amazon Connect Cases Manager

Single-page app for searching and bulk-deleting Amazon Connect Cases.
Deployed as S3 + CloudFront (frontend) with API Gateway + Lambda (backend proxy).

## Architecture

```
Browser  ->  CloudFront  ->  S3 (index.html)
   |
API Gateway (HTTP API)  ->  Lambda  ->  Connect Cases API
   /cases/search              (uses IAM execution role)
   /cases/{caseId}
```

No AWS credentials in the browser. Lambda uses its execution role to call the Cases API.

## Project Structure

```
.
├── index.html                      # Frontend (single file)
├── lambda/
│   └── index.py                    # Lambda handler (Cases API proxy)
├── deploy.sh                       # Deploy script (bash/Linux/Mac/WSL)
├── deploy.ps1                      # Deploy script (PowerShell/Windows)
├── cloudformation/
│   └── template.yaml               # SAM/CloudFormation template
└── cdk/
    ├── cdk.json
    ├── package.json
    ├── tsconfig.json
    └── lib/
        ├── app.ts
        └── cases-manager-stack.ts
```

## What Gets Deployed

| Resource | Purpose |
|----------|---------|
| S3 Bucket | Hosts `index.html` (private, OAC only) |
| CloudFront | HTTPS CDN with security headers |
| Lambda | Proxies SearchCases / DeleteCase via IAM role |
| API Gateway (HTTP API) | `/cases/search` and `/cases/{caseId}` with CORS |
| IAM Role | Grants Lambda `cases:SearchCases`, `cases:DeleteCase`, `cases:GetCase` |

## Prerequisites

- AWS CLI configured with appropriate credentials
- SAM CLI (if deploying via CloudFormation) or Node.js (if deploying via CDK)
- Your Amazon Connect Cases Domain ID

## Deploy

Both deploy scripts will prompt you for:
1. AWS Region
2. Amazon Connect Cases Domain ID
3. Deployment method (SAM or CDK)

The API Gateway URL is automatically injected into the frontend during deployment.

### Windows (PowerShell)

```powershell
.\deploy.ps1
```

### Linux / Mac / WSL

```bash
chmod +x deploy.sh
./deploy.sh
```

### Manual - SAM CLI (Linux/Mac)

```bash
sam build --template-file cloudformation/template.yaml --build-dir .aws-sam/build

sam deploy \
  --template-file .aws-sam/build/template.yaml \
  --stack-name connect-cases-manager \
  --region <your-region> \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides CasesDomainId=<your-domain-id> \
  --resolve-s3
```

### Manual - SAM CLI (Windows PowerShell)

```powershell
sam build --template-file cloudformation/template.yaml --build-dir .aws-sam/build

sam deploy `
  --template-file .aws-sam/build/template.yaml `
  --stack-name connect-cases-manager `
  --region <your-region> `
  --capabilities CAPABILITY_NAMED_IAM `
  --parameter-overrides "CasesDomainId=<your-domain-id>" `
  --resolve-s3
```

### Manual - CDK (Linux/Mac)

```bash
cd cdk
npm install
npx cdk bootstrap   # first time only
npx cdk deploy -c casesDomainId=<your-domain-id>
```

### Manual - CDK (Windows PowerShell)

```powershell
Push-Location cdk
npm install
npx cdk bootstrap   # first time only
npx cdk deploy -c "casesDomainId=<your-domain-id>"
Pop-Location
```

## After Deployment

Open the `SiteURL` from the stack outputs. Cases load automatically.
Select cases with the checkboxes and click **Delete Selected** to remove them.

## Embedding in Connect Agent Workspace

Use the CloudFront `SiteURL` as the third-party app source in your Connect agent workspace config.

## Teardown

**SAM / CloudFormation (Linux/Mac):**
```bash
aws s3 rm s3://<bucket-name> --recursive
aws cloudformation delete-stack --stack-name connect-cases-manager --region <your-region>
```

**SAM / CloudFormation (Windows PowerShell):**
```powershell
aws s3 rm s3://<bucket-name> --recursive
aws cloudformation delete-stack --stack-name connect-cases-manager --region <your-region>
```

**CDK (Linux/Mac):**
```bash
cd cdk && npx cdk destroy
```

**CDK (Windows PowerShell):**
```powershell
Push-Location cdk; npx cdk destroy; Pop-Location
```
