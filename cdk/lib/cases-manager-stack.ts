import * as cdk from 'aws-cdk-lib';
import * as s3 from 'aws-cdk-lib/aws-s3';
import * as s3deploy from 'aws-cdk-lib/aws-s3-deployment';
import * as cloudfront from 'aws-cdk-lib/aws-cloudfront';
import * as origins from 'aws-cdk-lib/aws-cloudfront-origins';
import * as lambda from 'aws-cdk-lib/aws-lambda';
import * as iam from 'aws-cdk-lib/aws-iam';
import * as apigwv2 from 'aws-cdk-lib/aws-apigatewayv2';
import * as integrations from 'aws-cdk-lib/aws-apigatewayv2-integrations';
import { Construct } from 'constructs';
import * as path from 'path';

export interface CasesManagerStackProps extends cdk.StackProps {
  casesDomainId?: string;
}

export class CasesManagerStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props?: CasesManagerStackProps) {
    super(scope, id, props);

    const domainId = props?.casesDomainId;
    if (!domainId) {
      throw new Error('casesDomainId is required');
    }

    // ═══ S3 BUCKET ═══
    const siteBucket = new s3.Bucket(this, 'SiteBucket', {
      bucketName: `connect-cases-manager-${this.account}`,
      blockPublicAccess: s3.BlockPublicAccess.BLOCK_ALL,
      encryption: s3.BucketEncryption.S3_MANAGED,
      removalPolicy: cdk.RemovalPolicy.DESTROY,
      autoDeleteObjects: true,
    });

    // ═══ LAMBDA ═══
    const casesLambda = new lambda.Function(this, 'CasesApiHandler', {
      functionName: 'connect-cases-manager-api',
      runtime: lambda.Runtime.PYTHON_3_12,
      handler: 'index.handler',
      code: lambda.Code.fromAsset(path.join(__dirname, '..', '..', 'lambda')),
      timeout: cdk.Duration.seconds(30),
      memorySize: 256,
      environment: {
        CASES_DOMAIN_ID: domainId,
        ALLOWED_ORIGIN: '*',
      },
    });

    // Grant Lambda permission to call Connect Cases APIs
    casesLambda.addToRolePolicy(new iam.PolicyStatement({
      actions: ['cases:SearchCases', 'cases:DeleteCase', 'cases:GetCase'],
      resources: [
        `arn:aws:cases:${this.region}:${this.account}:domain/${domainId}`,
        `arn:aws:cases:${this.region}:${this.account}:domain/${domainId}/*`,
      ],
    }));

    // ═══ API GATEWAY (HTTP API) ═══
    const httpApi = new apigwv2.HttpApi(this, 'CasesHttpApi', {
      apiName: 'connect-cases-manager-api',
      description: 'API proxy for Amazon Connect Cases Manager - routes requests to Lambda for SearchCases and DeleteCase operations',
      corsPreflight: {
        allowOrigins: ['*'],
        allowMethods: [
          apigwv2.CorsHttpMethod.GET,
          apigwv2.CorsHttpMethod.POST,
          apigwv2.CorsHttpMethod.DELETE,
          apigwv2.CorsHttpMethod.OPTIONS,
        ],
        allowHeaders: ['Content-Type'],
        maxAge: cdk.Duration.hours(24),
      },
    });

    const lambdaIntegration = new integrations.HttpLambdaIntegration(
      'LambdaIntegration', casesLambda
    );

    httpApi.addRoutes({
      path: '/cases/search',
      methods: [apigwv2.HttpMethod.POST],
      integration: lambdaIntegration,
    });

    httpApi.addRoutes({
      path: '/cases/{caseId}',
      methods: [apigwv2.HttpMethod.DELETE],
      integration: lambdaIntegration,
    });

    // Create a prod stage
    const prodStage = new apigwv2.HttpStage(this, 'ProdStage', {
      httpApi,
      stageName: 'prod',
      autoDeploy: true,
    });

    // ═══ SECURITY HEADERS ═══
    const responseHeadersPolicy = new cloudfront.ResponseHeadersPolicy(this, 'SecurityHeaders', {
      responseHeadersPolicyName: 'CasesManagerSecurityHeaders',
      securityHeadersBehavior: {
        strictTransportSecurity: {
          accessControlMaxAge: cdk.Duration.seconds(31536000),
          includeSubdomains: true,
          preload: true,
          override: true,
        },
        contentTypeOptions: { override: true },
        referrerPolicy: {
          referrerPolicy: cloudfront.HeadersReferrerPolicy.STRICT_ORIGIN_WHEN_CROSS_ORIGIN,
          override: true,
        },
      },
    });

    // ═══ CLOUDFRONT ═══
    const distribution = new cloudfront.Distribution(this, 'Distribution', {
      comment: 'Amazon Connect Cases Manager',
      defaultRootObject: 'index.html',
      httpVersion: cloudfront.HttpVersion.HTTP2_AND_3,
      priceClass: cloudfront.PriceClass.PRICE_CLASS_100,
      defaultBehavior: {
        origin: origins.S3BucketOrigin.withOriginAccessControl(siteBucket),
        viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.REDIRECT_TO_HTTPS,
        allowedMethods: cloudfront.AllowedMethods.ALLOW_GET_HEAD_OPTIONS,
        cachedMethods: cloudfront.CachedMethods.CACHE_GET_HEAD,
        compress: true,
        cachePolicy: cloudfront.CachePolicy.CACHING_OPTIMIZED,
        responseHeadersPolicy,
      },
      errorResponses: [
        { httpStatus: 403, responseHttpStatus: 200, responsePagePath: '/index.html' },
        { httpStatus: 404, responseHttpStatus: 200, responsePagePath: '/index.html' },
      ],
    });

    // ═══ DEPLOY SITE ═══
    new s3deploy.BucketDeployment(this, 'DeploySite', {
      sources: [s3deploy.Source.asset(path.join(__dirname, '..', '..'), {
        exclude: ['cdk/**', 'cloudformation/**', 'lambda/**', 'node_modules/**', '.git/**'],
      })],
      destinationBucket: siteBucket,
      distribution,
      distributionPaths: ['/*'],
    });

    // ═══ OUTPUTS ═══
    new cdk.CfnOutput(this, 'SiteURL', {
      value: `https://${distribution.distributionDomainName}`,
      description: 'CloudFront URL for the Cases Manager app',
    });

    new cdk.CfnOutput(this, 'ApiUrl', {
      value: prodStage.url,
      description: 'API Gateway URL — paste this into the app',
    });

    new cdk.CfnOutput(this, 'BucketName', {
      value: siteBucket.bucketName,
    });

    new cdk.CfnOutput(this, 'DistributionId', {
      value: distribution.distributionId,
    });
  }
}
