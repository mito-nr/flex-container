variable "newrelic_account_id" {
  type = string
}

variable "newrelic_user_api_key" {
  description = "User API key (NRAK-...)。アラートの作成に使用する。ライセンスキーではない"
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

variable "notification_email" {
  description = "通知先メールアドレス"
  type        = string
  default     = "mito+test@newrelic.com"
}

variable "event_types" {
  description = "監視対象のカスタムイベント"
  type        = list(string)
  default     = ["ExternalApiPostSample", "ExternalApiPostLambdaSample"]
}

variable "aggregation_window" {
  description = "集計ウィンドウ(秒)"
  type        = number
  default     = 60
}

variable "threshold_duration" {
  description = "失敗が続く時間(秒)。aggregation_windowの倍数で指定"
  type        = number
  default     = 60
}
