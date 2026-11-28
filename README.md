# Surveyor’s Paradise

**日本語** · [English](README.en.md) · [简体中文](README.zh-CN.md)

VRChat の Desktop／PCVR 向けアバター用測量ツールです。HUD による計測情報の表示、A/B 2点による位置出し、多角形の面積測定に対応しています。簡体字中国語、日本語、英語、韓国語の Prefab バリアントが用意されています。

[Unity パッケージをダウンロード](https://github.com/passworked/vrchat-surveyors-paradise/releases/latest) · [詳しい導入・操作ガイド（中国語）](Assets/SurveyorsParadise/安装说明.md) · [多言語クイックスタート](Assets/SurveyorsParadise/Localization/README.md#日本語)

![自己交差する五芒星の面積測定](Deliverables/EditorAcceptance/23-area-pentagram.png)

## 導入

1. VRChat Creator Companion でアバタープロジェクトを開き、VRChat Avatar SDK と Modular Avatar を導入します。エディターでの動作確認には Unity 2022.3.22f1、Avatar SDK 3.10.6、Modular Avatar 1.19.1 を使用しています。
2. Releases から `SurveyorsParadise.unitypackage` をダウンロードし、インポートします。
3. `Assets/SurveyorsParadise/Localization/` から使用する言語の Prefab を選び、アバターのルート直下に配置します。日本語版は Expressions メニューの「測量」から開けます。アバターごとに一つのバリアントを使用してください。

## 機能

- **HUD** はワールド座標（XYZ）、グリッド、視点の向き、速度、フレーム時間を表示します。2軸コントロールで HUD の位置を調整できます。
- **A/B 2点** では、一方の点を固定すると、もう一方の点がアバターに追従します。各点の座標、水平距離、斜距離、高低差、方位を表示します。
- **面積** は最大8点を記録し、3次元の表面積と XZ 平面への水平投影面積を同時に表示します。輪郭が自己交差する場合は投影上の交点で領域を分割し、それぞれの面積を合計します。ワールド内のラベルに視線を合わせると、点・辺・面の測定値が展開されます。

## ソースコードと動作確認

- `Assets/SurveyorsParadise/` に編集可能なシェーダー、マテリアル、アニメーション、メニュー、Prefab が含まれています。ソースから導入する場合は、このフォルダーと対応する `.meta` ファイルを既存の VCC アバタープロジェクトの `Assets/` にコピーします。
- `Assets/SurveyorsParadiseQA/` にエディターでの動作確認用シーンと開発用ツールが含まれています。このフォルダーと対応する `.meta` ファイルをコピーし、`Surveyors Paradise > Run Editor Acceptance` からテストを実行します。[動作確認記録（中国語）](Deliverables/编辑器验收记录.md)
- `Tools/SurveyorLocalization/` に測定値ラベルの字形画像を生成するスクリプトが含まれています。Python と Pillow を用意し、`python Tools/SurveyorLocalization/bake_labels.py <Fusion-Pixel-12px-proportional-BDF.zip>` を実行します。[フォントのリリース](https://github.com/TakWolf/fusion-pixel-font/releases/tag/2026.11.10)

## ライセンス

- オリジナルのコードと付属ドキュメントには [MIT ライセンス](LICENSE) が適用されます。
- オリジナルのアートワークには [CC BY 4.0](Assets/SurveyorsParadise/Licenses/CC-BY-4.0.txt) が適用されます。
- Fusion Pixel Font の字形画像には [SIL Open Font License 1.1 および配布元のライセンス表記](Assets/SurveyorsParadise/Art/FusionPixel-12px-LICENSE.txt) が適用されます。

[ライセンスの適用範囲とアートワークのクレジット表記](Assets/SurveyorsParadise/Licenses/README.md)
