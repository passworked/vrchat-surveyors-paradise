# 测绘人的天堂 / Surveyor’s Paradise

[日本語](README.md) · [English](README.en.md) · **简体中文**

面向 VRChat Desktop 和 PCVR 的 Avatar 测绘工具，支持 HUD 遥测、A/B 两点放样与多边形面积测量。简体中文、日语、英语和韩语各有一个 Prefab 变体。

[下载 Unity 包](https://github.com/passworked/vrchat-surveyors-paradise/releases/latest) · [完整安装与操作说明](Assets/SurveyorsParadise/安装说明.md) · [多语言快速入门](Assets/SurveyorsParadise/Localization/README.md)

![自交五角星分区面积测量](Deliverables/EditorAcceptance/23-area-pentagram.png)

## 安装

1. 在 VRChat Creator Companion 中打开 Avatar 工程，并安装 VRChat Avatar SDK 和 Modular Avatar。编辑器验收使用 Unity 2022.3.22f1、Avatar SDK 3.10.6 和 Modular Avatar 1.19.1。
2. 导入 Releases 中的 `SurveyorsParadise.unitypackage`。
3. 从 `Assets/SurveyorsParadise/Localization/` 选择一个语言 Prefab 变体，直接放在 Avatar 根节点下。简中版本的表情菜单入口为「测绘」。每个 Avatar 安装一个变体。

## 功能

- **HUD** 显示世界 XYZ、网格、视角、速度和帧时间。可用二轴控件调节 HUD 位置。
- **A/B 放样** 首个点锁定后，另一个端点随 Avatar 实时更新，显示点坐标、平距、斜距、高差和方位。
- **面积** 最多记录 8 点，同时显示三维面积和 XZ 水平投影面积。自交轮廓会在投影交点切分，两项面积分别加总。注视世界标签可展开点、线或面的读数。

## 源码与验收

- `Assets/SurveyorsParadise/` 包含可编辑的着色器、材质、动画、菜单与 Prefab。使用源码时，将该目录和同名 `.meta` 复制到已有 VCC Avatar 工程的 `Assets/` 下。
- `Assets/SurveyorsParadiseQA/` 包含编辑器验收场景和作者工具。复制该目录及其 `.meta` 后，通过 `Surveyors Paradise > Run Editor Acceptance` 运行验收。[编辑器验收记录](Deliverables/编辑器验收记录.md)
- `Tools/SurveyorLocalization/` 包含读数字图烘焙脚本。用 Python 和 Pillow 运行 `python Tools/SurveyorLocalization/bake_labels.py <Fusion-Pixel-12px-proportional-BDF.zip>`。[字体发行版](https://github.com/TakWolf/fusion-pixel-font/releases/tag/2026.11.10)

## 许可证

- 原创代码和配套文档采用 [MIT](LICENSE)。
- 原创美术采用 [CC BY 4.0](Assets/SurveyorsParadise/Licenses/CC-BY-4.0.txt)。
- Fusion Pixel Font 字图遵循 [SIL Open Font License 1.1 及上游许可](Assets/SurveyorsParadise/Art/FusionPixel-12px-LICENSE.txt)。

[授权范围与美术署名方式](Assets/SurveyorsParadise/Licenses/README.md)
