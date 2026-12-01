#!/bin/sh
# Flexから実行される。環境変数 TARGET_URLS(カンマ区切り)の各URLへPOSTし、
# 結果をJSON配列で出力する(Flexは配列の要素ごとに1イベントを作る)。
# レスポンス本文がJSONなら key:value に分解し、"response.<キー>" 属性として出力する。
#   例: {"id":101,"user":{"name":"a"},"tags":["x"]} -> response.id, response.user.name, response.tags.0
# JSONでない本文は responseBody(先頭RESPONSE_BODY_MAX_CHARS文字)として出力する。
URLS="${TARGET_URLS:-https://jsonplaceholder.typicode.com/posts}"
MAX_BODY="${RESPONSE_BODY_MAX_CHARS:-2000}"
MAX_ATTRS=200
BODY_FILE=$(mktemp)
ERR_FILE=$(mktemp)
HOST=$(hostname)
trap 'rm -f "$BODY_FILE" "$ERR_FILE"' EXIT

# HTTPステータスの理由句 (HTTP/2 ではレスポンスに含まれないため自前で対応付ける)
reason() {
  case "$1" in
    200) echo "OK" ;; 201) echo "Created" ;; 202) echo "Accepted" ;; 204) echo "No Content" ;;
    301) echo "Moved Permanently" ;; 302) echo "Found" ;; 304) echo "Not Modified" ;;
    400) echo "Bad Request" ;; 401) echo "Unauthorized" ;; 403) echo "Forbidden" ;;
    404) echo "Not Found" ;; 405) echo "Method Not Allowed" ;; 408) echo "Request Timeout" ;;
    429) echo "Too Many Requests" ;;
    500) echo "Internal Server Error" ;; 502) echo "Bad Gateway" ;;
    503) echo "Service Unavailable" ;; 504) echo "Gateway Timeout" ;;
    *) echo "" ;;
  esac
}

# 本文JSONを { "response.a.b": 値 } のフラットなオブジェクトにする(null除外、文字列は4000文字まで)
FLATTEN='[paths(scalars) as $p
  | {key: ("response." + ($p | map(tostring) | join("."))), value: (getpath($p) | if type == "string" then .[0:4000] else . end)}
  | select(.value != null)] | .[0:$max] | from_entries'

post_one() {
  URL="$1"
  : > "$BODY_FILE"; : > "$ERR_FILE"
  OUT=$(curl -sS -m 10 -o "$BODY_FILE" -X POST "$URL" \
    -H 'Content-Type: application/json; charset=UTF-8' \
    -d '{"title":"flex-monitor","body":"health check from ECS","userId":1}' \
    -w '%{http_code} %{time_total}' 2>"$ERR_FILE")
  [ -z "$OUT" ] && OUT="000 0"
  CODE=${OUT%% *}
  [ "$CODE" = "000" ] && CODE=0
  SECS=${OUT##* }
  MS=$(awk -v s="$SECS" 'BEGIN{printf "%d", s*1000}')
  OK=0
  case "$CODE" in 2??) OK=1 ;; esac
  # メッセージ: 通信失敗時はcurlのエラー文、それ以外はHTTPの理由句
  if [ "$CODE" = "0" ]; then
    MSG=$(head -c 300 "$ERR_FILE" | tr -d '\n\r' | sed 's/^curl: //')
  else
    MSG=$(reason "$CODE")
  fi

  RESP=$(jq -c --argjson max "$MAX_ATTRS" "$FLATTEN" "$BODY_FILE" 2>/dev/null) || RESP='{}'
  [ -z "$RESP" ] && RESP='{}'
  RAW=$(head -c "$MAX_BODY" "$BODY_FILE")

  jq -nc --arg url "$URL" --argjson code "$CODE" --argjson ms "$MS" --argjson ok "$OK" \
    --argjson resp "$RESP" --arg raw "$RAW" --arg msg "$MSG" --arg host "$HOST" \
    '{targetUrl: $url, httpStatus: $code, durationMs: $ms, success: $ok, httpMessage: $msg, sourceHost: $host, runtime: "ecs-fargate"}
     + $resp
     + (if ($resp | length) == 0 and $raw != "" then {responseBody: $raw} else {} end)'
}

printf '['
FIRST=1
OLD_IFS=$IFS; IFS=','
for U in $URLS; do
  IFS=$OLD_IFS
  U=$(echo "$U" | tr -d ' ')
  [ -z "$U" ] && { IFS=','; continue; }
  [ "$FIRST" = 1 ] || printf ','
  FIRST=0
  post_one "$U" | tr -d '\n'
  IFS=','
done
IFS=$OLD_IFS
printf ']\n'
