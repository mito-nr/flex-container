# Flex で外部API(POST)を監視する

テストAPI: `https://jsonplaceholder.typicode.com` の `/posts`, `/comments`, `/albums` (POST、成功時 201 を返す)

## エンドポイントの指定
環境変数 `TARGET_URLS` にカンマ区切りで指定します。Terraformでは `target_urls`(リスト)変数で渡します。
```bash
terraform apply -var 'target_urls=["https://jsonplaceholder.typicode.com/posts","https://httpbin.org/post"]' ...
```
HTTP 2xx を `success=1` とし、エンドポイントごとに `targetUrl` 付きで1イベントを送ります。変更後は `terraform apply` で反映されます(ECSはタスク定義が更新され、サービスが入れ替わります)。

| 実行基盤 | 監視方法 | ディレクトリ |
|---|---|---|
| ECS Fargate | New Relic Infrastructure エージェント + Flex が60秒ごとにPOST。イベント名 `ExternalApiPostSample` | `ecs/` |
| Lambda | EventBridge(1分)で起動し、Event APIへ送信。イベント名 `ExternalApiPostLambdaSample` | `lambda/` |

FlexはInfrastructureエージェントの機能なのでLambda上では動きません。Lambdaでは別のイベント名で同じ形式の属性を送信します。

属性: `targetUrl`, `httpStatus`, `durationMs`, `success`(2xxなら1), `runtime`(`ecs-fargate` / `lambda`)

レスポンス本文がJSONの場合は key:value に分解し、`response.<キー>` 属性として登録します(ネストは `.` 区切り、配列は添字)。
例: `{"id":101,"user":{"name":"a"},"tags":["x"]}` → `response.id`=101, `response.user.name`="a", `response.tags.0`="x"。
null は登録せず、文字列は4000文字まで、1イベントあたり最大200属性です。JSONでない本文は `responseBody`(先頭 `RESPONSE_BODY_MAX_CHARS` 文字、デフォルト2000)に入ります。

## ECS (Fargate)
```bash
cd ecs/terraform
terraform init
terraform apply -target=aws_ecr_repository.this -var newrelic_license_key=<LICENSE_KEY>

REPO=$(terraform output -raw ecr_repository_url)
cd ..
aws ecr get-login-password | docker login --username AWS --password-stdin ${REPO%%/*}
docker buildx build --platform linux/amd64 -t "${REPO}:latest" --push .

cd terraform
terraform apply -var newrelic_license_key=<LICENSE_KEY>
```
- Fargateではホストにアクセスできないため、InfrastructureエージェントはECSサイドカー(`NRIA_IS_FORWARD_ONLY`)として動作させ、そのイメージにFlex設定(`ecs/flex/post-api.yml`)とスクリプトを同梱しています。
- イメージはx86_64向けです。ARMにする場合はタスク定義の `runtime_platform` も合わせて変更してください。

## Lambda
```bash
cd lambda/terraform
terraform init
terraform apply -var newrelic_account_id=<ACCOUNT_ID> -var newrelic_license_key=<LICENSE_KEY>
# リージョンはデフォルトjp(insights-collector.jp.nr-data.net)。us / eu は -var newrelic_region=us|eu で指定
```
キーは「INGEST - LICENSE」(ライセンスキー)を使用します(`NRAK-`のUser keyは403になります)。

即時実行: `aws lambda invoke --function-name flex-post-monitor-lambda /dev/stdout`

## 監視 (NRQL)
```sql
-- 成功率
SELECT percentage(count(*), WHERE success = 1) FROM ExternalApiPostSample, ExternalApiPostLambdaSample FACET targetUrl, runtime TIMESERIES
-- レイテンシ
SELECT average(durationMs), percentile(durationMs, 95) FROM ExternalApiPostSample, ExternalApiPostLambdaSample FACET targetUrl, runtime TIMESERIES
-- アラート条件例: 失敗(success = 0)の発生
SELECT count(*) FROM ExternalApiPostSample, ExternalApiPostLambdaSample WHERE success = 0
```

## 後片付け
各 `terraform` ディレクトリで `terraform destroy`。
