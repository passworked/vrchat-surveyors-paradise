using System;
using System.IO;
using System.Linq;
using nadena.dev.modular_avatar.core;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using VRC.SDK3.Avatars.ScriptableObjects;
using Object = UnityEngine.Object;

namespace SurveyorsParadiseQA
{
    public static class SurveyorLocalizationAssets
    {
        private const string Folder = SurveyorAssets.Product + "/Localization";
        private static readonly string[] ReadoutRenderers =
        {
            "Survey HUD", "Measurement Frame/Survey Overlay", "Measurement Frame/Area Survey/Area Overlay"
        };

        public static string VariantPath(string tag) => Folder + "/" + tag + "/SurveyorsParadise_" + tag + ".prefab";

        public static void CreateVariants()
        {
            var locales = SurveyorLocaleCatalog.Load().locales;
            var original = AssetDatabase.LoadAssetAtPath<GameObject>(SurveyorAssets.PrefabPath);
            var originalMenu = original.GetComponent<ModularAvatarMenuInstaller>().menuToAppend;
            var originalNames = SurveyorLocaleCatalog.Traverse(originalMenu.controls.Single()).Select(control => control.name).ToArray();
            if (!originalNames.SequenceEqual(locales.Single(locale => locale.tag == "zh-Hans").menu))
                throw new InvalidOperationException("The base survey menu differs from the translation table.");
            if (locales.Any(locale => locale.menu.Length != originalNames.Length || File.Exists(VariantPath(locale.tag))))
                throw new InvalidOperationException("A translation is incomplete or a localized prefab already exists.");

            var preview = EditorSceneManager.NewPreviewScene();
            try
            {
                foreach (var locale in locales)
                {
                    if (!AssetDatabase.IsValidFolder(Folder + "/" + locale.tag))
                        AssetDatabase.CreateFolder(Folder, locale.tag);
                    Texture2D atlas = locale.labels.Length > 0 ? ImportReadoutAtlas(locale.tag) : null;
                    var instance = (GameObject)PrefabUtility.InstantiatePrefab(original, preview);
                    try
                    {
                        string name = "SurveyorsParadise_" + locale.tag;
                        instance.name = name;
                        var installer = instance.GetComponent<ModularAvatarMenuInstaller>();
                        int index = 0;
                        installer.menuToAppend = LocalizeMenu(originalMenu, locale.menu, ref index,
                            Folder + "/" + locale.tag + "/Menu.asset", null);
                        PrefabUtility.RecordPrefabInstancePropertyModifications(installer);
                        if (atlas != null) SetReadoutMaterials(instance, atlas, Folder + "/" + locale.tag);
                        var variant = PrefabUtility.SaveAsPrefabAsset(instance, VariantPath(locale.tag));
                        if (variant == null || PrefabUtility.GetPrefabAssetType(variant) != PrefabAssetType.Variant ||
                            PrefabUtility.GetCorrespondingObjectFromSource(variant) != original)
                            throw new InvalidOperationException("Prefab variant inheritance failed for " + locale.tag);
                    }
                    finally
                    {
                        Object.DestroyImmediate(instance);
                    }
                }
                AssetDatabase.SaveAssets();
            }
            finally
            {
                EditorSceneManager.ClosePreviewScene(preview);
            }
        }

        private static VRCExpressionsMenu LocalizeMenu(VRCExpressionsMenu original, string[] names, ref int index,
            string path, VRCExpressionsMenu root)
        {
            var menu = Object.Instantiate(original);
            menu.name = root == null ? "Menu" : original.name;
            if (root == null) AssetDatabase.CreateAsset(menu, path);
            else AssetDatabase.AddObjectToAsset(menu, root);
            foreach (var control in menu.controls)
            {
                control.name = names[index++];
                if (control.type != VRCExpressionsMenu.Control.ControlType.SubMenu) continue;
                control.subMenu = LocalizeMenu(control.subMenu, names, ref index, path, root ?? menu);
                control.subMenu.name = control.name;
                EditorUtility.SetDirty(control.subMenu);
            }
            EditorUtility.SetDirty(menu);
            return menu;
        }

        private static Texture2D ImportReadoutAtlas(string tag)
        {
            string path = Folder + "/" + tag + "-Readouts.png";
            var importer = (TextureImporter)AssetImporter.GetAtPath(path);
            if (importer == null) throw new FileNotFoundException("Missing localized readout atlas.", path);
            importer.npotScale = TextureImporterNPOTScale.None;
            importer.filterMode = FilterMode.Point;
            importer.alphaIsTransparency = false;
            importer.wrapMode = TextureWrapMode.Clamp;
            importer.mipmapEnabled = false;
            importer.sRGBTexture = false;
            importer.maxTextureSize = 512;
            importer.textureCompression = TextureImporterCompression.Uncompressed;
            importer.SaveAndReimport();
            return AssetDatabase.LoadAssetAtPath<Texture2D>(path);
        }

        private static void SetReadoutMaterials(GameObject variant, Texture2D atlas, string folder)
        {
            foreach (string path in ReadoutRenderers)
            {
                var renderer = variant.transform.Find(path).GetComponent<Renderer>();
                var material = new Material(renderer.sharedMaterial) { name = renderer.name };
                material.SetFloat("_LocaleEnabled", 1);
                material.SetTexture("_LocaleLabels", atlas);
                AssetDatabase.CreateAsset(material, folder + "/" + material.name + ".mat");
                renderer.sharedMaterial = material;
                PrefabUtility.RecordPrefabInstancePropertyModifications(renderer);
            }
        }
    }
}
