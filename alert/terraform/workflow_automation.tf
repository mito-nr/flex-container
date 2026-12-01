# Issue 発生時に Workflow Automation を起動し、HTMLメールを送信する
#
#   アラート条件 → Issue(ACTIVATED) → アラートのワークフロー → Workflow Automation 宛先
#     → Workflow Automation (Issue を取得して HTML メールを組み立て) → メール宛先

locals {
  outage_workflow_name = "${var.name}-outage-email"
}

resource "newrelic_workflow_automation" "outage_email" {
  name       = local.outage_workflow_name
  scope_id   = var.newrelic_account_id
  scope_type = "ACCOUNT"
  definition = replace(
    replace(file("${path.module}/workflows/outage-email.yaml"), "__NAME__", local.outage_workflow_name),
    "__EMAIL_DESTINATION_ID__", newrelic_notification_destination.email.id
  )
}

# アラートから Workflow Automation を起動するための宛先 (User API key で認証)
resource "newrelic_notification_destination" "workflow_automation" {
  name = "${var.name}-workflow-automation"
  type = "WORKFLOW_AUTOMATION"

  # この宛先タイプでは property を使わないが、プロバイダの仕様で空の block が必要
  property {
    key   = ""
    value = ""
  }

  auth_custom_header {
    key   = "Api-Key"
    value = var.newrelic_user_api_key
  }
}

resource "newrelic_notification_channel" "workflow_automation" {
  name           = local.outage_workflow_name
  type           = "WORKFLOW_AUTOMATION"
  product        = "IINT"
  destination_id = newrelic_notification_destination.workflow_automation.id

  property {
    key   = "workflowAutomation"
    value = newrelic_workflow_automation.outage_email.name
  }

  # 定義を更新すると version が上がり、チャンネルも最新版を使うよう更新される
  property {
    key   = "workflowAutomationVersion"
    value = tostring(newrelic_workflow_automation.outage_email.version)
  }

  property {
    key   = "workflowAutomationLogLevel"
    value = "INFO"
  }

  # Workflow Automation の入力 (workflowInputs) に渡す値
  property {
    key   = "accountId"
    value = var.newrelic_account_id
  }

  property {
    key   = "issueId"
    value = "{{ issueId }}"
  }
}

resource "newrelic_workflow" "outage_email" {
  name                  = local.outage_workflow_name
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
    channel_id = newrelic_notification_channel.workflow_automation.id
    # 障害発生時だけ送る (確認・クローズでは送らない)
    notification_triggers = ["ACTIVATED"]
  }
}
