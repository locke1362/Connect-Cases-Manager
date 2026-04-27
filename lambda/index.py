"""
Amazon Connect Cases Manager — Lambda proxy handler.
Sits behind API Gateway. Uses the Lambda execution role to call
the Connect Cases API (no credentials in the browser).

Routes:
  POST /cases/search          → SearchCases (paginated)
  DELETE /cases/{caseId}      → DeleteCase
"""

import json
import os
from datetime import datetime
from decimal import Decimal
import boto3
from botocore.exceptions import ClientError

DOMAIN_ID = os.environ.get('CASES_DOMAIN_ID', '')
ALLOWED_ORIGIN = os.environ.get('ALLOWED_ORIGIN', '*')

client = boto3.client('connectcases')


def json_serial(obj):
    """JSON serializer for objects not serializable by default."""
    if isinstance(obj, datetime):
        return obj.isoformat()
    if isinstance(obj, Decimal):
        return float(obj)
    raise TypeError(f'Type {type(obj)} not serializable')


def cors_headers():
    return {
        'Access-Control-Allow-Origin': ALLOWED_ORIGIN,
        'Access-Control-Allow-Methods': 'GET,POST,DELETE,OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
    }


def respond(status_code, body):
    return {
        'statusCode': status_code,
        'headers': {**cors_headers(), 'Content-Type': 'application/json'},
        'body': json.dumps(body, default=json_serial),
    }


def handle_search(event):
    """Search all cases, supports pagination via nextToken in request body."""
    body = json.loads(event.get('body') or '{}')
    params = {
        'domainId': DOMAIN_ID,
        'maxResults': min(body.get('maxResults', 100), 100),
        'fields': [
            {'id': 'reference_number'},
            {'id': 'title'},
            {'id': 'status'},
            {'id': 'created_datetime'},
            {'id': 'last_updated_datetime'},
        ],
    }
    if body.get('nextToken'):
        params['nextToken'] = body['nextToken']

    try:
        result = client.search_cases(**params)
        return respond(200, {
            'cases': result.get('cases', []),
            'nextToken': result.get('nextToken'),
        })
    except ClientError as e:
        code = e.response['Error']['Code']
        msg = e.response['Error']['Message']
        return respond(400, {'error': code, 'message': msg})


def handle_delete(case_id):
    """Delete a single case by ID."""
    if not case_id:
        return respond(400, {'error': 'Missing caseId'})

    try:
        client.delete_case(domainId=DOMAIN_ID, caseId=case_id)
        return respond(200, {'deleted': case_id})
    except ClientError as e:
        code = e.response['Error']['Code']
        msg = e.response['Error']['Message']
        status = 404 if code == 'ResourceNotFoundException' else 400
        return respond(status, {'error': code, 'message': msg})


def handler(event, context):
    method = event.get('httpMethod') or event.get('requestContext', {}).get('http', {}).get('method', '')
    path = event.get('path') or event.get('rawPath', '')

    # CORS preflight
    if method == 'OPTIONS':
        return respond(200, {})

    # POST /cases/search
    if method == 'POST' and path.rstrip('/').endswith('/cases/search'):
        return handle_search(event)

    # DELETE /cases/{caseId}
    if method == 'DELETE' and '/cases/' in path:
        case_id = path.rstrip('/').split('/cases/')[-1]
        return handle_delete(case_id)

    return respond(404, {'error': 'Not found', 'path': path, 'method': method})
