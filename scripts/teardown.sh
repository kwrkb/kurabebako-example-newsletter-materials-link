#!/usr/bin/env bash
# 撤収。短縮リンク → 購読者とメール の順に消す。資料の見本（GitHub Pages）は残す。鍵は 2 つとも要る。
#   op run --env-file=shortio.env.tpl --env-file=buttondown.env.tpl -- bash scripts/teardown.sh
# Pages も止めるなら、このあと bash scripts/pages.sh disable
LOG_NAME=teardown
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
S="$ROOT/scripts"
log "=== 撤収 ==="
if [ -n "$(state_get link_id)" ]; then bash "$S/link.sh" delete; else log "短縮リンクは無い（link_id なし）"; fi
bash "$S/mail.sh" cleanup
log "=== 残るのはリポジトリと GitHub Pages の 3 ページ。鍵は各サービスの画面で消す ==="
