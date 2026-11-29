#!/usr/bin/env bash
# Buttondown で、短縮リンクを載せた案内メールを下書きし、検証用の宛先 1 件にだけ配信する。鍵は BUTTONDOWN_API_KEY。
#   bash scripts/mail.sh draft                 POST /emails（status=draft）。送信は起きない
#   MAIL_TO=<宛先> bash scripts/mail.sh send    購読者が 0 件なのを確かめる → 宛先 1 件を登録 → 下書きを about_to_send に → sent まで待つ
#   bash scripts/mail.sh status                メールの状態と、配信済みの通数を記録
#   bash scripts/mail.sh cleanup               この作例が作った購読者とメールだけ消す
# 宛先はログにも URL にも載せない（ログは <to> に置き換え、購読者は ID で扱う）。
LOG_NAME=mail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
MODE=${1:-status}
: "${BUTTONDOWN_API_KEY:?BUTTONDOWN_API_KEY が未設定（op run --env-file=buttondown.env.tpl で注入する）}"
API=https://api.buttondown.com/v1
AUTH="Authorization: Token $BUTTONDOWN_API_KEY"
TAG=kurabebako-example          # この作例が作った購読者の目印
TEMPLATE="$ROOT/mail/announcement.md"

err() { jq -r '"code=\(.code // "-") detail=\(.detail // "-")"' <<<"$1" 2>/dev/null | cut -c1-240 || true; }
subscriber_count() { http GET "$API/subscribers?page_size=1" "$AUTH" | jq -r '.count // "?"'; }

case "$MODE" in
  draft)
    [ -z "$(state_get email_id)" ] || die "既に email_id がある（$(state_get email_id)）。作り直すなら先に cleanup"
    short=$(state_get short_url); [ -n "$short" ] || die "short_url が無い。先に link.sh create"
    subject=$(sed -n '1s/^Subject: //p' "$TEMPLATE")
    text=$(tail -n +3 "$TEMPLATE"); text=${text//'{{SHORT_URL}}'/$short}
    # 本文の形式を Markdown と明示する。付けないと自動判定が fancy（HTML）を選び、[文字](URL) がリンクにならず改行も詰まった
    text="<!-- buttondown-editor-mode: plaintext -->$text"
    log "--- 下書きを作る（status=draft。送信は起きない） ---"
    # archival_mode=disabled: 検証用の 1 通を Buttondown の公開アーカイブに載せない
    body=$(jq -n --arg s "$subject" --arg b "$text" '{subject:$s, body:$b, status:"draft", archival_mode:"disabled"}')
    r=$(http POST "$API/emails" "$AUTH" "$body")
    [ "$(last_status)" = 201 ] || die "下書きが $(last_status): $(err "$r")"
    state_set email_id "$(jq -r .id <<<"$r")"
    log "draft: id=$(jq -r .id <<<"$r") status=$(jq -r .status <<<"$r") archival_mode=$(jq -r '.archival_mode // "-"' <<<"$r") subject=$(jq -r .subject <<<"$r")"
    log "draft: 本文に入れたリンク=$short"
    ;;
  send)
    : "${MAIL_TO:?MAIL_TO が未設定（自分で管理している検証用の宛先 1 件）}"
    eid=$(state_get email_id); [ -n "$eid" ] || die "email_id が無い。先に draft"
    log "--- 配信する（宛先は 1 件だけ） ---"
    # 安全装置 1: 検証の宛先以外の購読者がいれば、そこにも届くので止める。
    # 前の実行が購読者を作った後で止まっていたら（state に subscriber_id が残る）、その 1 件だけなのを確かめて作り直さない
    n=$(subscriber_count)
    sid=$(state_get subscriber_id)
    if [ -n "$sid" ]; then
      r=$(http GET "$API/subscribers/$sid" "$AUTH")
      [ "$(last_status)" = 200 ] || die "state の購読者 $sid が見つからない（$(last_status)）。cleanup してからやり直す"
      [ "$n" = 1 ] || die "購読者が $n 件ある（この作例が作ったのは 1 件）。検証の宛先以外に届くので配信しない"
      log "send: 前の実行で作った購読者を使う id=$sid type=$(jq -r .type <<<"$r")"
    else
      [ "$n" = 0 ] || die "既存の購読者が $n 件ある。検証の宛先以外に届くので配信しない"
    fi
    # 安全装置 2: 下書き以外（送信済み・予約済み）なら二重に送らない
    st=$(http GET "$API/emails/$eid" "$AUTH" | jq -r '.status // "-"')
    [ "$st" = draft ] || die "メールの status が $st（draft ではない）。二重に送らない"
    if [ -z "$sid" ]; then
      # 購読者を 1 件だけ作る。type=regular で確認メール（double opt-in）を省く。自分の宛先だから省いてよい
      r=$(http POST "$API/subscribers" "$AUTH" "$(jq -n --arg e "$MAIL_TO" --arg t "$TAG" '{email_address:$e, type:"regular", tags:[$t]}')")
      [ "$(last_status)" = 201 ] || die "購読者の作成が $(last_status): $(err "$r")"
      state_set subscriber_id "$(jq -r .id <<<"$r")"
      log "send: 購読者 id=$(jq -r .id <<<"$r") type=$(jq -r .type <<<"$r")"
    fi
    # 下書きを送信待ちにする。新しい鍵の初回は X-Buttondown-Live-Dangerously が要る（400 を記録してから付け直す）
    r=$(http PATCH "$API/emails/$eid" "$AUTH" '{"status":"about_to_send"}')
    if [ "$(jq -r '.code // empty' <<<"$r" 2>/dev/null)" = sending_requires_confirmation ]; then
      log "send: $(err "$r")"
      r=$(http PATCH "$API/emails/$eid" "$AUTH" '{"status":"about_to_send"}' "X-Buttondown-Live-Dangerously: true")
    fi
    [ "$(last_status)" = 200 ] || die "送信の受付が $(last_status): $(err "$r")"
    log "send: 受付 status=$(jq -r .status <<<"$r")"
    t0=$(ms); st=
    for i in $(seq 1 18); do
      sleep 10
      st=$(http GET "$API/emails/$eid" "$AUTH" | jq -r '.status // "-"')
      log "send: 確認 $i 回目 status=$st"
      [ "$st" = sent ] && break
    done
    log "send: 受付から $(( ( $(ms) - t0 ) / 1000 )) 秒で status=$st"
    [ "$st" = sent ] || die "3 分待っても sent にならなかった"
    ;;
  status)
    eid=$(state_get email_id); [ -n "$eid" ] || die "email_id が無い"
    r=$(http GET "$API/emails/$eid" "$AUTH")
    log "status: メール id=$eid status=$(jq -r '.status // "-"' <<<"$r") archival_mode=$(jq -r '.archival_mode // "-"' <<<"$r") publish_date=$(jq -r '.publish_date // "-"' <<<"$r")"
    a=$(http GET "$API/emails/$eid/analytics" "$AUTH" || true)
    log "status: recipients=$(jq -r '.recipients // "-"' <<<"$a" 2>/dev/null) deliveries=$(jq -r '.deliveries // "-"' <<<"$a" 2>/dev/null) clicks=$(jq -r '.clicks // "-"' <<<"$a" 2>/dev/null)"
    log "status: 配信済みのメール $(http GET "$API/emails?status=sent&page_size=1" "$AUTH" | jq -r '.count // "?"') 通、購読者 $(subscriber_count) 件"
    ;;
  cleanup)
    log "--- この作例が作った購読者とメールを消す ---"
    sid=$(state_get subscriber_id)
    if [ -n "$sid" ]; then
      http DELETE "$API/subscribers/$sid" "$AUTH" >/dev/null; log "cleanup: 購読者の削除 -> $(last_status)"
      state_del subscriber_id
    fi
    eid=$(state_get email_id)
    if [ -n "$eid" ]; then
      http DELETE "$API/emails/$eid" "$AUTH" >/dev/null; log "cleanup: メールの削除 -> $(last_status)"
      state_set deleted_email_id "$eid"; state_del email_id
    fi
    log "cleanup: 残り 購読者 $(subscriber_count) 件、配信済みのメール $(http GET "$API/emails?status=sent&page_size=1" "$AUTH" | jq -r '.count // "?"') 通、下書き $(http GET "$API/emails?status=draft&page_size=1" "$AUTH" | jq -r '.count // "?"') 件"
    ;;
  *) echo "usage: mail.sh draft|send|status|cleanup" >&2; exit 2 ;;
esac
