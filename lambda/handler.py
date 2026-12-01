"""外部APIへPOSTし、結果をNew Relicのカスタムイベント(ExternalApiPostLambdaSample)として送る。
ECS側のFlexと同じイベント名・属性を使うので、同じNRQLで両方を監視できる。"""
import http
import json
import os
import time
import urllib.request
import urllib.error

import boto3

MAX_ATTRS = 200
MAX_BODY = int(os.environ.get("RESPONSE_BODY_MAX_CHARS", "2000"))
URLS = [u.strip() for u in os.environ.get("TARGET_URLS", "https://jsonplaceholder.typicode.com/posts").split(",") if u.strip()]
EVENT_API_HOSTS = {
    "us": "https://insights-collector.newrelic.com",
    "eu": "https://insights-collector.eu01.nr-data.net",
    "jp": "https://insights-collector.jp.nr-data.net",
}
EVENT_API_HOST = EVENT_API_HOSTS[os.environ.get("NR_REGION", "jp").lower()]
_license_key = None


def _get_license_key():
    global _license_key
    if _license_key is None:
        sm = boto3.client("secretsmanager")
        _license_key = sm.get_secret_value(SecretId=os.environ["NR_SECRET_ARN"])["SecretString"].strip()
    return _license_key


def _flatten(value, prefix="response"):
    """JSONを {"response.a.b": 値} に分解する(配列は添字、nullは除外)。"""
    out = {}
    if isinstance(value, dict):
        for k, v in value.items():
            out.update(_flatten(v, f"{prefix}.{k}"))
    elif isinstance(value, list):
        for i, v in enumerate(value):
            out.update(_flatten(v, f"{prefix}.{i}"))
    elif value is not None and prefix != "response":
        out[prefix] = value[:4000] if isinstance(value, str) else value
    return out


def _post_api(url):
    payload = json.dumps({"title": "lambda-customevent-monitor", "body": "health check from Lambda", "userId": 1}).encode()
    req = urllib.request.Request(
        url, data=payload, method="POST",
        headers={"Content-Type": "application/json; charset=UTF-8"},
    )
    start = time.time()
    code, body, msg = 0, "", ""
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            code = r.status
            msg = r.reason or ""
            body = r.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        code = e.code
        msg = e.reason or ""
        body = e.read().decode("utf-8", errors="replace")
    except Exception as e:  # timeout, DNS, etc.
        print(f"request failed: {e}")
        msg = str(e)[:300]
    if code and not msg:
        try:
            msg = http.HTTPStatus(code).phrase
        except ValueError:
            pass
    attrs = {}
    try:
        attrs = dict(list(_flatten(json.loads(body)).items())[:MAX_ATTRS])
    except ValueError:
        pass
    if not attrs and body:
        # JSONでない本文は文字列のまま残す
        attrs = {"responseBody": " ".join(body.split())[:MAX_BODY]}
    return {
        "eventType": "ExternalApiPostLambdaSample",
        "targetUrl": url,
        "httpStatus": code,
        "durationMs": int((time.time() - start) * 1000),
        "success": 1 if 200 <= code < 300 else 0,
        "httpMessage": msg,
        "sourceHost": os.environ.get("AWS_LAMBDA_FUNCTION_NAME", "lambda"),
        "runtime": "lambda",
        **attrs,
    }


def _send_events(events):
    url = f"{EVENT_API_HOST}/v1/accounts/{os.environ['NR_ACCOUNT_ID'].strip()}/events"
    req = urllib.request.Request(
        url, data=json.dumps(events).encode(), method="POST",
        headers={"Content-Type": "application/json", "Api-Key": _get_license_key(), "User-Agent": "flex-post-monitor-lambda/1.0"},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            print(f"newrelic event api: {r.status} {r.read().decode()}")
    except urllib.error.HTTPError as e:
        print(f"newrelic event api error: {e.code} url={url} body={e.read().decode()}")
        raise


def handler(event, context):
    results = [_post_api(u) for u in URLS]
    for r in results:
        print(json.dumps(r))
    _send_events(results)
    return results
