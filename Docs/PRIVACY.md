# PRIVACY

Hanabi Radar はカメラ・マイク・現在地・モーションという機微な情報を扱います。設計上の原則と、
App Store の App Privacy 回答の下書きをここに記します。実装状況は正直に区別します。

## 原則（コードで担保）

- **コア計算は端末内で完結。** 推定数理 `HanabiCore` は Apple フレームワークにもネットワークにも依存せず、
  距離・方向・位置・誤差の計算はすべてオンデバイス。
- **生の映像・音声を外部送信しない。** 検出はリングバッファ上の特徴量で行い、生メディアは常時保存しない
  （診断保存はユーザーの明示操作時のみ・§23）。独自解析サーバーは持たない。
- **広告事業者へ現在地を渡さない。** 収益化は `PurchaseService` / `AdService` プロトコル背後に隔離し、
  位置情報を広告 SDK へ渡す経路を設けない。プレミアム購入後は広告 SDK を初期化しない設計（§19.3）。
- **測定停止でセンサーを即停止。** バックグラウンド測定は行わず、測定中である旨を画面に明示する。

## 外部へ出るデータ（正直な明記）

- **WeatherKit（Apple）**: 音速補正のため、観測点の座標を Apple の気象サービスへ送ります。
- **国土地理院 標高 API**: 地上高の計算のため、推定爆発地点などの座標（日本国内のみ）を URL クエリで送ります。
- **Google AdMob（無料版のみ）**: 端末識別子・IP アドレス・広告の操作情報を SDK が扱います。パーソナライズは
  UMP 同意と ATT 許可がある場合のみ。アプリが取得した現在地は SDK に渡しません。

## 権限と Purpose String

`HanabiRadar/App/Info.plist` に設定（日本語＝開発言語）。英語は
`HanabiRadar/Resources/en.lproj/InfoPlist.strings` で**ローカライズ済み**（`ja.lproj` も明示）:

| キー | 用途 |
|---|---|
| `NSCameraUsageDescription` | 花火の発光位置と方向の測定 |
| `NSMicrophoneUsageDescription` | 発光から爆発音までの時間差測定 |
| `NSLocationWhenInUseUsageDescription` | 観測地点を基準にした位置計算 |
| `NSMotionUsageDescription` | 端末の向き・角度の測定 |

現在地は **When In Use** のみ。Always は要求しません。

## データ削除

- 測定中の結果は、アプリが閉じられても失われないよう端末内に一時保存します（検出した光と音の時刻・向き・観測地点。映像と音声は
  含みません）。暗号化して保存し、バックアップには含めず、保存・破棄・「すべての履歴を削除」で消去します。
- 端末内の測定履歴は設定画面の「すべての履歴を削除」から削除できます（`SessionStore.deleteAll`・§20）。
- 答え合わせで選んだ打ち上げ場所は、その測定の記録として端末内に保存します。「元に戻す」か記録の削除で消えます。
  プレミアムの書き出しには選んだ場所そのものは含まれず、補正後の方位が入ります。
- 生の診断メディアを保存した場合もユーザーが削除できます。

## Privacy Manifest

`HanabiRadar/App/PrivacyInfo.xcprivacy` を同梱。トラッキングあり（広告）・DeviceID と AdvertisingData の収集を宣言し、
実際に使用する **Required-Reason API** を宣言します:

| カテゴリ | 理由コード | 該当箇所 |
|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | 単位設定（`@AppStorage`）を自アプリの UserDefaults に保存 |
| `NSPrivacyAccessedAPICategorySystemBootTime` | `35F9.1` | `ProcessInfo.systemUptime` による測定の共通時刻軸（端末内・アプリ内イベント間の経過時間） |

第三者 SDK を追加する際は、その SDK のマニフェスト・収集内容を確認し本ファイルと App Privacy 回答へ反映します。

## App Privacy 回答（下書き・提出時に確定）

- **「データを収集しない」は選べない。** AdMob SDK が収集するため、Google の公開している開示内容
  （識別子・使用状況・診断・おおよその位置）に合わせて回答する。
- **トラッキング**: あり（ATT 許可時のパーソナライズ広告）。
- **正確な位置**: WeatherKit と国土地理院への問い合わせに座標を使う（アプリ機能目的、本人に紐付けない）。
- **端末内のみで使用**: カメラ映像・マイク音声・モーション（送信なし）。

> 実装が進み挙動が変わった場合は本書と App Privacy 回答を必ず更新し、実際の挙動と一致させること。
