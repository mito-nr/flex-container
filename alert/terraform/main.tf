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
  # 失敗(success = 0)したPOSTを、URL・ステータス・メッセージ・ホスト別に検知する
  nrql = "SELECT count(*) FROM ${join(", ", var.event_types)} WHERE success = 0 FACET targetUrl, httpStatus, httpMessage, sourceHost"

  # Handlebarsのヘルパー(#if / #each / #unless)で、FACETのタグを取り出す。
  # タグは配列で渡されるため #each で展開し、未設定の場合は N/A を表示する。
  tag_host    = "{{#if accumulations.tag.sourceHost}}{{#each accumulations.tag.sourceHost}}{{this}}{{#unless @last}}, {{/unless}}{{/each}}{{else}}N/A{{/if}}"
  tag_status  = "{{#if accumulations.tag.httpStatus}}{{#each accumulations.tag.httpStatus}}{{this}}{{#unless @last}}, {{/unless}}{{/each}}{{else}}N/A{{/if}}"
  tag_message = "{{#if accumulations.tag.httpMessage}}{{#each accumulations.tag.httpMessage}}{{this}}{{#unless @last}}, {{/unless}}{{/each}}{{else}}N/A{{/if}}"
  tag_url     = "{{#if accumulations.tag.targetUrl}}{{#each accumulations.tag.targetUrl}}{{this}}{{#unless @last}}, {{/unless}}{{/each}}{{else}}N/A{{/if}}"

  email_subject = "[{{priority}}] 外部API POST失敗: ${local.tag_status} ${local.tag_url}"
  email_body    = <<-EOT
    外部APIへのPOSTが失敗しました。

    ホスト名: ${local.tag_host}
    レスポンスコード: ${local.tag_status}
    レスポンスメッセージ: ${local.tag_message}
    エンドポイントURL: ${local.tag_url}

    状態: {{state}}
    アラート: {{#if annotations.title}}{{#each annotations.title}}{{this}}{{/each}}{{else}}N/A{{/if}}
    Issue: {{issuePageUrl}}
  EOT
}

resource "newrelic_alert_policy" "this" {
  name                = var.name
  incident_preference = "PER_CONDITION_AND_TARGET"
}

resource "newrelic_nrql_alert_condition" "post_failed" {
  policy_id   = newrelic_alert_policy.this.id
  name        = "${var.name}: POST failed"
  description = "外部APIへのPOSTが失敗 (success = 0)"
  type        = "static"

  # Issue タイトルにエンドポイントURLを入れる。Workflow Automation はタイトルの " | " 以降をURLとして取り出す
  title_template = "POST失敗 {{tags.httpStatus}} | {{tags.targetUrl}}"
  enabled        = true

  nrql {
    query = local.nrql
  }

  critical {
    operator              = "above"
    threshold             = 0
    threshold_duration    = var.threshold_duration
    threshold_occurrences = "all"
  }

  aggregation_method = "event_timer"
  aggregation_window = var.aggregation_window
  aggregation_timer  = 30

  # 失敗が止まるとデータが無くなるので、データ欠落で Issue をクローズする
  expiration_duration            = 120
  close_violations_on_expiration = true
  open_violation_on_expiration   = false
  violation_time_limit_seconds   = 86400
}

resource "newrelic_notification_destination" "email" {
  name = "${var.name}-email"
  type = "EMAIL"

  property {
    key   = "email"
    value = var.notification_email
  }

  # New Relic 側が確認メール送信済みフラグ(link_sent_email)を追加するため、差分を無視する
  lifecycle {
    ignore_changes = [property]
  }
}

resource "newrelic_notification_channel" "email" {
  name           = "${var.name}-email"
  type           = "EMAIL"
  product        = "IINT"
  destination_id = newrelic_notification_destination.email.id

  property {
    key   = "subject"
    value = local.email_subject
  }

  property {
    key   = "customDetailsEmail"
    value = local.email_body
  }
}

resource "newrelic_workflow" "this" {
  name                  = var.name
  muting_rules_handling = "NOTIFY_ALL_ISSUES"

  issues_filter {
    name = "policy"
    type = "FILTER"

    predicate {
      attribute = "labels.policyIds"
      operator  = "EXACTLY_MATCHES"
      values    = [newrelic_alert_policy.this.id]
    }
  }

  destination {
    channel_id = newrelic_notification_channel.email.id
  }
}
