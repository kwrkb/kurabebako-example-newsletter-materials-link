# kurabebako-example-newsletter-materials-link

[kurabebako](https://kurabebako.com/) の作例 2 本目「勉強会の資料が引っ越しても、案内メールのリンクをそのまま使えるようにする」の成果物。
解説と判断の理由は [作例の記事](https://kurabebako.com/examples/newsletter-materials-link/)、資料の見本は
[公開ページ](https://kwrkb.github.io/kurabebako-example-newsletter-materials-link/)で見られます。

作ったのは Claude、判断と確認は人間が行いました。配信の実行と、届いたメールを開く操作は人間が行っています。

## 何をするものか

勉強会の案内メールに載せるリンクを 1 本の短縮リンクにしておき、資料の置き場所が変わったら転送先だけを替えます。メールは送り直しません。

| 部品 | 役割 | 操作する API |
| --- | --- | --- |
| GitHub Pages | 予習シート（`prep/`）と解答つき資料（`answers/`）を、別々の URL で配信する | `POST /repos/{owner}/{repo}/pages`（`scripts/pages.sh`） |
| Short.io（Free） | 資料の置き場所を 1 本の短縮リンクにまとめ、配信した後で転送先だけを替える | `POST /links`、`POST /links/{linkId}` の `originalURL`（`scripts/link.sh`） |
| Buttondown（Free） | 短縮リンクを載せた案内メールを下書きし、検証用の宛先 1 件に配信する | `POST /emails`（`status: draft`）、`PATCH /emails/{id}`（`status: about_to_send`）（`scripts/mail.sh`） |

確かめたことは 1 つです。配信は 1 通のまま、同じメールのリンクから、切り替えの前は予習シート、後は解答つき資料が開くこと。

## 実行した記録（2026-11-29）

実行ログは `runs/` にそのまま置いてあります（鍵と宛先は出していません。時刻は UTC）。

| 何をしたか | 結果 | ログ |
| --- | --- | --- |
| GitHub Pages を有効にする | 有効化から 52 秒で 3 ページが 200 | `runs/pages-20261129-1042.log` |
| 短縮リンクを作る（転送先は予習シート） | 302 で予習シートへ。応答の `cache-control` は `no-cache, no-store, must-revalidate` | `runs/link-20261129-1043.log` |
| 案内メールを下書きする | `status=draft`、`archival_mode=disabled` | `runs/mail-20261129-1043.log` |
| 宛先 1 件に配信する | 受付から 12 秒で `sent`。宛先 1 件・配達 1 件 | `runs/mail-20261129-1109.log`、`runs/mail-20261129-1111.log` |
| 転送先を解答つき資料に替える | 更新 API の送信から 3 秒後の最初の確認で、転送先が替わっていた | `runs/link-20261129-1115.log` |
| 配信が 1 通のままなのを確かめる | 配信済みのメール 1 通、購読者 1 件 | `runs/mail-20261129-1117.log` |
| 撤収する | 短縮リンクは削除の直後に 404。購読者 0 件、配信済みのメール 0 通 | `runs/teardown-20261129-1118.log` |

届いたメールのリンクは短縮リンクそのままで、Buttondown が末尾に `utm_source`・`utm_medium`・`utm_campaign` を足していました。
このクエリは Short.io の転送先までそのまま引き継がれます（`runs/link-20261129-1114.log`、`runs/link-20261129-1115.log` の最後の行）。

途中で止まった箇所も、ログに残しています。

- `runs/mail-20261129-1057.log`: 配信が 400 で止まった。Buttondown の設定でニュースレターの名前（Newsletter name）が空だと送信できない
- `runs/mail-20261129-1103.log`: 下書きの本文を入れ直した。本文の先頭で形式を明示しないと、自動判定が HTML を選び、`[文字](URL)` がリンクにならなかった
- `runs/teardown-20261129-1118.log` の前半: 本文なしの `DELETE` に `Content-Type: application/json` を付けると、Short.io が 400 を返す

検証に使った短縮リンク・購読者・メールは消してあります。残っているのは、このリポジトリと公開ページの 3 枚だけです。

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

   PowerShell から実行するときは、環境変数を先に置き、Git for Windows の bash をフルパスで呼びます。
   WSL を入れた Windows では `bash` だけだと WSL の bash が起動し、`op run` が渡した環境変数が届きません（`BUTTONDOWN_API_KEY が未設定` で止まります）:
   `$env:MAIL_TO='<自分の宛先>'; op run --env-file=buttondown.env.tpl -- "C:\Program Files\Git\bin\bash.exe" scripts/mail.sh send`

撤収は `op run --env-file=shortio.env.tpl --env-file=buttondown.env.tpl -- bash scripts/teardown.sh`。短縮リンク・購読者・メールを消し、資料のページは残します。

## 安全のための作り

- `mail.sh send` は、Buttondown に購読者が 1 件でもいると止まります（検証の宛先以外に届くため）。下書き以外の状態のメールは送りません
- 宛先はログにも URL にも載せません（ログは `<to>` に置き換え、購読者は ID で扱います）
- メールは `archival_mode: disabled` で作り、Buttondown の公開アーカイブに載せません

## 前提

- `bash`、`curl`、`jq`、`python`（3 系）、`gh`。Windows は Git for Windows の bash で動かしています
- GitHub Pages は公開リポジトリで無料。商取引が主目的のサイトには使えません（GitHub の利用規約）
- Short.io の Free は、同じ短縮 URL のまま転送先を何度でも替えられます
- Buttondown の新しいアカウントは、送信の前に審査があります。設定の Newsletter name が空だと送信できません
- Buttondown が `sending_requires_confirmation` を返したら、スクリプトが `X-Buttondown-Live-Dangerously` ヘッダーを付けて送り直します（今回の実行では求められませんでした）

## ライセンス

MIT
