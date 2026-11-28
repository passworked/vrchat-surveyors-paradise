# Surveyor’s Paradise

[日本語](README.md) · **English** · [简体中文](README.zh-CN.md)

Surveyor’s Paradise is an avatar-based surveying tool for VRChat Desktop and PCVR. It provides a telemetry HUD, A/B two-point stakeout, and polygon area measurement. Prefab variants are available in Simplified Chinese, Japanese, English, and Korean.

[Download the Unity package](https://github.com/passworked/vrchat-surveyors-paradise/releases/latest) · [Full installation and usage guide (Chinese)](Assets/SurveyorsParadise/安装说明.md) · [Multilingual quick start](Assets/SurveyorsParadise/Localization/README.md#english)

![Area measurement of a self-intersecting five-pointed star](Deliverables/EditorAcceptance/23-area-pentagram.png)

## Installation

1. Open an avatar project in VRChat Creator Companion and install the VRChat Avatar SDK and Modular Avatar. Editor acceptance testing used Unity 2022.3.22f1, Avatar SDK 3.10.6, and Modular Avatar 1.19.1.
2. Download `SurveyorsParadise.unitypackage` from Releases and import it.
3. Choose one language variant from `Assets/SurveyorsParadise/Localization/` and place it directly under the avatar root. The English variant adds **Survey** to the Expressions Menu. Use one variant per avatar.

## Features

- **HUD** shows world XYZ coordinates, grid coordinates, view direction, speed, and frame time. Use the two-axis control to reposition it.
- **A/B stakeout** lets you lock one point while the other follows the avatar in real time. It shows point coordinates, horizontal distance, slope distance, elevation difference, and bearing.
- **Area** records up to eight points and shows both 3D surface area and horizontal area projected onto the XZ plane. For self-intersecting outlines, it splits the outline at the projected intersections and sums each area measurement separately. Look at a world label to expand the readings for a point, edge, or region.

## Source and editor testing

- `Assets/SurveyorsParadise/` contains editable shaders, materials, animations, menus, and prefabs. To work from source, copy this folder and its matching `.meta` file into the `Assets/` folder of an existing VCC avatar project.
- `Assets/SurveyorsParadiseQA/` contains an editor acceptance scene and authoring tools. Copy that folder and its matching `.meta` file, then select `Surveyors Paradise > Run Editor Acceptance` to run the checks. [Editor acceptance record (Chinese)](Deliverables/编辑器验收记录.md)
- `Tools/SurveyorLocalization/` contains the script that bakes glyph images for the readouts. With Python and Pillow installed, run `python Tools/SurveyorLocalization/bake_labels.py <Fusion-Pixel-12px-proportional-BDF.zip>`. [Font release](https://github.com/TakWolf/fusion-pixel-font/releases/tag/2026.11.10)

## Licenses

- Original code and accompanying documentation are licensed under [MIT](LICENSE).
- Original artwork is licensed under [CC BY 4.0](Assets/SurveyorsParadise/Licenses/CC-BY-4.0.txt).
- Fusion Pixel Font glyph images are covered by the [SIL Open Font License 1.1 and upstream notices](Assets/SurveyorsParadise/Art/FusionPixel-12px-LICENSE.txt).

[License scope and artwork attribution](Assets/SurveyorsParadise/Licenses/README.md)
