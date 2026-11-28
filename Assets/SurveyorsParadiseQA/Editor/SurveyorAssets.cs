using System;
using System.IO;
using System.Linq;
using nadena.dev.modular_avatar.core;
using UnityEditor;
using UnityEditor.Animations;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using VRC.Dynamics;
using VRC.SDK3.Avatars.Components;
using VRC.SDK3.Avatars.ScriptableObjects;
using VRC.SDK3.Dynamics.Constraint.Components;

namespace SurveyorsParadiseQA
{
    public static class SurveyorAssets
    {
        public const string Product = "Assets/SurveyorsParadise";
        public const string PrefabPath = Product + "/SurveyorsParadise_MA.prefab";
        internal const string GlyphAtlasPath = Product + "/Art/FusionPixel-12px-Proportional-Atlas.png";
        public const string ScenePath = "Assets/SurveyorsParadiseQA/SurveyorAcceptance.unity";
        private const string Art = Product + "/Art";
        private const string Fx = Product + "/FX";
        private const string FramePath = "Measurement Frame";
        private const string OverlayPath = FramePath + "/Survey Overlay";
        private const string HudPath = "Survey HUD";
        private static readonly Bounds RendererBounds = new Bounds(Vector3.up, Vector3.one * 4);

        [MenuItem("Surveyors Paradise/Run Editor Acceptance")]
        public static void RunEditorAcceptance()
        {
            if (EditorApplication.isPlayingOrWillChangePlaymode ||
                !EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            EditorSceneManager.OpenScene(ScenePath);
            File.WriteAllText("Library/SurveyorAcceptanceResult.txt", "RUNNING");
            SessionState.SetBool(SurveyorPreview.AutomatedKey, true);
            EditorApplication.EnterPlaymode();
        }

        // Initial authoring entry point. The generated files are ordinary editable Unity assets.
        public static void CreateProduct()
        {
            if (AssetDatabase.LoadAssetAtPath<GameObject>(PrefabPath) != null)
                throw new InvalidOperationException("SurveyorsParadise_MA.prefab already exists.");

            if (!AssetDatabase.IsValidFolder(Fx)) AssetDatabase.CreateFolder(Product, "FX");
            string atlasPath = GlyphAtlasPath;
            var atlasImporter = (TextureImporter)AssetImporter.GetAtPath(atlasPath);
            atlasImporter.npotScale = TextureImporterNPOTScale.None;
            atlasImporter.filterMode = FilterMode.Point;
            atlasImporter.wrapMode = TextureWrapMode.Clamp;
            atlasImporter.mipmapEnabled = false;
            atlasImporter.textureCompression = TextureImporterCompression.Uncompressed;
            atlasImporter.alphaIsTransparency = true;
            atlasImporter.SaveAndReimport();

            var shader = AssetDatabase.LoadAssetAtPath<Shader>(Product + "/Shaders/SurveyorsParadise.shader");
            var material = new Material(shader);
            material.SetTexture("_Atlas", AssetDatabase.LoadAssetAtPath<Texture2D>(atlasPath));
            AssetDatabase.CreateAsset(material, Art + "/SurveyOverlay.mat");

            var mesh = CreateCarrierMesh();
            AssetDatabase.CreateAsset(mesh, Art + "/SurveyCarrier.asset");

            var root = new GameObject("SurveyorsParadise_MA");
            try
            {
                Transform frame = CreateMeasurementFrame(root.transform);
                Transform a = CreateAnchor("Point A", frame, root.transform);
                Transform b = CreateAnchor("Point B", frame, root.transform);
                var renderer = Child("Survey Overlay", frame).gameObject.AddComponent<SkinnedMeshRenderer>();
                renderer.sharedMesh = mesh;
                renderer.sharedMaterial = material;
                renderer.rootBone = frame;
                renderer.bones = new[] { frame, a, b };
                renderer.quality = SkinQuality.Bone1;
                renderer.localBounds = mesh.bounds;
                renderer.shadowCastingMode = ShadowCastingMode.Off;
                renderer.receiveShadows = false;
                renderer.lightProbeUsage = LightProbeUsage.Off;
                renderer.reflectionProbeUsage = ReflectionProbeUsage.Off;
                renderer.skinnedMotionVectors = false;
                AddHudRenderer(root.transform, (Texture2D)material.GetTexture("_Atlas"));

                var merge = root.AddComponent<ModularAvatarMergeAnimator>();
                var controller = CreateController();
                merge.animator = controller;
                merge.layerType = VRCAvatarDescriptor.AnimLayerType.FX;
                merge.pathMode = MergeAnimatorPathMode.Relative;
                merge.matchAvatarWriteDefaults = true;

                var parameters = root.AddComponent<ModularAvatarParameters>();
                var menu = ScriptableObject.CreateInstance<VRCExpressionsMenu>();
                foreach (string name in new[] { "HUD", "A", "B" })
                {
                    string parameter = "SP/" + name;
                    parameters.parameters.Add(new ParameterConfig
                    {
                        nameOrPrefix = parameter,
                        syncType = ParameterSyncType.Bool,
                        localOnly = true,
                        saved = false,
                        hasExplicitDefaultValue = true,
                        defaultValue = 0
                    });
                    menu.controls.Add(new VRCExpressionsMenu.Control
                    {
                        name = name,
                        type = VRCExpressionsMenu.Control.ControlType.Toggle,
                        parameter = new VRCExpressionsMenu.Control.Parameter { name = parameter },
                        value = 1
                    });
                }
                AssetDatabase.CreateAsset(menu, Fx + "/SurveyMenu.asset");
                WrapSurveyMenu(menu);
                AddHudPositionControls(controller, parameters, menu.controls[0].subMenu);
                root.AddComponent<ModularAvatarMenuInstaller>().menuToAppend = menu;
                SurveyorAreaAssets.Install(root);
                SetMenuIcons(menu);
                PrefabUtility.SaveAsPrefabAsset(root, PrefabPath);
                AssetDatabase.SaveAssets();
            }
            finally
            {
                UnityEngine.Object.DestroyImmediate(root);
            }
        }

        public static void SetMenuIcons(VRCExpressionsMenu menu)
        {
            AssignIcons(menu, ("测绘", "survey"));
            var survey = menu.controls.Single(control => control.name == "测绘").subMenu;
            AssignIcons(survey, ("HUD", "hud"), ("A/B 两点", "ab"), ("面积", "area"));
            AssignIcons(survey.controls.Single(control => control.name == "HUD").subMenu,
                ("显示 HUD", "hud-visible"), ("HUD 位置", "hud-position"));
            AssignIcons(survey.controls.Single(control => control.name == "A/B 两点").subMenu,
                ("A", "point-a"), ("B", "point-b"));
            AssignIcons(survey.controls.Single(control => control.name == "面积").subMenu,
                ("记录点", "area-record"), ("撤销末点", "area-undo"), ("闭合", "area-close"),
                ("继续采点", "area-continue"), ("清空", "area-clear"));
        }

        private static void AssignIcons(VRCExpressionsMenu menu, params (string Label, string Asset)[] icons)
        {
            foreach (var (label, asset) in icons)
            {
                string path = Art + "/Menu/" + asset + ".png";
                var texture = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
                if (texture == null) throw new FileNotFoundException("Missing Survey menu icon.", path);
                menu.controls.Single(control => control.name == label).icon = texture;
            }
            EditorUtility.SetDirty(menu);
        }

        private static Mesh CreateCarrierMesh()
        {
            // Valid triangles survive mesh processing. The shader subtracts their authored offsets from the skinned origins.
            const int carrierVertices = 12;
            Vector2[] offsets = { new Vector2(-0.125f, -0.125f), new Vector2(0.125f, -0.125f), new Vector2(0, 0.125f) };
            int[] boundsCorners = { 0, 1, 3, 4, 6, 7 };
            var vertices = new Vector3[carrierVertices + boundsCorners.Length];
            var uv = new Vector2[vertices.Length];
            var uv2 = new Vector2[vertices.Length];
            var weights = new BoneWeight[vertices.Length];
            var indices = new int[vertices.Length];
            for (int i = 0; i < carrierVertices; i++)
            {
                int bone = i % 3;
                Vector2 offset = offsets[bone];
                vertices[i] = new Vector3(offset.x, 0, offset.y);
                uv[i] = new Vector2(2 + i / 3, 0);
                uv2[i] = offset;
                weights[i] = new BoneWeight { boneIndex0 = bone, weight0 = 1 };
                indices[i] = i;
            }
            // The extra triangles contribute bounds around the avatar's viewpoint and emit no pixels.
            for (int i = carrierVertices; i < vertices.Length; i++)
            {
                vertices[i] = BoundsCorner(boundsCorners[i - carrierVertices]);
                uv[i] = new Vector2(6, 0);
                weights[i] = new BoneWeight { boneIndex0 = 0, weight0 = 1 };
                indices[i] = i;
            }
            return new Mesh
            {
                name = "Survey carriers (origin, A, B)",
                vertices = vertices,
                uv = uv,
                uv2 = uv2,
                boneWeights = weights,
                bindposes = new[] { Matrix4x4.identity, Matrix4x4.identity, Matrix4x4.identity },
                triangles = indices,
                bounds = RendererBounds
            };
        }

        private static Vector3 BoundsCorner(int corner)
        {
            Vector3 min = RendererBounds.min;
            Vector3 max = RendererBounds.max;
            return new Vector3((corner & 1) == 0 ? min.x : max.x,
                (corner & 2) == 0 ? min.y : max.y, (corner & 4) == 0 ? min.z : max.z);
        }

        private static MeshRenderer AddHudRenderer(Transform root, Texture2D atlas)
        {
            int[] corners = { 0, 5, 2, 7, 4, 1, 6, 3 };
            var vertices = new Vector3[corners.Length];
            var uv = new Vector2[corners.Length];
            var kinds = new Vector2[corners.Length];
            for (int i = 0; i < corners.Length; i++)
            {
                vertices[i] = BoundsCorner(corners[i]);
                uv[i] = new Vector2(i & 1, (i >> 1) & 1);
                kinds[i] = new Vector2(i / 4, 0);
            }

            var mesh = new Mesh
            {
                name = "First-person HUD proxy",
                vertices = vertices,
                uv = uv,
                uv2 = kinds,
                triangles = new[] { 0, 1, 2, 2, 1, 3, 4, 5, 6, 6, 5, 7 },
                bounds = RendererBounds
            };
            AssetDatabase.CreateAsset(mesh, Art + "/SurveyHUDProxy.asset");
            var shader = AssetDatabase.LoadAssetAtPath<Shader>(Product + "/Shaders/SurveyorHUD.shader");
            var material = new Material(shader) { enableInstancing = true };
            material.SetTexture("_Atlas", atlas);
            AssetDatabase.CreateAsset(material, Art + "/SurveyHUD.mat");

            var hud = Child(HudPath, root).gameObject;
            hud.AddComponent<MeshFilter>().sharedMesh = mesh;
            var renderer = hud.AddComponent<MeshRenderer>();
            renderer.sharedMaterial = material;
            renderer.enabled = false;
            renderer.shadowCastingMode = ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            renderer.lightProbeUsage = LightProbeUsage.Off;
            renderer.reflectionProbeUsage = ReflectionProbeUsage.Off;
            renderer.allowOcclusionWhenDynamic = false;
            return renderer;
        }

        private static void WrapSurveyMenu(VRCExpressionsMenu root)
        {
            var submenu = ScriptableObject.CreateInstance<VRCExpressionsMenu>();
            submenu.name = "Survey Controls";
            submenu.controls.AddRange(root.controls);
            AssetDatabase.AddObjectToAsset(submenu, root);
            root.controls.Clear();
            root.controls.Add(new VRCExpressionsMenu.Control
            {
                name = "测绘",
                type = VRCExpressionsMenu.Control.ControlType.SubMenu,
                subMenu = submenu
            });
            EditorUtility.SetDirty(root);
        }

        private static void AddHudPositionControls(AnimatorController controller, ModularAvatarParameters parameters,
            VRCExpressionsMenu menu)
        {
            string[] axes = { "X", "Y" };
            var menuParameters = new VRCExpressionsMenu.Control.Parameter[axes.Length];
            for (int index = 0; index < axes.Length; index++)
            {
                string axis = axes[index];
                string parameter = "SP/HUD " + axis;
                controller.AddParameter(parameter, AnimatorControllerParameterType.Float);
                parameters.parameters.Add(new ParameterConfig
                {
                    nameOrPrefix = parameter,
                    syncType = ParameterSyncType.Float,
                    localOnly = true,
                    saved = true,
                    hasExplicitDefaultValue = true
                });
                menuParameters[index] = new VRCExpressionsMenu.Control.Parameter { name = parameter };

                var tree = new BlendTree
                {
                    name = "HUD " + axis + " offset",
                    blendType = BlendTreeType.Simple1D,
                    blendParameter = parameter,
                    useAutomaticThresholds = false
                };
                AssetDatabase.AddObjectToAsset(tree, controller);
                foreach (int endpoint in new[] { -1, 1 })
                {
                    var clip = Clip("HUD " + axis + (endpoint < 0 ? " min" : " max"));
                    SetMaterialCurve(clip, "_SP_Hud" + axis, Constant(endpoint), hud: true);
                    tree.AddChild(clip, endpoint);
                }
                var machine = AddWeightedLayer(controller, "SP / HUD " + axis);
                machine.defaultState = State(machine, "Adjust", tree);
            }

            menu.controls.Insert(1, new VRCExpressionsMenu.Control
            {
                name = "HUD 位置",
                type = VRCExpressionsMenu.Control.ControlType.TwoAxisPuppet,
                subParameters = menuParameters
            });

            controller.AddParameter("VRMode", AnimatorControllerParameterType.Int);
            var mode = AddWeightedLayer(controller, "SP / View mode");
            var desktop = Clip("HUD desktop mode");
            var vr = Clip("HUD VR mode");
            SetMaterialCurve(desktop, "_SP_VR", Constant(0), hud: true);
            SetMaterialCurve(vr, "_SP_VR", Constant(1), hud: true);
            SurveyorAreaAssets.SetViewMode(desktop, false);
            SurveyorAreaAssets.SetViewMode(vr, true);
            var desktopState = State(mode, "Desktop", desktop);
            var vrState = State(mode, "VR", vr);
            mode.defaultState = desktopState;
            Transition(desktopState, vrState).AddCondition(AnimatorConditionMode.Equals, 1, "VRMode");
            Transition(vrState, desktopState).AddCondition(AnimatorConditionMode.NotEqual, 1, "VRMode");
            EditorUtility.SetDirty(menu);
            EditorUtility.SetDirty(controller);
        }

        private static AnimatorStateMachine AddWeightedLayer(AnimatorController controller, string name)
        {
            int index = controller.layers.Length;
            controller.AddLayer(name);
            var layer = controller.layers[index];
            layer.defaultWeight = 1;
            ReplaceLayer(controller, index, layer);
            return layer.stateMachine;
        }

        private static Transform CreateMeasurementFrame(Transform root)
        {
            Transform frame = Child(FramePath, root);
            // Keep the renderer and anchors in the same basis during a turn while the origin follows the avatar.
            var rotation = frame.gameObject.AddComponent<VRCRotationConstraint>();
            rotation.AffectsRotationX = rotation.AffectsRotationY = rotation.AffectsRotationZ = true;
            rotation.IsActive = true;
            rotation.Locked = true;
            rotation.GlobalWeight = 1;
            rotation.SolveInLocalSpace = false;
            rotation.FreezeToWorld = true;
            rotation.RebakeOffsetsWhenUnfrozen = false;
            return frame;
        }

        internal static Transform CreateAnchor(string name, Transform frame, Transform origin)
        {
            Transform anchor = Child(name, frame);
            var constraint = anchor.gameObject.AddComponent<VRCPositionConstraint>();
            constraint.Sources.Add(new VRCConstraintSource { SourceTransform = origin, Weight = 1 });
            constraint.AffectsPositionX = constraint.AffectsPositionY = constraint.AffectsPositionZ = true;
            constraint.PositionAtRest = Vector3.zero;
            constraint.PositionOffset = Vector3.zero;
            constraint.IsActive = true;
            constraint.Locked = true;
            constraint.GlobalWeight = 1;
            constraint.SolveInLocalSpace = false;
            constraint.FreezeToWorld = false;
            constraint.RebakeOffsetsWhenUnfrozen = false;
            return anchor;
        }

        private static AnimatorController CreateController()
        {
            var controller = AnimatorController.CreateAnimatorControllerAtPath(Fx + "/SurveyorsFX.controller");
            controller.AddParameter("IsLocal", AnimatorControllerParameterType.Bool);
            controller.AddParameter("VelocityMagnitude", AnimatorControllerParameterType.Float);
            foreach (string name in new[] { "SP/HUD", "SP/A", "SP/B" })
                controller.AddParameter(name, AnimatorControllerParameterType.Bool);

            // The clock runs even while the HUD is hidden. The curve spans 90 days at 1 second/second.
            const float clockEnd = 90 * 24 * 60 * 60;
            var clockClip = Clip("Session clock");
            SetMaterialCurve(clockClip, "_SP_Session", AnimationCurve.Linear(0, 0, clockEnd, clockEnd), hud: true);
            var baseLayer = controller.layers[0];
            baseLayer.name = "SP / Session";
            controller.layers = new[] { baseLayer };
            State(baseLayer.stateMachine, "Elapsed time", clockClip);

            controller.AddLayer("SP / Speed");
            var speedLayer = controller.layers[1];
            speedLayer.defaultWeight = 1;
            ReplaceLayer(controller, 1, speedLayer);
            const float speedCeiling = 10000;
            var stopped = Clip("Speed 0");
            var ceiling = Clip("Speed ceiling");
            SetMaterialCurve(stopped, "_SP_Speed", Constant(0), hud: true);
            SetMaterialCurve(ceiling, "_SP_Speed", Constant(speedCeiling), hud: true);
            var speedTree = new BlendTree
            {
                name = "VelocityMagnitude in m/s",
                blendType = BlendTreeType.Simple1D,
                blendParameter = "VelocityMagnitude",
                useAutomaticThresholds = false
            };
            AssetDatabase.AddObjectToAsset(speedTree, controller);
            speedTree.AddChild(stopped, 0);
            speedTree.AddChild(ceiling, speedCeiling);
            State(speedLayer.stateMachine, "Sample speed", speedTree);

            AddToggle(controller, "HUD", null, null);
            AddToggle(controller, "A", "_SP_A", "Point A");
            AddToggle(controller, "B", "_SP_B", "Point B");
            EditorUtility.SetDirty(controller);
            return controller;
        }

        private static void AddToggle(AnimatorController controller, string name, string property, string anchor)
        {
            int index = controller.layers.Length;
            controller.AddLayer("SP / " + name);
            var layer = controller.layers[index];
            layer.defaultWeight = 1;
            ReplaceLayer(controller, index, layer);
            var off = Clip(name + " off");
            var on = Clip(name + " on");
            if (anchor == null)
            {
                var enabled = EditorCurveBinding.FloatCurve(HudPath, typeof(MeshRenderer), "m_Enabled");
                AnimationUtility.SetEditorCurve(off, enabled, Constant(0));
                AnimationUtility.SetEditorCurve(on, enabled, Constant(1));
            }
            else
            {
                SetMaterialCurve(off, property, Constant(0));
                SetMaterialCurve(on, property, Constant(1));
                var freeze = EditorCurveBinding.FloatCurve(FramePath + "/" + anchor, typeof(VRCPositionConstraint), "FreezeToWorld");
                AnimationUtility.SetEditorCurve(off, freeze, Constant(0));
                AnimationUtility.SetEditorCurve(on, freeze, Constant(1));
            }
            var offState = State(layer.stateMachine, "Off", off);
            var onState = State(layer.stateMachine, "Local on", on);
            layer.stateMachine.defaultState = offState;
            string parameter = "SP/" + name;
            var enable = Transition(offState, onState);
            enable.AddCondition(AnimatorConditionMode.If, 0, "IsLocal");
            enable.AddCondition(AnimatorConditionMode.If, 0, parameter);
            Transition(onState, offState).AddCondition(AnimatorConditionMode.IfNot, 0, parameter);
            Transition(onState, offState).AddCondition(AnimatorConditionMode.IfNot, 0, "IsLocal");
        }

        private static AnimatorStateTransition Transition(AnimatorState from, AnimatorState to)
        {
            var transition = from.AddTransition(to);
            transition.hasExitTime = false;
            transition.hasFixedDuration = true;
            transition.duration = 0;
            return transition;
        }

        private static AnimatorState State(AnimatorStateMachine machine, string name, Motion motion)
        {
            var state = machine.AddState(name);
            state.motion = motion;
            state.writeDefaultValues = false;
            return state;
        }

        private static void ReplaceLayer(AnimatorController controller, int index, AnimatorControllerLayer layer)
        {
            var layers = controller.layers;
            layers[index] = layer;
            controller.layers = layers;
        }

        private static AnimationCurve Constant(float value) => AnimationCurve.Constant(0, 1f / 60, value);

        private static AnimationClip Clip(string name)
        {
            var clip = new AnimationClip { name = name, frameRate = 60 };
            AssetDatabase.CreateAsset(clip, Fx + "/" + name + ".anim");
            return clip;
        }

        private static void SetMaterialCurve(AnimationClip clip, string property, AnimationCurve curve, bool hud = false)
        {
            var binding = EditorCurveBinding.FloatCurve(hud ? HudPath : OverlayPath,
                hud ? typeof(MeshRenderer) : typeof(SkinnedMeshRenderer), "material." + property);
            AnimationUtility.SetEditorCurve(clip, binding, curve);
        }

        private static Transform Child(string name, Transform parent)
        {
            var child = new GameObject(name).transform;
            child.SetParent(parent, false);
            return child;
        }

        public static void CreateAcceptanceScene()
        {
            if (File.Exists(ScenePath)) throw new InvalidOperationException("The acceptance scene already exists.");
            var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
            var avatar = new GameObject("Unwired Avatar");
            avatar.AddComponent<Animator>().cullingMode = AnimatorCullingMode.AlwaysAnimate;
            var descriptor = avatar.AddComponent<VRCAvatarDescriptor>();
            descriptor.ViewPosition = new Vector3(0, 1.65f, 0.08f);
            PrefabUtility.InstantiatePrefab(AssetDatabase.LoadAssetAtPath<GameObject>(PrefabPath), avatar.transform);

            var view = new GameObject("Acceptance Camera");
            var camera = view.AddComponent<Camera>();
            camera.tag = "MainCamera";
            camera.clearFlags = CameraClearFlags.SolidColor;
            camera.backgroundColor = new Color(0.075f, 0.118f, 0.18f);
            camera.nearClipPlane = 0.035f;
            camera.farClipPlane = 180;
            camera.fieldOfView = 48;
            view.transform.SetPositionAndRotation(new Vector3(12, 2.5f, -26), Quaternion.Euler(-8, -22, 0));

            var preview = view.AddComponent<SurveyorPreview>();
            preview.target = descriptor;
            preview.view = camera;
            var light = new GameObject("Key Light").AddComponent<Light>();
            light.type = LightType.Directional;
            light.transform.rotation = Quaternion.Euler(38, -28, 0);
            light.color = new Color(0.82f, 0.9f, 1);
            light.intensity = 1.15f;
            RenderSettings.ambientMode = AmbientMode.Flat;
            RenderSettings.ambientLight = new Color(0.42f, 0.49f, 0.58f);

            var lab = new GameObject("Survey Range").transform;
            var floor = PreviewMaterial("Floor", new Color(0.115f, 0.16f, 0.19f));
            var grid = PreviewMaterial("Grid", new Color(0.21f, 0.32f, 0.35f));
            var concrete = PreviewMaterial("Wall", new Color(0.20f, 0.35f, 0.37f));
            var cap = PreviewMaterial("Wall Cap", new Color(0.43f, 0.57f, 0.55f));
            var post = PreviewMaterial("Range Posts", new Color(0.29f, 0.42f, 0.52f));
            Cube("Range floor", lab, new Vector3(1, -0.3f, 11), new Vector3(46, 0.55f, 76), floor);
            for (int line = -9; line <= 9; line++)
            {
                Cube("X grid", lab, new Vector3(line * 2, -0.018f, 10), new Vector3(0.018f, 0.01f, 70), grid);
                Cube("Z grid", lab, new Vector3(1, -0.018f, line * 3 + 9), new Vector3(44, 0.01f, 0.018f), grid);
            }
            Cube("Occlusion wall", lab, new Vector3(1.6f, 3.3f, -2.4f), new Vector3(8.4f, 6.6f, 0.55f), concrete);
            Cube("Wall top", lab, new Vector3(1.6f, 6.6f, -2.4f), new Vector3(8.55f, 0.12f, 0.75f), cap);
            for (int panel = -2; panel <= 2; panel++)
                Cube("Wall joint", lab, new Vector3(1.6f + panel * 1.45f, 3.25f, -2.695f),
                    new Vector3(0.028f, 6.4f, 0.03f), grid);
            for (int section = 0; section < 7; section++)
            {
                Cube("Left range post", lab, new Vector3(-9, 1.1f, section * 4.5f), new Vector3(0.45f, 2.2f, 0.45f), post);
                Cube("Right range post", lab, new Vector3(11.5f, 1.45f, section * 4.5f),
                    new Vector3(0.42f, 2.9f, 0.42f), post);
            }
            EditorSceneManager.SaveScene(scene, ScenePath);
            AssetDatabase.SaveAssets();
        }

        private static Material PreviewMaterial(string name, Color color)
        {
            string folder = "Assets/SurveyorsParadiseQA/Range";
            if (!AssetDatabase.IsValidFolder(folder)) AssetDatabase.CreateFolder("Assets/SurveyorsParadiseQA", "Range");
            var material = new Material(Shader.Find("Standard")) { color = color };
            material.SetFloat("_Glossiness", 0.16f);
            AssetDatabase.CreateAsset(material, folder + "/" + name + ".mat");
            return material;
        }

        private static void Cube(string name, Transform parent, Vector3 position, Vector3 size, Material material)
        {
            var item = GameObject.CreatePrimitive(PrimitiveType.Cube);
            UnityEngine.Object.DestroyImmediate(item.GetComponent<Collider>());
            item.name = name;
            item.transform.SetParent(parent);
            item.transform.SetPositionAndRotation(position, Quaternion.identity);
            item.transform.localScale = size;
            item.GetComponent<MeshRenderer>().sharedMaterial = material;
        }
    }
}
