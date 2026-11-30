# 外部API(POST)の監視: ECS は Flex、Lambda は Event API

外部のテストAPIにPOSTし、結果をNew Relicのカスタムイベントとして登録して監視します。

テストAPI: `https://jsonplaceholder.typicode.com` の `/posts`, `/comments`, `/albums` (POST、成功時 201 を返す)

## 構成

| | ECS (Fargate) | Lambda |
|---|---|---|
| 送信の仕組み | **Flex** (New Relic Infrastructureエージェントの機能) | **Event API** (HTTPでイベントを直接送信) |
| 実行契機 | Flexが60秒ごとにスクリプトを実行 | EventBridgeが1分ごとにLambdaを起動 |
| POST処理 | `ecs/flex/post-api.sh` (curl + jq) | `lambda/handler.py` (Python標準ライブラリ) |
| イベント名 | `ExternalApiPostSample` | `ExternalApiPostLambdaSample` |
| `runtime` 属性 | `ecs-fargate` | `lambda` |
| ディレクトリ | `ecs/` | `lambda/` |

### ECS: Flex
- Infrastructureエージェントは、Fargateではホストにアクセスできないため、ECSサイドカー(`NRIA_IS_FORWARD_ONLY`)として動かします。
- イメージは `newrelic/nri-ecs` をベースに、Flex設定(`ecs/flex/post-api.yml`)とPOSTスクリプトを追加したものです。
- Flexがスクリプトの標準出力(JSON配列)を読み取り、要素ごとに1イベントとして登録します。

### Lambda: Event API
- FlexはInfrastructureエージェントの機能なので、Lambda上では動きません。
- Lambdaは、POST結果を `https://insights-collector.<リージョン>.nr-data.net/v1/accounts/<ACCOUNT_ID>/events` に直接送信します。
- ライセンスキーはSecrets Managerに保存し、実行時に取得します。

## イベントの属性

ECSとLambdaで共通です。イベント名だけが異なります。

| 属性 | 内容 |
|---|---|
| `targetUrl` | POST先URL |
| `httpStatus` | HTTPステータス (通信失敗時は 0) |
| `durationMs` | 応答時間 (ミリ秒) |
| `success` | 2xxなら 1、それ以外は 0 |
| `runtime` | `ecs-fargate` / `lambda` |
| `response.<キー>` | レスポンス本文(JSON)を分解した値 |
| `responseBody` | レスポンス本文がJSONでない場合のみ。先頭 `RESPONSE_BODY_MAX_CHARS` 文字 (デフォルト2000) |

### レスポンス本文の分解
レスポンス本文がJSONの場合は key:value に分解し、`response.<キー>` 属性として登録します。ネストは `.` 区切り、配列は添字です。

```
{"id":101,"user":{"name":"a"},"tags":["x"]}
→ response.id=101, response.user.name="a", response.tags.0="x"
```
- nullは登録しません。
- 文字列は4000文字までです。
- 1イベントあたり最大200属性です。

## エンドポイントの指定
環境変数 `TARGET_URLS` にカンマ区切りで指定します。Terraformでは `target_urls`(リスト)変数で渡します。
```bash
terraform apply -var 'target_urls=["https://jsonplaceholder.typicode.com/posts","https://httpbin.org/post"]' ...
```
エンドポイントごとに1イベントを登録します。変更は `terraform apply` で反映されます。ECSはタスク定義が更新され、サービスが入れ替わります。

## デプロイ

### ECS (Fargate)
```bash
cd ecs/terraform
terraform init
terraform apply -target=aws_ecr_repository.this -var newrelic_license_key=<LICENSE_KEY>

REPO=$(terraform output -raw ecr_repository_url)
cd ..
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPO%%/*}"
docker buildx build --platform linux/amd64 -t "${REPO}:latest" --push .

cd terraform
terraform apply -var newrelic_license_key=<LICENSE_KEY>
```
- zshでは `$REPO:latest` の `:l` が小文字化の修飾子と解釈されるため、`"${REPO}:latest"` と書きます。
- イメージはx86_64向けです。ARMにする場合は、タスク定義の `runtime_platform` も合わせて変更してください。

イメージだけを更新する場合は、再ビルドと再プッシュの後にサービスを強制再デプロイします。タグが `latest` のままだと、`terraform apply` では変更を検知しません。
```bash
aws ecs update-service --cluster flex-post-monitor --service flex-post-monitor --force-new-deployment
```

### Lambda
```bash
cd lambda/terraform
terraform init
terraform apply -var newrelic_account_id=<ACCOUNT_ID> -var newrelic_license_key=<LICENSE_KEY>
```
- Event APIのリージョンは `newrelic_region` 変数で指定します (`us` / `eu` / `jp`、デフォルト `jp`)。
- キーは「INGEST - LICENSE」(ライセンスキー)を使用します。`NRAK-` で始まるUser keyは403になります。
- 即時実行: `aws lambda invoke --function-name flex-post-monitor-lambda /dev/stdout`

## 監視 (NRQL)
```sql
-- 成功率
SELECT percentage(count(*), WHERE success = 1) FROM ExternalApiPostSample, ExternalApiPostLambdaSample FACET targetUrl, runtime TIMESERIES
-- レイテンシ
SELECT average(durationMs), percentile(durationMs, 95) FROM ExternalApiPostSample, ExternalApiPostLambdaSample FACET targetUrl, runtime TIMESERIES
-- アラート条件例: 失敗(success = 0)の発生
SELECT count(*) FROM ExternalApiPostSample, ExternalApiPostLambdaSample WHERE success = 0
-- レスポンス本文の値で絞り込み
SELECT * FROM ExternalApiPostSample WHERE `response.id` = 101
```

## 後片付け
各 `terraform` ディレクトリで `terraform destroy`。
