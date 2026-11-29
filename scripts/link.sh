#!/usr/bin/env bash
# Short.io の短縮リンクを 1 本作り、URL は変えずに転送先だけを差し替える。鍵は SHORTIO_API_KEY（hop だけは鍵なしで動く）。
#   bash scripts/link.sh create           POST /links（転送先は予習版）→ 実際にたどって 302 と Location を記録
#   bash scripts/link.sh point answers    POST /links/{id} の originalURL を解答版に替え、Location が替わるまでの秒数を記録
#   bash scripts/link.sh point prep       予習版に戻す
#   bash scripts/link.sh hop              短縮 URL を 1 回開き、ステータス・Location・Cache-Control を記録（転送先までは追わない）
#   HOP_QS='?utm_source=x' bash scripts/link.sh hop   クエリを付けて開く（転送先にクエリが引き継がれるかを見る）
#   bash scripts/link.sh show             GET /links/{id}（いまの転送先と redirectType）
#   bash scripts/link.sh delete           DELETE /links/{id} → 消えた後に短縮 URL が何を返すか
LOG_NAME=link
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
MODE=${1:-hop}
API=https://api.short.io
DOMAIN=${SHORTIO_DOMAIN:-kurabebako-lab.s.gy}   # Short.io に登録済みの自分のドメイン
LINK_PATH=${LINK_PATH:-study-materials}         # 短縮 URL の末尾。メールに載るので意味の分かる語にする
UA="kurabebako-example/1.0"

need_key() { : "${SHORTIO_API_KEY:?SHORTIO_API_KEY が未設定（op run --env-file=shortio.env.tpl で注入する）}"; AUTH="authorization: $SHORTIO_API_KEY"; }
need_link() {
  LINK_ID=$(state_get link_id); SHORT_URL=$(state_get short_url)
  [ -n "$LINK_ID" ] && [ -n "$SHORT_URL" ] || die "runs/state.json に link_id / short_url が無い。先に create"
}

# 短縮 URL を 1 回だけ開く。Location を stdout に返す（転送先のページまでは取りに行かない）
hop() {
  local h st loc cc
  h=$(mktemp)
  # HOP_QS: メールの中のリンクに付いていたクエリ（Buttondown が足す utm_* など）を付けて開くときに渡す
  st=$(curl -s --max-time 30 -o /dev/null -D "$h" -w '%{http_code}' -A "$UA" "$SHORT_URL${HOP_QS:-}") || st="curl-error"
  loc=$(grep -i '^location:' "$h" | head -1 | tr -d '\r' | cut -d' ' -f2- || true)
  cc=$(grep -i '^cache-control:' "$h" | head -1 | tr -d '\r' | cut -d' ' -f2- || true)
  rm -f "$h"
  log "hop: GET $SHORT_URL${HOP_QS:-} -> $st location=${loc:-なし} cache-control=${cc:-なし}"
  printf '%s' "$loc"
}

case "$MODE" in
  create)
    need_key
    [ -z "$(state_get link_id)" ] || die "既に link_id がある（$(state_get short_url)）。作り直すなら先に delete"
    log "--- 短縮リンクを作る（転送先は予習版 $PREP_URL） ---"
    body=$(jq -n --arg d "$DOMAIN" --arg u "$PREP_URL" --arg p "$LINK_PATH" --arg t "$REPO" '{domain:$d, originalURL:$u, path:$p, title:$t}')
    r=$(http POST "$API/links" "$AUTH" "$body")
    [ "$(last_status)" = 200 ] || die "作成が $(last_status): $(jq -r '.message // .error // "-"' <<<"$r" 2>/dev/null | cut -c1-200)"
    state_set link_id "$(jq -r .idString <<<"$r")"
    state_set short_url "$(jq -r .secureShortURL <<<"$r")"
    state_set points_to prep
    log "create: idString=$(jq -r .idString <<<"$r") shortURL=$(jq -r .secureShortURL <<<"$r") redirectType=$(jq -r '.redirectType // "-"' <<<"$r") duplicate=$(jq -r '.duplicate // false' <<<"$r")"
    need_link
    loc=$(hop)
    [ "$loc" = "$PREP_URL" ] || log "注意: Location が予習版ではない（$loc）"
    ;;
  point)
    need_key; need_link
    case "${2:-}" in
      prep) TARGET=$PREP_URL ;;
      answers) TARGET=$ANSWERS_URL ;;
      *) echo "usage: link.sh point prep|answers" >&2; exit 2 ;;
    esac
    log "--- 転送先を $2 に替える（短縮 URL は $SHORT_URL のまま） ---"
    before=$(hop)
    log "point: 替える前の Location=$before"
    t0=$(ms)
    r=$(http POST "$API/links/$LINK_ID" "$AUTH" "$(jq -n --arg u "$TARGET" '{originalURL:$u}')")
    [ "$(last_status)" = 200 ] || die "更新が $(last_status): $(jq -r '.message // .error // "-"' <<<"$r" 2>/dev/null | cut -c1-200)"
    log "point: originalURL=$(jq -r .originalURL <<<"$r") shortURL=$(jq -r .secureShortURL <<<"$r") redirectType=$(jq -r '.redirectType // "-"' <<<"$r")"
    state_set points_to "$2"
    # 更新 API が 200 を返してから、実際の転送が替わるまでを 2 秒おきに見る（最大 5 分）
    for i in $(seq 1 150); do
      loc=$(hop)
      if [ "$loc" = "$TARGET" ]; then
        log "point: 更新 API の送信から $(( ( $(ms) - t0 ) / 1000 )) 秒で Location が替わった（$i 回目の確認）"
        exit 0
      fi
      sleep 2
    done
    die "5 分待っても Location が $TARGET にならなかった"
    ;;
  hop) need_link; hop >/dev/null ;;
  show)
    need_key; need_link
    r=$(http GET "$API/links/$LINK_ID" "$AUTH")
    log "show: originalURL=$(jq -r .originalURL <<<"$r") path=$(jq -r .path <<<"$r") redirectType=$(jq -r '.redirectType // "-"' <<<"$r") archived=$(jq -r '.archived // false' <<<"$r")"
    ;;
  delete)
    need_key; need_link
    log "--- 短縮リンクを消す ---"
    r=$(http DELETE "$API/links/$LINK_ID" "$AUTH")
    log "delete: $(last_status) success=$(jq -r '.success // "-"' <<<"$r" 2>/dev/null) message=$(jq -r '.message // .error // "-"' <<<"$r" 2>/dev/null | cut -c1-160)"
    [ "$(last_status)" = 200 ] || [ "$(last_status)" = 404 ] || die "削除できなかった"
    hop >/dev/null
    state_set deleted_short_url "$SHORT_URL"
    state_del link_id; state_del short_url; state_del points_to
    ;;
  *) echo "usage: link.sh create|point prep|point answers|hop|show|delete" >&2; exit 2 ;;
esac
