#!/usr/bin/env node
import * as cdk from 'aws-cdk-lib';
import { CasesManagerStack } from './cases-manager-stack';

const app = new cdk.App();

const casesDomainId = app.node.tryGetContext('casesDomainId');
if (!casesDomainId) {
  throw new Error('Missing required context: casesDomainId. Pass it via -c casesDomainId=<your-domain-id>');
}

new CasesManagerStack(app, 'ConnectCasesManagerStack', {
  description: 'Amazon Connect Cases Manager - S3, CloudFront, API Gateway, Lambda',
  casesDomainId,
  env: {
    account: process.env.CDK_DEFAULT_ACCOUNT,
    region: process.env.CDK_DEFAULT_REGION,
  },
});
