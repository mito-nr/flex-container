variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "name" {
  type    = string
  default = "flex-post-monitor-lambda"
}

variable "newrelic_account_id" {
  type = string
}

variable "newrelic_license_key" {
  type      = string
  sensitive = true
}

variable "target_urls" {
  description = "POST先エンドポイントのリスト。環境変数 TARGET_URLS(カンマ区切り)として渡される"
  type        = list(string)
  default = [
    "https://jsonplaceholder.typicode.com/posts",
    "https://jsonplaceholder.typicode.com/comments",
    "https://jsonplaceholder.typicode.com/albums",
  ]
}

variable "schedule" {
  type    = string
  default = "rate(1 minute)"
}

variable "newrelic_region" {
  description = "New Relicアカウントのリージョン (us / eu / jp)"
  type        = string
  default     = "jp"

  validation {
    condition     = contains(["us", "eu", "jp"], var.newrelic_region)
    error_message = "newrelic_region は us / eu / jp のいずれかを指定してください。"
  }
}
