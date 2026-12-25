# Hanabi Radar

花火の発光と爆発音の時間差、カメラ内の爆発位置、端末の姿勢・方位・現在地、気象条件を統合して、
花火の爆発地点を3次元推定する iPhone 向けエンターテインメントアプリです。一般ユーザーが花火大会を
科学的に楽しむための製品であり、測量・警備・軍事・捜査などの専門用途を目的としません。

> **English summary.** Hanabi Radar is an iPhone app that estimates the 3D position of a
> firework burst from the flash-to-bang delay, the burst's position in the camera frame,
> the device attitude/heading/location, and weather. It is a consumer entertainment app,
> not a surveying or surveillance tool. Every output is an **estimate** with an explicit
> uncertainty and confidence; the app never presents an estimate as a confirmed fact.

---

## できること

- **下見する**: 打ち上げ場所と見る場所を地図で選ぶと、花火の見える方位・高さ・大きさと音の遅れが行く前にわかる
- **測る**: 花火にカメラを向けて待つだけで、光と音の時間差から距離が出る。花火の位置と距離はカメラ映像にも重なる。拾えなかった光や音は、ボタンで手でも記録できる
- **見る**: 距離・高さ・方位・開いた大きさと、その誤差範囲。指で回せる立体図、地図、測定全体のまとめ
- **確かめる**: 実際の打ち上げ場所を地図で選ぶと、測った距離との差がわかり、コンパスのずれを補正できる
- **残す・伝える**: 開いた瞬間の写真（端末内のみ）、履歴、画像での共有（座標は含まない）、CSV / JSON / GeoJSON の書き出し（プレミアム）
- **試す**: 花火がなくても、模擬の花火で同じ流れを練習できる

## 現状（正直な開発ステータス）

アプリ本体は実装済みで、TestFlight で配信しています。**実際の花火での精度は未検証**です。
できていることと所有者側に残る作業は [STATUS](Docs/STATUS.md)、制限は [KNOWN_LIMITATIONS](Docs/KNOWN_LIMITATIONS.md) にまとめています。

### ビルド環境についての重要事項

本アプリは iPhone ネイティブ（Swift / SwiftUI / AVFoundation / WeatherKit / MapKit / StoreKit）です。
**ビルド・実機テスト・署名・TestFlight/App Store 提出には macOS + Xcode + Apple Developer アカウントが必須**です。
これらは所有者側（Mac・Apple アカウント保有者）の作業となります。

一方、推定数理コア `HanabiCore` は Apple フレームワークに依存しないため、**任意の Swift ツールチェーンで
ビルド・テストを実行して科学的正しさを検証できます**。

---

## リポジトリ構成

```
HanabiRadar/
├── HanabiCore/          推定数理（音速・測地・視線・誤差・クラスタリング。Apple 非依存）
├── HanabiCapture/       検出（光・音・対応付け）とセンサーの同期。純ロジックのみ
├── HanabiRadar/         アプリ本体（App / Capture / Data / Presentation / Monetization / Diagnostics）
├── HanabiRadarTests/    アプリの単体テスト
├── HanabiRadarUITests/  UI テスト（画面写真も残す）
├── tools/reference/     数式を独立実装した Python の参照オラクル
├── scripts/             TestFlight 用のアーカイブとアップロード
├── Docs/                設計・数理・制限・プライバシー・配信手順
└── project.yml          XcodeGen の定義（Xcode プロジェクトはここから生成）
```

---

## 推定数理コアのビルドとテスト（Mac / Swift ツールチェーンで実行可能）

```bash
cd HanabiCore
swift build
swift test
```

`swift test` は音速計算・測地変換の往復・カメラレイ・視線合成・誤差伝播・クラスタリング、
および**既知の真値から爆発位置を復元する合成データテスト**を検証します。詳細は
[`Docs/SCIENCE_AND_MATH.md`](Docs/SCIENCE_AND_MATH.md) を参照してください。

### 言語非依存の参照オラクル（Swift 無しでも実行可能）

```bash
python tools/reference/hanabi_reference.py
```

Python 標準ライブラリのみで同じ数式を独立実装し、合成fixture（`reference_scenes.json`）を再生成しつつ
測地往復と真値復元を自己検証します。Swift の `ReferenceFixtureTests` はこの fixture と照合するため、
数理の正しさは Swift ツールチェーンが無い環境でも独立に確認できます（[SCIENCE_AND_MATH §10](Docs/SCIENCE_AND_MATH.md)）。

> Windows 上には Swift ツールチェーンが無いため、このリポジトリを作成した環境では
> `swift test` は実行していません。Mac もしくは Swift 対応環境で上記コマンドを実行してください。
> 上記 Python オラクルはこの環境で実行し、数理の一致を確認済みです。

---

## 科学的誠実性の原則（本アプリの根幹）

- 出力は**推定**であり、確定情報として表示しない。
- 用語を厳密に区別する:
  - **爆発地点** … 光と音から推定した空中の位置
  - **爆発地点の直下** … 爆発地点を地表方向へ投影した緯度・経度
  - **推定打ち上げ区域** … 複数の爆発地点・傾向から推測した区域
  - **実際の発射筒位置** … 1台のiPhoneだけでは原則として確定できない
- すべての値に誤差範囲と信頼度を付け、信頼度を下げた主因を明示する。
- 気象値は取得時刻とデータ提供元を併記し、現地実測値と混同しない。

---

## 文書

[設計](Docs/ARCHITECTURE.md) / [数理](Docs/SCIENCE_AND_MATH.md) / [状況](Docs/STATUS.md) / [制限](Docs/KNOWN_LIMITATIONS.md) /
[テスト](Docs/TESTING.md) / [プライバシー](Docs/PRIVACY.md) / [収益化](Docs/MONETIZATION.md) /
[TestFlight 配信](Docs/TESTFLIGHT_CLOUD_RELEASE.md) / [App Store 提出](Docs/APP_STORE_RELEASE.md) /
[掲載素材](Docs/APP_STORE_LISTING.md) / [第三者ライセンス](Docs/THIRD_PARTY_NOTICES.md)
