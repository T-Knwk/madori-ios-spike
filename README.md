# madori-ios-spike

Madori Studio の技術検証用リポジトリ。サンプルの間取り（架空）を iPhone のネイティブ 3D（Swift + RealityKit）で表示し、three.js 版と見比べる。

- `App/` アプリ本体（Swift）
- `Resources/sample_plan3d.json` サンプルの間取り。単位は mm、x＝東、y＝北
- `project.yml` XcodeGen の設定。Xcode のプロジェクトはビルド時に生成する
- `.github/workflows/simulator.yml` シミュレータでビルドし、4 つの視点（1階・2階・外観・LDK）を撮影して成果物に保存する

鍵・証明書などの秘密情報はリポジトリに置かない。実在の土地や物件の情報も置かない。

## TestFlight

`.github/workflows/testflight.yml` は、`testflight` ブランチに push したときに TestFlight へ送る。シークレット `APPLE_TEAM_ID`・`ASC_ISSUER_ID`・`ASC_KEY_ID`・`ASC_KEY_P8` が必要。

## 素材の出典

`Resources/models/` の家具モデルは、公開されている glTF モデルを USDZ に変換したもの。

- `GlamVelvetSofa.usdz`: Glam Velvet Sofa © 2021 Wayfair, LLC（CC BY 4.0）、Khronos glTF Sample Assets。布をグレーの単色に固定、画像を 1024px 以下に縮小
- 次の 5 点は Poly Haven（CC0）の 1k 版
  - `dining_chair_02.usdz`: Dining Chair 02（James Ray Cock）
  - `modern_coffee_table_01.usdz`: Modern Coffee Table 01（Amin）
  - `modern_wooden_cabinet.usdz`: Modern Wooden Cabinet（Patrik Pangerl）
  - `potted_plant_01.usdz`: Potted Plant 01（Rico Cilliers）
  - `side_table_01.usdz`: Side Table 01（James Ray Cock）

取得と変換には `tools/polyhaven_fetch.py` と `tools/gltf_to_usdz.py`、`tools/glb_to_usdz.py`（Blender の Python モジュール）を使った。
