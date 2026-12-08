# madori-ios-spike

Madori Studio の技術検証用リポジトリ。サンプルの間取り（架空）を iPhone のネイティブ 3D（Swift + RealityKit）で表示し、three.js 版と見比べる。

- `App/` アプリ本体（Swift）
- `Resources/sample_plan3d.json` サンプルの間取り。単位は mm、x＝東、y＝北
- `project.yml` XcodeGen の設定。Xcode のプロジェクトはビルド時に生成する
- `.github/workflows/simulator.yml` シミュレータでビルドし、4 つの視点（1階・2階・外観・LDK）を撮影して成果物に保存する

鍵・証明書などの秘密情報はリポジトリに置かない。実在の土地や物件の情報も置かない。
