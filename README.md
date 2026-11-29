# kurabebako-example-newsletter-materials-link

[kurabebako](https://kurabebako.com/) の作例 2 本目「勉強会の資料が引っ越しても、案内メールのリンクをそのまま使えるようにする」の成果物。

**制作中です。** ページとスクリプトは揃っていますが、配信と切り替えの実測はこれからで、`runs/` の実行ログはまだありません。

作るのは Claude、判断と確認は人間が行います。

## 何をするものか

勉強会の案内メールに載せるリンクを 1 本の短縮リンクにしておき、資料の置き場所が変わったら転送先だけを替えます。メールは送り直しません。

| 部品 | 役割 | 操作する API |
| --- | --- | --- |
| GitHub Pages | 予習シート（`prep/`）と解答つき資料（`answers/`）を、別々の URL で配信する | `POST /repos/{owner}/{repo}/pages`（`scripts/pages.sh`） |
| Short.io（Free） | 資料の置き場所を 1 本の短縮リンクにまとめ、配信した後で転送先だけを替える | `POST /links`、`POST /links/{linkId}` の `originalURL`（`scripts/link.sh`） |
| Buttondown（Free） | 短縮リンクを載せた案内メールを下書きし、検証用の宛先 1 件に配信する | `POST /emails`（`status: draft`）、`PATCH /emails/{id}`（`status: about_to_send`）（`scripts/mail.sh`） |

確かめることは 1 つです。配信は 1 通のまま、同じメールのリンクから、切り替えの前は予習シート、後は解答つき資料が開くこと。

## 同じものを自分の環境で動かす

1. このリポジトリを fork し、スクリプト実行時に `OWNER=<自分のユーザー名>` と `SHORTIO_DOMAIN=<Short.io に登録した自分のドメイン>` を渡す
2. 鍵を 2 つ用意する: Short.io の秘密鍵（Integrations & API）と、Buttondown の API キー（API → Keys。`subscriber_access`・`email_access`・`sending_access` を write にした追加のキー）。
   1Password を使うなら `shortio.env.tpl` / `buttondown.env.tpl` の `op://` 参照を自分の vault に合わせる。使わないなら環境変数を export する
3. 順に実行する（`gh auth login` 済みの前提）

   ```bash
   bash scripts/pages.sh enable                                                   # 資料を公開
   op run --env-file=shortio.env.tpl    -- bash scripts/link.sh create            # 短縮リンクを作る（転送先は予習シート）
   op run --env-file=buttondown.env.tpl -- bash scripts/mail.sh draft             # 案内メールを下書きする（送信は起きない）
   MAIL_TO=<自分の宛先> op run --env-file=buttondown.env.tpl -- bash scripts/mail.sh send   # 自分の 1 件にだけ配信する
   op run --env-file=shortio.env.tpl    -- bash scripts/link.sh point answers     # 転送先を解答つき資料に替える
   ```

   PowerShell から実行するときは環境変数を先に置きます: `$env:MAIL_TO='<自分の宛先>'; op run --env-file=buttondown.env.tpl -- bash scripts/mail.sh send`

撤収は `op run --env-file=shortio.env.tpl --env-file=buttondown.env.tpl -- bash scripts/teardown.sh`。短縮リンク・購読者・メールを消し、資料のページは残します。

## 安全のための作り

- `mail.sh send` は、Buttondown に購読者が 1 件でもいると止まります（検証の宛先以外に届くため）。下書き以外の状態のメールは送りません
- 宛先はログにも URL にも載せません（ログは `<to>` に置き換え、購読者は ID で扱います）
- メールは `archival_mode: disabled` で作り、Buttondown の公開アーカイブに載せません

## 前提

- `bash`、`curl`、`jq`、`python`（3 系）、`gh`。Windows は Git for Windows の bash で動かしています
- GitHub Pages は公開リポジトリで無料。商取引が主目的のサイトには使えません（GitHub の利用規約）
- Short.io の Free は、同じ短縮 URL のまま転送先を何度でも替えられます
- Buttondown の新しいアカウントは、送信の前に審査があります。新しい API キーで初めて送るときは `X-Buttondown-Live-Dangerously` ヘッダーが要ります（スクリプトが付け直します）

## ライセンス

MIT
