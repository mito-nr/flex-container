variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "name" {
  type    = string
  default = "flex-post-monitor"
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

variable "image_tag" {
  type    = string
  default = "latest"
}
