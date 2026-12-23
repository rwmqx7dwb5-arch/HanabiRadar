# TESTFLIGHT_CLOUD_RELEASE — Mac 不要のクラウド署名・TestFlight 配信

GitHub Actions の macOS ランナー上で [`scripts/testflight.sh`](../scripts/testflight.sh) がアーカイブし、
Xcode のクラウド署名で App Store Connect へアップロードする。証明書用リポジトリ・アクセストークン・
パスフレーズ・Mac・実機登録は不要。

TestFlight へのアップロードは App Store への公開ではない（公開には別途「審査に提出」が必要）。

## 登録済みのもの

| 項目 | 値 |
|---|---|
| Bundle ID | `app.hanabiradar`（WeatherKit 有効） |
| Team ID | `J87G9Y9Z99` |
| App Store Connect アプリ | Hanabi Radar |
| アプリ内購入 | `app.hanabiradar.premium.lifetime`（非消耗型・¥100） |

## 必要な操作（API キー 1 つ）

1. [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api) → ユーザとアクセス →
   統合 → App Store Connect API → 「＋」。役割は **Admin**（クラウド署名に必要）。
2. `AuthKey_XXXXXXXXXX.p8` をダウンロードする（一度きり。リポジトリに置かない）。
3. ページ上部の Issuer ID を控え、リポジトリ直下で実行する:

   ```powershell
   .\scripts\set-asc-secrets.ps1 -KeyFile "$HOME\Downloads\AuthKey_XXXXXXXXXX.p8" -IssuerId "<Issuer ID>"
   ```

4. GitHub → Actions → **TestFlight Release** → Run workflow（`main`）。
5. 処理完了後（数分〜十数分）、App Store Connect の TestFlight タブで内部テストに自分を追加し、
   iPhone の TestFlight アプリからインストールする。

## App Store 提出前に必要なもの（TestFlight には不要）

- secrets `ADMOB_APP_ID` / `ADMOB_INTERSTITIAL_UNIT_ID`（本番 ID）。未設定のビルドは Google の
  テスト広告を表示するため、審査に提出しない。
- 有料アプリ契約と口座・税務情報（アプリ内購入の販売に必要）。
