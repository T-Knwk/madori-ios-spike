# madori-ios-spike

Madori Studio の技術検証用リポジトリ。サンプルの間取り（架空）を iPhone のネイティブ 3D（Swift + RealityKit）で表示し、three.js 版と見比べる。

- `App/` アプリ本体（Swift）
- `Resources/sample_plan3d.json` サンプルの間取り。単位は mm、x＝東、y＝北
- `project.yml` XcodeGen の設定。Xcode のプロジェクトはビルド時に生成する
- `.github/workflows/simulator.yml` シミュレータでビルドし、4 つの視点（1階・2階・外観・LDK）を撮影して成果物に保存する

鍵・証明書などの秘密情報はリポジトリに置かない。実在の土地や物件の情報も置かない。

## TestFlight

`.github/workflows/testflight.yml` は、タグ `tf-*` を push したときに TestFlight へ送る。シークレット `APPLE_TEAM_ID`・`ASC_ISSUER_ID`・`ASC_KEY_ID`・`ASC_KEY_P8` が必要。

## 素材の出典

`Resources/models/` の家具モデルは、Khronos glTF Sample Assets のモデルを USDZ に変換し、画像を 1024px 以下に縮小したもの。

- `GlamVelvetSofa.usdz`: Glam Velvet Sofa © 2021 Wayfair, LLC（CC BY 4.0）。布をグレーに固定
- `SheenChair.usdz`: Sheen Chair © 2020 Wayfair, LLC（CC0）。布を Peacock に固定し、ラベルを除去
- `Plant.usdz`: Diffuse Transmission Plant。形状は Rico Cilliers / Poly Haven（CC0）、質感 © 2024 Darmstadt Graphics Group GmbH（CC BY 4.0）。飾りの虫を除去
