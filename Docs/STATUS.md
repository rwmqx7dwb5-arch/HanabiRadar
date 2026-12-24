# STATUS（開発状況の一覧）

最終更新: Phase 7。CI（`HanabiCore CI` / `iOS App CI`）が唯一の自動検証で、**開発環境（Windows）では Swift を実行していない**。
「実機未検証」は Mac + 実機 + Apple Developer アカウントが必要な項目。

## 完了（CI 検証対象）
- 推定数理コア `HanabiCore`、Capture 純ロジック、検出パイプライン、セッション集約、Python 参照オラクル照合
- 画面: 下部タブ（ホーム / 履歴 / 設定）/ 使い方ガイド（初回表示）/ 測定（全画面・音の到達ライン・次の爆発音までの目安・音が届いた時点の概算距離・測った花火の位置と距離をカメラ映像に重ねて表示・画面外なら矢印・誤検出をその場で取り消し・方位テープ・横向き対応・会場向けに画面を暗くするボタン）/ 練習（模擬の花火で同じ流れを試す。センサー・許可・通信を使わず、保存もしない）/ 結果（距離・高さ・方位と身近なものとの比較・指で回せる立体図 `SkyScene`（自分・距離の輪・各花火の方向と高さ・95%範囲を実寸比で表示。立体 / 横から / 上から）・音が届くまでの再生・誤検出した花火の除外・地図）/ 地図 / 履歴（月別の一覧と観測地点の地図）と詳細（結果画面と同じ数値・図・地図、名前・削除・画像つき共有）/ 購入（StoreKit の価格表示）/ 診断 / 手動観測地点
- 結果の共有は画像つき（`ShareCard`。座標と方位は含めない）
- UI テストの画面写真を iOS App CI の成果物 `screenshots-*` として保存（`-demo-capture` で模擬の花火を実際の検出器に流す）
- 検出: 街灯・月・手ぶれのある映像から新しい光だけを検出（`SkyChangeAnalyzer`）。音声が途切れても時刻がずれない。2 時間までの測定で方向を保持
- 花火の開いた大きさと号数の目安（測定中・結果・共有・履歴・JSON/GeoJSON）
- 権限: 測定開始時にカメラ→マイク→位置情報の順で許可を要求（`PermissionsReading.requestIfNeeded`）
- 永続化（SwiftData）、エクスポート（CSV/JSON/GeoJSON）、権限拒否モード、広告同意アーキテクチャ
- 地上高: 国土地理院 標高API（既定）＋キャッシュ。海外フォールバック（Open-Meteo）は既定 OFF
- 気象: 測定終了時に WeatherKit から観測点気象を取得（失敗時は固定値）、取得時のみ Apple 帰属表示
- 録画データの再生（診断画面: JSON 読込→本番と同じ解析を再実行、サンプル録画の書き出し）と、ライブ測定結果画面からの録画書き出し
- WeatherKit entitlement ファイル（`HanabiRadar.entitlements`）を target に結線済み（Apple Developer 側の capability 有効化は所有者）
- ローカライズ JA/EN（String Catalog＋`Formatting` の値文字列も言語切替）、Dynamic Type 対応のレイアウト、Reduce Motion 配慮、VoiceOver ラベル（測定画面）

## 所有者側の作業（Mac / 実機 / アカウント必須）
1. 実機で検証: 実際の花火での距離・位置（画面中央の方位・仰角は TestFlight 1.0 ビルド 2 で確認済み）・カメラ内部行列・A/V 同期・マイク設定・30 分連続試験
2. WeatherKit capability + entitlement の有効化、実取得の確認
3. StoreKit 商品登録（App Store Connect）、実購入/復元のサンドボックス確認
4. 本番の AdMob ID を build setting で上書き、App Store Connect の App Privacy 回答（広告 SDK 結線は実装済み・テスト ID）
5. 署名・TestFlight（`Docs/TESTFLIGHT_CLOUD_RELEASE.md`）、App Store 掲載素材の最終確定
6. 商用リリース時の標高データ源の確認（Open-Meteo 無料枠は非商用限定）

## 既知の未実装
- なし（コード側）。残りは上記「所有者側の作業」のみ。

詳細は [KNOWN_LIMITATIONS](KNOWN_LIMITATIONS.md)。
