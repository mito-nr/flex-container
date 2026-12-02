variable "newrelic_account_id" {
  type = string
}

variable "newrelic_user_api_key" {
  description = "User API key (NRAK-...)。ダッシュボードの作成に使用する"
  type        = string
  sensitive   = true
}

variable "newrelic_region" {
  description = "New Relicアカウントのリージョン (US / EU / JP)"
  type        = string
  default     = "JP"

  validation {
    condition     = contains(["US", "EU", "JP"], var.newrelic_region)
    error_message = "newrelic_region は US / EU / JP のいずれかを指定してください。"
  }
}

variable "name" {
  type    = string
  default = "flex-post-monitor"
}

variable "alert_policy_name" {
  description = "アラートの発生状況を表示するポリシー名 (alert/terraform で作成したもの)"
  type        = string
  default     = "flex-post-monitor"
}
