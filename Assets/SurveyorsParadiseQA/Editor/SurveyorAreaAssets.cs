using System;
using System.Collections.Generic;
using System.Linq;
using nadena.dev.modular_avatar.core;
using UnityEditor;
using UnityEditor.Animations;
using UnityEngine;
using UnityEngine.Rendering;
using VRC.SDK3.Dynamics.Constraint.Components;
using VRC.SDK3.Avatars.ScriptableObjects;

namespace SurveyorsParadiseQA
{
    public static class SurveyorAreaAssets
    {
        private const string Folder = SurveyorAssets.Product + "/Area";
        private const string AreaPath = "Measurement Frame/Area Survey";
        private const string LayerName = "Area Survey";
        private const int Capacity = 8;
        private const int AreaStateWidth = 5 + 28 + 96 + 48; // See the cell layout in SurveyorAreaData.cginc.
        private static readonly Bounds ProxyBounds = new Bounds(Vector3.up, Vector3.one * 4);
        private static readonly string[] Commands = { "Record", "Undo", "Close", "Continue", "Clear" };
        private static readonly string[] Buttons = { "记录点", "撤销末点", "闭合", "继续采点", "清空" };

        internal static void SetViewMode(AnimationClip clip, bool vr)
        {
            Curve<SkinnedMeshRenderer>(clip, "Coordinate Capture", "material._AreaVR", vr ? 1 : 0);
        }

        public static void InstallOnPrefab()
        {
            using (var contents = new PrefabUtility.EditPrefabContentsScope(SurveyorAssets.PrefabPath))
                Install(contents.prefabContentsRoot);
            AssetDatabase.SaveAssets();
        }

        public static void Install(GameObject root)
        {
            var controller = (AnimatorController)root.GetComponent<ModularAvatarMergeAnimator>().animator;
            if (root.transform.Find(AreaPath) != null || controller.layers.Any(layer => layer.name == LayerName))
                throw new InvalidOperationException("Area Survey is already installed.");
            if (!AssetDatabase.IsValidFolder(Folder)) AssetDatabase.CreateFolder(SurveyorAssets.Product, "Area");

            var frame = root.transform.Find("Measurement Frame");
            var area = Child("Area Survey", frame);
            var bones = new Transform[Capacity + 1];
            bones[0] = frame;
            for (int i = 0; i < Capacity; i++)
                bones[i + 1] = SurveyorAssets.CreateAnchor("P" + (i + 1), area, root.transform);

            var coordinates = Asset(new RenderTexture(16, 1, 0, RenderTextureFormat.ARGBFloat, RenderTextureReadWrite.Linear)
            {
                name = "Area coordinates", filterMode = FilterMode.Point, wrapMode = TextureWrapMode.Clamp
            }, "Coordinates.renderTexture");
            var update = CreateMaterial("Update");
            update.SetTexture("_AreaData", coordinates);
            var state = Asset(new CustomRenderTexture(AreaStateWidth, 1, RenderTextureFormat.ARGBFloat, RenderTextureReadWrite.Linear)
            {
                name = "Area state",
                filterMode = FilterMode.Point,
                wrapMode = TextureWrapMode.Clamp,
                material = update,
                initializationColor = Color.clear,
                initializationMode = CustomRenderTextureUpdateMode.OnLoad,
                updateMode = CustomRenderTextureUpdateMode.Realtime,
                doubleBuffered = true
            }, "State.renderTexture");
            var overlay = CreateMaterial("Overlay");
            overlay.enableInstancing = true;
            overlay.SetTexture("_Atlas", AssetDatabase.LoadAssetAtPath<Texture2D>(SurveyorAssets.GlyphAtlasPath));
            overlay.SetTexture("_AreaData", coordinates);
            overlay.SetTexture("_AreaState", state);
            EditorUtility.SetDirty(update);
            EditorUtility.SetDirty(overlay);

            var capture = Child("Coordinate Capture", area).gameObject.AddComponent<SkinnedMeshRenderer>();
            capture.sharedMesh = Asset(ProxyMesh("Area coordinate proxy", 16, true), "Coordinate Proxy.asset");
            capture.sharedMaterial = CreateMaterial("Capture", "Coordinate Capture");
            capture.rootBone = frame;
            capture.bones = bones;
            capture.localBounds = ProxyBounds;
            capture.quality = SkinQuality.Bone1;
            capture.updateWhenOffscreen = true;
            capture.skinnedMotionVectors = false;
            ConfigureRenderer(capture);

            var display = Child("Area Overlay", area).gameObject;
            display.AddComponent<MeshFilter>().sharedMesh = Asset(ProxyMesh("Area display proxy", 20, false), "Display Proxy.asset");
            var displayRenderer = display.AddComponent<MeshRenderer>();
            displayRenderer.sharedMaterial = overlay;
            displayRenderer.enabled = false;
            ConfigureRenderer(displayRenderer);

            var camera = Child("Data Camera", area).gameObject.AddComponent<Camera>();
            camera.transform.localPosition = new Vector3(0, 1, -0.2f);
            camera.enabled = false;
            camera.clearFlags = CameraClearFlags.SolidColor;
            camera.backgroundColor = Color.clear;
            camera.cullingMask = (1 << 10) | 1;
            camera.stereoTargetEye = StereoTargetEyeMask.None;
            camera.orthographic = true;
            camera.orthographicSize = 0.08f;
            camera.nearClipPlane = 0.0371f;
            camera.farClipPlane = 0.3617f;
            camera.depth = -100;
            camera.allowMSAA = false;
            camera.allowHDR = true;
            camera.useOcclusionCulling = false;
            camera.targetTexture = coordinates;

            AddControls(root, controller);
            BuildController(controller);
            AssetDatabase.SaveAssets();
        }

        private static Transform Child(string name, Transform parent)
        {
            var child = new GameObject(name).transform;
            child.SetParent(parent, false);
            return child;
        }

        private static T Asset<T>(T asset, string name) where T : UnityEngine.Object
        {
            AssetDatabase.CreateAsset(asset, Folder + "/" + name);
            return asset;
        }

        private static Material CreateMaterial(string name, string shaderName = null)
        {
            var shader = Shader.Find("Surveyors Paradise/Area " + (shaderName ?? name));
            if (shader == null) throw new InvalidOperationException("Missing Area shader for " + name);
            return Asset(new Material(shader), name + ".mat");
        }

        private static void ConfigureRenderer(Renderer renderer)
        {
            renderer.shadowCastingMode = ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            renderer.lightProbeUsage = LightProbeUsage.Off;
            renderer.reflectionProbeUsage = ReflectionProbeUsage.Off;
            renderer.allowOcclusionWhenDynamic = false;
        }

        private static Mesh ProxyMesh(string name, int roles, bool capture)
        {
            var vertices = new Vector3[roles * 3 + 6];
            var uv = new Vector2[vertices.Length];
            var uv2 = new Vector2[vertices.Length];
            var weights = new BoneWeight[vertices.Length];
            var offsets = new[] { new Vector2(-0.125f, -0.125f), new Vector2(0.125f, -0.125f), new Vector2(0, 0.125f) };
            for (int i = 0; i < vertices.Length; i++)
            {
                int role = i / 3;
                if (role < roles)
                {
                    Vector2 offset = offsets[i % 3];
                    vertices[i] = new Vector3(offset.x, 0, offset.y);
                    uv2[i] = offset;
                }
                else
                {
                    // Two non-rendering triangles preserve proxy bounds when an optimizer recalculates them.
                    int corner = new[] { 0, 1, 3, 4, 6, 7 }[i - roles * 3];
                    Vector3 min = ProxyBounds.min, max = ProxyBounds.max;
                    vertices[i] = new Vector3((corner & 1) == 0 ? min.x : max.x,
                        (corner & 2) == 0 ? min.y : max.y, (corner & 4) == 0 ? min.z : max.z);
                }
                uv[i] = new Vector2(role + (capture ? 0 : 1), 0);
                weights[i] = new BoneWeight { boneIndex0 = role < Capacity ? role + 1 : 0, weight0 = 1 };
            }
            var mesh = new Mesh { name = name, vertices = vertices, uv = uv, uv2 = uv2 };
            if (capture)
            {
                mesh.boneWeights = weights;
                mesh.bindposes = Enumerable.Repeat(Matrix4x4.identity, Capacity + 1).ToArray();
            }
            mesh.triangles = Enumerable.Range(0, vertices.Length).ToArray();
            mesh.bounds = ProxyBounds;
            return mesh;
        }

        private static string Parameter(int command) => "SP/Area " + Commands[command];

        private static void AddControls(GameObject root, AnimatorController controller)
        {
            var menu = root.GetComponent<ModularAvatarMenuInstaller>().menuToAppend;
            var survey = menu.controls.Single().subMenu;
            var old = survey.controls.ToArray();
            survey.controls.Clear();
            var hud = AddSubMenu(menu, survey, "HUD");
            var ab = AddSubMenu(menu, survey, "A/B 两点");
            var area = AddSubMenu(menu, survey, "面积");
            foreach (var control in old)
            {
                if (control.name == "HUD") control.name = "显示 HUD";
                (control.name == "A" || control.name == "B" ? ab : hud).controls.Add(control);
            }
            var parameters = root.GetComponent<ModularAvatarParameters>();
            for (int i = 0; i < Commands.Length; i++)
            {
                string parameter = Parameter(i);
                controller.AddParameter(parameter, AnimatorControllerParameterType.Bool);
                parameters.parameters.Add(new ParameterConfig
                {
                    nameOrPrefix = parameter, syncType = ParameterSyncType.Bool, localOnly = true,
                    saved = false, hasExplicitDefaultValue = true, defaultValue = 0
                });
                area.controls.Add(new VRCExpressionsMenu.Control
                {
                    name = Buttons[i], type = VRCExpressionsMenu.Control.ControlType.Button,
                    parameter = new VRCExpressionsMenu.Control.Parameter { name = parameter }, value = 1
                });
            }
            foreach (var asset in new[] { menu, survey, hud, ab, area }) EditorUtility.SetDirty(asset);
        }

        private static VRCExpressionsMenu AddSubMenu(VRCExpressionsMenu asset, VRCExpressionsMenu parent, string name)
        {
            var menu = ScriptableObject.CreateInstance<VRCExpressionsMenu>();
            menu.name = name;
            AssetDatabase.AddObjectToAsset(menu, asset);
            parent.controls.Add(new VRCExpressionsMenu.Control
            {
                name = name, type = VRCExpressionsMenu.Control.ControlType.SubMenu, subMenu = menu
            });
            return menu;
        }

        private static void BuildController(AnimatorController controller)
        {
            controller.AddLayer(LayerName);
            var layers = controller.layers;
            var layer = layers[layers.Length - 1];
            layer.defaultWeight = 1;
            layer.iKPass = false;
            controller.layers = layers;
            var machine = layer.stateMachine;
            var edit = new AnimatorState[Capacity + 1];
            var closed = new AnimatorState[Capacity + 1];
            for (int n = 0; n <= Capacity; n++)
            {
                edit[n] = State(machine, "Record " + n, Clip("Record " + n, n, false));
                if (n >= 3) closed[n] = State(machine, "Closed " + n, Clip("Closed " + n, n, true));
            }
            var needPoints = new AnimationClip[3];
            for (int n = 0; n < needPoints.Length; n++) needPoints[n] = Clip("Need points " + n, n, false, 1);
            var limit = Clip("Point limit", Capacity, false, 5);
            var resetCapture = Clip("Reset capture", 0, false, keepCapture: true);
            machine.defaultState = edit[0];
            var reset = machine.AddAnyStateTransition(edit[0]);
            ConfigureTransition(reset);
            reset.canTransitionToSelf = false;
            reset.AddCondition(AnimatorConditionMode.IfNot, 0, "IsLocal");
            for (int n = 0; n <= Capacity; n++)
            {
                if (n < Capacity) OnButton(machine, edit[n], edit[n + 1], 0);
                else OnButton(machine, edit[n], edit[n], 0, limit);
                if (n > 0) OnButton(machine, edit[n], edit[n - 1], 1, n == 1 ? resetCapture : null);
                if (n < 3) OnButton(machine, edit[n], edit[n], 2, needPoints[n]);
                else
                {
                    OnButton(machine, edit[n], closed[n], 2);
                    OnButton(machine, closed[n], edit[n], 3);
                    OnButton(machine, closed[n], edit[0], 4, resetCapture);
                }
                if (n > 0) OnButton(machine, edit[n], edit[0], 4, resetCapture);
            }
            EditorUtility.SetDirty(controller);
        }

        private static AnimatorState State(AnimatorStateMachine machine, string name, Motion clip)
        {
            var state = machine.AddState(name);
            state.motion = clip;
            state.writeDefaultValues = false;
            return state;
        }

        private static void ConfigureTransition(AnimatorStateTransition transition)
        {
            transition.hasExitTime = false;
            transition.hasFixedDuration = true;
            transition.duration = 0;
            transition.interruptionSource = TransitionInterruptionSource.None;
        }

        private static void OnButton(AnimatorStateMachine machine, AnimatorState from, AnimatorState to,
            int command, Motion overrideMotion = null)
        {
            var held = State(machine, from.name + " – release " + Commands[command], overrideMotion ?? to.motion);
            var press = from.AddTransition(held);
            ConfigureTransition(press);
            press.AddCondition(AnimatorConditionMode.If, 0, "IsLocal");
            press.AddCondition(AnimatorConditionMode.If, 0, Parameter(command));
            var release = held.AddTransition(to);
            ConfigureTransition(release);
            release.AddCondition(AnimatorConditionMode.IfNot, 0, Parameter(command));
        }

        private static AnimationClip Clip(string name, int count, bool closed, int hint = 0, bool keepCapture = false)
        {
            var clip = new AnimationClip { name = name, frameRate = 60 };
            float active = count > 0 || hint > 0 ? 1 : 0;
            Curve<Camera>(clip, "Data Camera", "m_Enabled", keepCapture ? 1 : active);
            Curve<MeshRenderer>(clip, "Area Overlay", "m_Enabled", active);
            SetControls<MeshRenderer>(clip, "Area Overlay", count, closed, hint);
            SetControls<SkinnedMeshRenderer>(clip, "Coordinate Capture", count, closed, hint);
            for (int i = 1; i <= Capacity; i++)
                Curve<VRCPositionConstraint>(clip, "P" + i, nameof(VRCPositionConstraint.FreezeToWorld), i <= count ? 1 : 0);
            return Asset(clip, name + ".anim");
        }

        private static void SetControls<T>(AnimationClip clip, string path, int count, bool closed, int hint) where T : Renderer
        {
            Curve<T>(clip, path, "material._AreaCount", count);
            Curve<T>(clip, path, "material._AreaClosed", closed ? 1 : 0);
            Curve<T>(clip, path, "material._AreaHint", hint);
        }

        private static void Curve<T>(AnimationClip clip, string path, string property, float value)
        {
            AnimationUtility.SetEditorCurve(clip, EditorCurveBinding.FloatCurve(AreaPath + "/" + path, typeof(T), property),
                AnimationCurve.Constant(0, 1f / 60, value));
        }
    }
}
