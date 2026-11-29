#!/usr/bin/env bash
# 各スクリプトが source する共通部分。ログの置き場・状態ファイル・HTTP 呼び出しの薄い包み。
# 鍵の値は一切出力しない（ヘッダーに載せるだけ）。ログは runs/ に残し、リポジトリに含める（記事から証拠としてリンクする）。
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OWNER=${OWNER:-kwrkb}
REPO=${REPO:-kurabebako-example-newsletter-materials-link}
SITE_URL="https://$OWNER.github.io/$REPO/"
PREP_URL="${SITE_URL}prep/"         # 切り替え前に開かせる資料
ANSWERS_URL="${SITE_URL}answers/"   # 切り替え後に開かせる資料

RUNS="$ROOT/runs"
mkdir -p "$RUNS"
STATE="$RUNS/state.json"                     # link_id / short_url / email_id など、秘密ではない識別子の控え
LOG="$RUNS/${LOG_NAME:-run}-$(date -u +%Y%m%d-%H%M).log"
HDR=$(mktemp)
STATUS_FILE=$(mktemp)                        # http() は $(...) の中で呼ぶので、ステータスは変数ではなくファイルで渡す
trap 'rm -f "$HDR" "$STATUS_FILE"' EXIT

# 配信先のアドレス。ログはリポジトリに入れて公開するので、書く前に必ず <to> へ置き換える
# （op run が伏せるのは標準出力だけで、ファイルには素で残るため）
MAIL_TO=${MAIL_TO:-}
redact() { local s=$1; [ -n "$MAIL_TO" ] && s=${s//"$MAIL_TO"/<to>}; printf '%s' "$s"; }

# stderr に出す。関数の戻り値（stdout）にログが混ざると jq が壊れるため
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$(redact "$*")" | tee -a "$LOG" >&2; }
die() { log "中止: $*"; exit 1; }
ms() { python -c 'import time; print(int(time.time()*1000))'; }

state_get() { [ -f "$STATE" ] && jq -r --arg k "$1" '.[$k] // empty' "$STATE" || true; }
state_set() {
  local tmp; tmp=$(mktemp)
  if [ -f "$STATE" ]; then jq --arg k "$1" --arg v "$2" '.[$k] = $v' "$STATE" > "$tmp"; else jq -n --arg k "$1" --arg v "$2" '{($k): $v}' > "$tmp"; fi
  mv "$tmp" "$STATE"
}
state_del() {
  [ -f "$STATE" ] || return 0
  local tmp; tmp=$(mktemp)
  jq --arg k "$1" 'del(.[$k])' "$STATE" > "$tmp" && mv "$tmp" "$STATE"
}

# http <METHOD> <URL> <AUTH ヘッダー> [JSON] [追加ヘッダー] → 本文を stdout。ステータスと所要時間はログへ、ステータスは last_status でも読める
http() {
  local method=$1 url=$2 auth=$3 body=${4:-} extra=${5:-}
  local args=(-s -D "$HDR" -X "$method" -H "$auth" -H "Accept: application/json")
  # Content-Type は本文があるときだけ付ける。本文なしの DELETE に application/json を付けると Short.io は 400 を返す
  [ -n "$body" ] && args+=(-H "Content-Type: application/json" -d "$body")
  [ -n "$extra" ] && args+=(-H "$extra")
  local t0 out status; t0=$(ms)
  out=$(curl "${args[@]}" "$url")
  status=$(head -1 "$HDR" | awk '{print $2}')
  printf '%s' "$status" > "$STATUS_FILE"
  log "$method ${url#https://} -> $status ($(( $(ms) - t0 )) ms)"
  printf '%s' "$out"
}
last_status() { cat "$STATUS_FILE"; }

# 指定した URL の HTTP ステータスだけを返す（本文は捨てる）
url_status() { curl -s -o /dev/null -w '%{http_code}' -H "Cache-Control: no-cache" "$1"; }
site_status() { url_status "$SITE_URL"; }
