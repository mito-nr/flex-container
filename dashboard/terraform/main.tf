terraform {
  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.0"
    }
  }
}

provider "newrelic" {
  account_id = var.newrelic_account_id
  api_key    = var.newrelic_user_api_key
  region     = var.newrelic_region
}

locals {
  ecs    = "ExternalApiPostSample"
  lambda = "ExternalApiPostLambdaSample"
  both   = "${local.ecs}, ${local.lambda}"
}

resource "newrelic_one_dashboard" "this" {
  name        = "${var.name}: 外部API POST監視"
  permissions = "public_read_write"

  # ---------------------------------------------------------------- 概要 (ECS + Lambda)
  page {
    name = "概要"

    widget_billboard {
      title  = "実行回数"
      row    = 1
      column = 1
      width  = 3
      height = 2
      nrql_query {
        query = "SELECT count(*) AS '実行回数' FROM ${local.both} COMPARE WITH 1 day ago"
      }
    }

    widget_billboard {
      title  = "成功率"
      row    = 1
      column = 4
      width  = 3
      height = 2
      nrql_query {
        query = "SELECT percentage(count(*), WHERE success = 1) AS '成功率' FROM ${local.both}"
      }
      critical = 95
      warning  = 99
    }

    widget_billboard {
      title  = "失敗回数"
      row    = 1
      column = 7
      width  = 3
      height = 2
      nrql_query {
        query = "SELECT filter(count(*), WHERE success = 0) AS '失敗回数' FROM ${local.both}"
      }
    }

    widget_billboard {
      title  = "P95応答時間 (ms)"
      row    = 1
      column = 10
      width  = 3
      height = 2
      nrql_query {
        query = "SELECT percentile(durationMs, 95) AS 'P95 (ms)' FROM ${local.both}"
      }
    }

    widget_line {
      title  = "成功率の推移 (ECS / Lambda)"
      row    = 3
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentage(count(*), WHERE success = 1) FROM ${local.both} FACET runtime TIMESERIES AUTO"
      }
    }

    widget_line {
      title  = "平均応答時間の推移 (ms)"
      row    = 3
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(durationMs) FROM ${local.both} FACET runtime TIMESERIES AUTO"
      }
    }

    widget_table {
      title  = "エンドポイント別のサマリー"
      row    = 6
      column = 1
      width  = 8
      height = 4
      nrql_query {
        query = "SELECT count(*) AS '実行回数', percentage(count(*), WHERE success = 1) AS '成功率', average(durationMs) AS '平均(ms)', percentile(durationMs, 95) AS 'P95(ms)', latest(httpStatus) AS '最新ステータス' FROM ${local.both} FACET runtime, targetUrl LIMIT 100"
      }
    }

    widget_pie {
      title  = "HTTPステータスの内訳"
      row    = 6
      column = 9
      width  = 4
      height = 4
      nrql_query {
        query = "SELECT count(*) FROM ${local.both} FACET httpStatus, httpMessage"
      }
    }

    widget_area {
      title  = "アラートの発生状況 (${var.alert_policy_name})"
      row    = 10
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT count(*) FROM NrAiIncident WHERE policyName = '${var.alert_policy_name}' FACET event TIMESERIES AUTO"
      }
    }

    widget_table {
      title  = "直近の失敗"
      row    = 10
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT timestamp, runtime, sourceHost, targetUrl, httpStatus, httpMessage, durationMs FROM ${local.both} WHERE success = 0 LIMIT 100"
      }
    }
  }

  # ---------------------------------------------------------------- ECS (Flex)
  page {
    name = "ECS (Flex)"

    widget_line {
      title  = "エンドポイント別の成功率"
      row    = 1
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentage(count(*), WHERE success = 1) FROM ${local.ecs} FACET targetUrl TIMESERIES AUTO"
      }
    }

    widget_line {
      title  = "応答時間のパーセンタイル (ms)"
      row    = 1
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentile(durationMs, 50, 95, 99) FROM ${local.ecs} TIMESERIES AUTO"
      }
    }

    widget_line {
      title  = "エンドポイント別の平均応答時間 (ms)"
      row    = 4
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(durationMs) FROM ${local.ecs} FACET targetUrl TIMESERIES AUTO"
      }
    }

    widget_histogram {
      title  = "応答時間の分布 (ms)"
      row    = 4
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT histogram(durationMs, 2000, 20) FROM ${local.ecs}"
      }
    }

    widget_bar {
      title  = "実行元ホスト (タスク) 別の実行回数"
      row    = 7
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT count(*) FROM ${local.ecs} FACET sourceHost"
      }
    }

    widget_table {
      title  = "Flex の実行エラー (スクリプトのタイムアウトなど)"
      row    = 7
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT timestamp, error, error_msg FROM ${local.ecs} WHERE error IS NOT NULL OR error_msg IS NOT NULL LIMIT 50"
      }
    }
  }

  # ---------------------------------------------------------------- Lambda (Event API)
  page {
    name = "Lambda (Event API)"

    widget_line {
      title  = "エンドポイント別の成功率"
      row    = 1
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentage(count(*), WHERE success = 1) FROM ${local.lambda} FACET targetUrl TIMESERIES AUTO"
      }
    }

    widget_line {
      title  = "応答時間のパーセンタイル (ms)"
      row    = 1
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentile(durationMs, 50, 95, 99) FROM ${local.lambda} TIMESERIES AUTO"
      }
    }

    widget_line {
      title  = "エンドポイント別の平均応答時間 (ms)"
      row    = 4
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(durationMs) FROM ${local.lambda} FACET targetUrl TIMESERIES AUTO"
      }
    }

    widget_histogram {
      title  = "応答時間の分布 (ms)"
      row    = 4
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT histogram(durationMs, 2000, 20) FROM ${local.lambda}"
      }
    }

    widget_bar {
      title  = "HTTPステータス別の件数"
      row    = 7
      column = 1
      width  = 12
      height = 3
      nrql_query {
        query = "SELECT count(*) FROM ${local.lambda} FACET targetUrl, httpStatus, httpMessage"
      }
    }
  }

  # ---------------------------------------------------------------- レスポンス内容 (response.*)
  page {
    name = "レスポンス内容"

    widget_table {
      title  = "エンドポイント別の最新レスポンス"
      row    = 1
      column = 1
      width  = 12
      height = 3
      nrql_query {
        query = "SELECT latest(timestamp) AS '最終実行', latest(httpStatus) AS 'ステータス', latest(`response.id`) AS 'response.id', latest(`response.title`) AS 'response.title', latest(`response.body`) AS 'response.body', latest(`response.userId`) AS 'response.userId' FROM ${local.both} FACET runtime, targetUrl"
      }
    }

    widget_bar {
      title  = "response.id の値別の件数"
      row    = 4
      column = 1
      width  = 4
      height = 3
      nrql_query {
        query = "SELECT count(*) FROM ${local.both} FACET `response.id`"
      }
    }

    widget_table {
      title  = "直近のレスポンス (key:value に分解した値)"
      row    = 4
      column = 5
      width  = 8
      height = 3
      nrql_query {
        query = "SELECT timestamp, runtime, targetUrl, httpStatus, durationMs, `response.id`, `response.title`, `response.body`, `response.userId` FROM ${local.both} SINCE 1 hour ago LIMIT 100"
      }
    }

    widget_table {
      title  = "JSON以外のレスポンス本文 (responseBody)"
      row    = 7
      column = 1
      width  = 12
      height = 3
      nrql_query {
        query = "SELECT timestamp, runtime, targetUrl, httpStatus, responseBody FROM ${local.both} WHERE responseBody IS NOT NULL LIMIT 50"
      }
    }
  }
}
