#if UNITY_EDITOR
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEngine;
using VRC.SDK3.Avatars.Components;
using VRC.SDK3.Avatars.ScriptableObjects;
using VRC.SDK3.Dynamics.Constraint.Components;

namespace SurveyorsParadiseQA
{
    // Editor Play Mode fixture. It feeds the merged avatar FX as the VRChat client would.
    public sealed partial class SurveyorPreview : MonoBehaviour
    {
        public const string AutomatedKey = "SurveyorsParadise.RunEditorAcceptance";
        public const string LocaleKey = "SurveyorsParadise.AcceptanceLocale";
        private const string EvidenceFolder = "Deliverables/EditorAcceptance";
        private const string StatusPath = "Library/SurveyorAcceptanceResult.txt";
        public VRCAvatarDescriptor target;
        public Camera view;

        private Animator animator;
        private SkinnedMeshRenderer overlay;
        private MeshRenderer hud;
        private bool automated;
        private string failure;
        private bool running;
        private SurveyorLocaleCatalog.Locale locale;
        private static readonly string[] Controls = { "HUD", "A", "B" };
        private static readonly string[] LocaleCaptures = { "02-desktop", "16-stakeout-first-person", "23-area-pentagram", "24-area-slope" };

        private void Start()
        {
            automated = SessionState.GetBool(AutomatedKey, false);
            SessionState.EraseBool(AutomatedKey);
            try
            {
                string localeTag = SessionState.GetString(LocaleKey, "");
                SessionState.EraseString(LocaleKey);
                if (!string.IsNullOrEmpty(localeTag))
                    locale = SurveyorLocaleCatalog.Load().locales.Single(item => item.tag == localeTag);
                animator = target.GetComponent<Animator>();
                overlay = target.GetComponentsInChildren<SkinnedMeshRenderer>(true).Single(renderer => renderer.name == "Survey Overlay");
                hud = target.GetComponentsInChildren<MeshRenderer>(true).Single(renderer => renderer.name == "Survey HUD");
                var fx = target.baseAnimationLayers.Single(x => x.type == VRCAvatarDescriptor.AnimLayerType.FX);
                Require(fx.animatorController != null, "NDMF did not merge the avatar FX. Enable Apply on Play.");
                animator.runtimeAnimatorController = fx.animatorController;
                animator.cullingMode = AnimatorCullingMode.AlwaysAnimate;
                animator.SetBool("IsLocal", true);
                if (automated)
                {
                    view.eventMask = 0;
                    Application.logMessageReceived += ReceiveError;
                    StartCoroutine(Acceptance());
                }
            }
            catch (Exception error)
            {
                Finish(error.Message);
            }
        }

        private void Update()
        {
            if (automated || animator == null || animator.runtimeAnimatorController == null) return;
            if (Input.GetKeyDown(KeyCode.F3)) Toggle("HUD");
            if (Input.GetKeyDown(KeyCode.A)) Toggle("A");
            if (Input.GetKeyDown(KeyCode.B)) Toggle("B");
            for (int i = 0; i < AreaCommands.Length; i++)
                animator.SetBool("SP/Area " + AreaCommands[i], Input.GetKey(AreaKeys[i]));
            if (Input.GetKeyDown(KeyCode.Alpha1)) target.transform.position = Vector3.zero;
            if (Input.GetKeyDown(KeyCode.Alpha2)) target.transform.position = new Vector3(3, 12, 4);
            if (Input.GetKeyDown(KeyCode.Alpha3)) target.transform.position = new Vector3(-70.660f, 125.862f, -0.214f);
            if (Input.GetMouseButton(1))
            {
                Vector3 angle = view.transform.eulerAngles;
                float pitch = Mathf.DeltaAngle(0, angle.x) - Input.GetAxisRaw("Mouse Y") * 2;
                view.transform.rotation = Quaternion.Euler(Mathf.Clamp(pitch, -89, 89),
                    angle.y + Input.GetAxisRaw("Mouse X") * 2, 0);
            }
            var movement = new Vector3(
                KeyAxis(KeyCode.RightArrow, KeyCode.LeftArrow),
                KeyAxis(KeyCode.PageUp, KeyCode.PageDown),
                KeyAxis(KeyCode.UpArrow, KeyCode.DownArrow));
            Vector3 velocity = Vector3.ClampMagnitude(movement, 1) * 4.2f;
            target.transform.position += velocity * Time.deltaTime;
            animator.SetFloat("VelocityMagnitude", velocity.magnitude);
            SetAreaView(view.transform.position, view.transform.rotation);
        }

        private static int KeyAxis(KeyCode positive, KeyCode negative)
        {
            return (Input.GetKey(positive) ? 1 : 0) - (Input.GetKey(negative) ? 1 : 0);
        }

        private void Toggle(string control)
        {
            string parameter = "SP/" + control;
            animator.SetBool(parameter, !animator.GetBool(parameter));
        }

        private IEnumerator Acceptance()
        {
            running = true;
            using (var steps = Steps())
            {
                while (true)
                {
                    bool more;
                    try
                    {
                        more = steps.MoveNext();
                        if (failure != null) throw new InvalidOperationException(failure);
                    }
                    catch (Exception error)
                    {
                        Finish(error.Message);
                        yield break;
                    }
                    if (!more) break;
                    yield return steps.Current;
                }
            }
            Finish(null);
        }

        private IEnumerator<object> Steps()
        {
            yield return null;
            view.aspect = CaptureWidth / (float)CaptureHeight;
            ValidateInstallation();
            var pointA = overlay.bones[1].GetComponent<VRCPositionConstraint>();
            var pointB = overlay.bones[2].GetComponent<VRCPositionConstraint>();
            var positionA = Vector3.zero;
            var positionB = new Vector3(3, 12, 4);
            Vector3 cameraHome = view.transform.position;
            Quaternion cameraHomeRotation = view.transform.rotation;
            Color32[] baseline = Capture(null);
            animator.SetBool("IsLocal", false);
            foreach (string name in Controls) animator.SetBool("SP/" + name, true);
            yield return null;
            yield return null;
            Require(!pointA.FreezeToWorld && !pointB.FreezeToWorld, "Remote avatar froze a point.");
            Require(!hud.enabled, "Remote Avatar enabled the HUD renderer.");
            Require(baseline.SequenceEqual(Capture(null)), "Remote avatar rendered an overlay.");
            foreach (string name in Controls) animator.SetBool("SP/" + name, false);
            animator.SetBool("IsLocal", true);
            animator.SetBool("SP/A", true);
            yield return null;
            yield return null;
            Require(pointA.FreezeToWorld && !pointB.FreezeToWorld, "A did not lock independently.");
            IsAt(pointA.transform, positionA);
            var singleA = Capture("01-single-A");
            Require(ChangedPixels(singleA, baseline) > 28000, "Starting stakeout should display all three readouts.");
            CheckWorldAxes(singleA, positionA, true, shared: true);
            view.transform.SetPositionAndRotation(positionA + Vector3.up * 1.65f, Quaternion.identity);
            var nearFeet = Capture("16-stakeout-first-person");
            RectInt firstPersonText = HudTextBounds(nearFeet);
            Require(firstPersonText.width > 200 && firstPersonText.yMax < CaptureHeight * 0.47f,
                "First-person stakeout should show the readouts with both points below the camera.");
            Vector3 orbit = new Vector3(4.8f, 3.5f, 6.0f);
            view.transform.position = positionA + orbit;
            view.transform.LookAt(positionA + new Vector3(0.8f, 0.45f, -0.85f));
            var shiftedA = Capture("10-anchor-view-shift");
            CheckWorldAxes(shiftedA, positionA, true, shared: true, requireAllArms: true);
            view.transform.position = positionA + orbit * 2.75f;
            var distantA = Capture("11-anchor-far");
            CheckWorldAxes(distantA, positionA, true, shared: true, requireAllArms: true);
            Require(shiftedA.Count(IsCyan) + shiftedA.Count(IsAmber) > distantA.Count(IsCyan) + distantA.Count(IsAmber) + 100,
                "The spatial anchor did not shrink with distance.");

            // Exercise the offscreen fallback from the wearer's eye, inside the Avatar renderer bounds.
            target.transform.position = positionA + orbit * 2.75f;
            view.transform.position = target.transform.position + Vector3.up * 1.65f;
            view.transform.rotation = Quaternion.LookRotation(orbit, Vector3.up);
            yield return null;
            yield return null;
            Require(HudTextBounds(Capture(null)).width > 200, "Looking away hid the stakeout readouts.");
            view.transform.SetPositionAndRotation(cameraHome, cameraHomeRotation);

            // With only A frozen, walking moves the B endpoint and updates the measurement.
            target.transform.position = positionB;
            yield return null;
            yield return null;
            Require(!pointB.FreezeToWorld, "Live B was accidentally locked.");
            IsAt(pointA.transform, positionA);
            ValidateCarrier(positionA, positionB);
            var liveB = Capture("14-stakeout-live-B");
            CheckWorldAxes(liveB, positionA, true);
            CheckWorldAxes(liveB, positionB, false);
            Require(!ReadoutInkMatches(singleA, liveB), "Walking did not update the live stakeout readouts.");
            animator.SetBool("SP/B", true);
            yield return null;
            yield return null;
            Require(pointB.FreezeToWorld, "B did not lock.");
            IsAt(pointA.transform, positionA);
            IsAt(pointB.transform, positionB);
            ValidateCarrier(positionA, positionB);
            Transform frame = overlay.rootBone;
            Quaternion worldRotation = frame.rotation;
            var surveyOnly = Capture(null);
            foreach (float yaw in new[] { 37f, 68f, 123f, 211f, 305f })
            {
                target.transform.rotation = Quaternion.Euler(0, yaw, 0);
                yield return null;
                yield return null;
                Require((frame.forward - worldRotation * Vector3.forward).sqrMagnitude < 1e-10f &&
                    (frame.up - worldRotation * Vector3.up).sqrMagnitude < 1e-10f,
                    "The measurement frame rotated with the avatar at yaw " + yaw);
                IsAt(frame, target.transform.position);
                ValidateCarrier(positionA, positionB);
                Require(ReadoutInkMatches(surveyOnly, Capture(null)),
                    "Coordinate or measurement glyph pixels changed at yaw " + yaw);
            }
            target.transform.rotation = Quaternion.identity;
            target.transform.position = positionB + new Vector3(0.75f, 0, -0.5f);
            yield return null;
            yield return null;
            ValidateCarrier(positionA, positionB);
            Require(ReadoutInkMatches(surveyOnly, Capture(null)), "Walking changed the fully locked measurement.");
            target.transform.position = positionB;
            yield return null;
            yield return null;
            Require(ChangedPixels(surveyOnly, baseline) > 28000,
                "The A, B, and midpoint panels were not all visible.");
            CheckWorldAxes(surveyOnly, positionA, true);
            CheckWorldAxes(surveyOnly, positionB, false);
            Vector2 pixelA = CapturePixel(positionA);
            Vector2 pixelB = CapturePixel(positionB);
            Vector2 line = (pixelB - pixelA).normalized * 22;
            Require(HasPixel(surveyOnly, pixelA + line, IsCyan) && HasPixel(surveyOnly, pixelB - line, IsAmber),
                "The survey segment did not reach both projected anchor crosses.");
            yield return new WaitForSecondsRealtime(1.15f);
            animator.SetFloat("VelocityMagnitude", 4.2f);
            animator.SetBool("SP/HUD", true);
            yield return null;
            yield return null;
            var desktop = Capture("02-desktop");
            Require(hud.enabled, "The local HUD toggle did not enable the rigid renderer.");
            Require(AxisPixels(desktop, 0) > 8 && AxisPixels(desktop, 1) > 8 && AxisPixels(desktop, 2) > 8,
                "An RGB axis was missing from the center crop.");
            view.transform.position = target.transform.position + Vector3.up * 1.65f;
            view.transform.rotation = Quaternion.Euler(-24, 31, 0);
            overlay.enabled = false;
            var turned = Capture("03-look-up");
            Require(AxisPixels(turned, 0) > 8 && AxisPixels(turned, 1) > 8 && AxisPixels(turned, 2) > 8,
                "First-person axes required the world marker renderer.");
            Require(CenterChanged(desktop, turned) > 100, "The center axes did not follow yaw and pitch.");
            view.transform.rotation = Quaternion.Euler(22, -19, 0);
            var lowered = Capture(null);
            Require(CenterChanged(turned, lowered) > 100, "The center axes did not follow downward pitch.");
            view.transform.rotation = Quaternion.Euler(-24, 31, 0);
            animator.SetInteger("VRMode", 1);
            yield return null;
            yield return null;
            var leftProjection = Matrix4x4.Perspective(90, 1.15f, view.nearClipPlane, view.farClipPlane);
            leftProjection[0, 2] = 0.22f;
            leftProjection[1, 2] = -0.12f;
            view.projectionMatrix = leftProjection;
            var vrDefault = Capture("12-vr-hud-default");
            RectInt defaultText = HudTextBounds(vrDefault);
            Require(defaultText.width > 80 && defaultText.xMin > 90 && defaultText.yMin > 90,
                "VR HUD did not start inside the eye viewport.");
            Require(AxisPixels(vrDefault, 0) + AxisPixels(vrDefault, 1) + AxisPixels(vrDefault, 2) == 0,
                "VR rendered the Desktop-only XYZ sight.");
            animator.SetFloat("SP/HUD X", 1);
            yield return null;
            yield return null;
            RectInt rightText = HudTextBounds(Capture(null));
            Require(rightText.xMin > defaultText.xMin + 90 && Mathf.Abs(rightText.yMin - defaultText.yMin) < 2,
                "The horizontal HUD adjustment did not move independently.");
            animator.SetFloat("SP/HUD Y", -1);
            yield return null;
            yield return null;
            var moved = Capture("13-vr-hud-adjusted");
            RectInt downText = HudTextBounds(moved);
            Require(downText.yMin < rightText.yMin - 110 && Mathf.Abs(downText.xMin - rightText.xMin) < 2,
                "The vertical HUD adjustment did not move independently.");
            var rightProjection = leftProjection;
            rightProjection[0, 2] = -0.22f;
            view.projectionMatrix = rightProjection;
            RectInt otherEye = HudTextBounds(Capture(null));
            Require(otherEye.width > 80 && otherEye.xMin > 90 && otherEye.xMax < CaptureWidth - 90 &&
                otherEye.yMin > 90 && otherEye.yMax < CaptureHeight - 90,
                "Moved VR text clipped in the opposing asymmetric projection.");
            view.ResetProjectionMatrix();
            animator.SetInteger("VRMode", 0);
            animator.SetFloat("SP/HUD X", 0);
            animator.SetFloat("SP/HUD Y", 0);
            overlay.enabled = true;
            view.transform.SetPositionAndRotation(cameraHome, cameraHomeRotation);

            animator.SetBool("SP/HUD", false);
            animator.SetBool("SP/A", false);
            yield return null;
            yield return null;
            Require(!pointA.FreezeToWorld && pointB.FreezeToWorld, "Clearing A released the wrong point.");
            IsAt(pointA.transform, positionB);
            target.transform.position = positionA;
            yield return null;
            yield return null;
            ValidateCarrier(positionA, positionB);
            var liveA = Capture("15-stakeout-live-A");
            Require(ChangedPixels(liveA, baseline) > 28000, "A live and B locked should show all three readouts.");
            CheckWorldAxes(liveA, positionA, true);
            CheckWorldAxes(liveA, positionB, false);

            target.transform.position = positionB;
            animator.SetBool("SP/A", true);
            yield return null;
            yield return null;
            IsAt(pointA.transform, positionB);
            var coincident = Capture("04-coincident");
            CheckWorldAxes(coincident, positionB, true, shared: true);
            animator.SetBool("SP/A", false);
            yield return null;
            yield return null;
            target.transform.position = new Vector3(3, 0, 4);
            animator.SetBool("SP/A", true);
            yield return null;
            yield return null;
            IsAt(pointA.transform, new Vector3(3, 0, 4));
            IsAt(pointB.transform, positionB);
            Capture("05-vertical");

            animator.SetBool("SP/A", false);
            animator.SetBool("SP/B", false);
            animator.SetFloat("VelocityMagnitude", 0);
            animator.SetBool("SP/HUD", true);
            target.transform.position = new Vector3(-70.660f, 125.862f, -0.214f);
            view.transform.rotation = Quaternion.Euler(-3.7f, 225, 0);
            // Stay in first-person relative to the translated root.
            view.transform.position = target.transform.position + Vector3.up * 1.65f;
            yield return null;
            yield return null;
            Capture("06-negative-grid");

            target.transform.position = new Vector3(-1000000.25f, 250000.5f, 1000000.125f);
            view.transform.position = target.transform.position + Vector3.up * 1.65f;
            yield return null;
            yield return null;
            Color32[] large = Capture("07-large-coordinates");
            yield return new WaitForSecondsRealtime(1.1f);
            Color32[] largeAgain = Capture("08-large-coordinates-later");
            // The 1440 x 810 desktop fixture renders the 16 px font line height at 2x.
            const int hudTop = 9;
            const int hudRowHeight = 32;
            int firstTwoRows = CompareArea(large, largeAgain, 0, hudTop, CaptureWidth, hudTop + 2 * hudRowHeight);
            Require(firstTwoRows == 0, "Stationary XYZ/Grid changed at large world coordinates.");
            int clockTop = hudTop + 7 * hudRowHeight;
            Require(CompareArea(large, largeAgain, 0, clockTop, CaptureWidth, clockTop + hudRowHeight) > 0,
                "Session clock did not progress while stationary.");

            animator.Rebind();
            view.transform.SetPositionAndRotation(cameraHome, cameraHomeRotation);
            target.transform.position = Vector3.zero;
            yield return null;
            yield return null;
            Require(Controls.All(name => !animator.GetBool("SP/" + name)), "Animator reload kept a saved toggle.");
            Require(Capture(null).SequenceEqual(baseline), "Animator reload left graphics visible.");
            animator.SetBool("IsLocal", true);
            animator.SetBool("SP/HUD", true);
            yield return null;
            yield return null;
            Capture("09-reload-clock");
            using (var area = CheckArea())
                while (area.MoveNext()) yield return area.Current;
        }

        private void ValidateInstallation()
        {
            var menu = target.expressionsMenu;
            var parameters = target.expressionParameters;
            Require(menu != null && parameters != null, "MA did not create the expressions menu and parameters.");
            var expectedMenu = (locale ?? SurveyorLocaleCatalog.Load().locales.Single(item => item.tag == "zh-Hans")).menu;
            var entry = menu.controls.Single(control => control.name == expectedMenu[0]);
            Require(entry.type == VRCExpressionsMenu.Control.ControlType.SubMenu && entry.subMenu != null &&
                entry.subMenu.controls.Count == 3 &&
                entry.subMenu.controls.All(x => x.type == VRCExpressionsMenu.Control.ControlType.SubMenu && x.subMenu != null),
                "The Survey submenu is missing HUD, A/B, or Area.");
            var mergedControls = SurveyorLocaleCatalog.Traverse(entry).ToArray();
            Require(mergedControls.Select(control => control.name).SequenceEqual(expectedMenu),
                "The merged Survey menu does not match the selected language.");
            var hudMenu = entry.subMenu.controls[0].subMenu;
            var abMenu = entry.subMenu.controls[1].subMenu;
            var areaMenu = entry.subMenu.controls[2].subMenu;
            var menuIcons = mergedControls.Select(control => control.icon).ToArray();
            Require(menuIcons.Length == 13 && menuIcons.All(icon => icon != null && icon.width == 128 && icon.height == 128)
                && menuIcons.Distinct().Count() == menuIcons.Length, "The merged Survey menu is missing one or more unique icons.");
            Require(hudMenu.controls.Count == 2 && abMenu.controls.Count == 2, "HUD or A/B has unexpected controls.");
            for (int i = 0; i < AreaCommands.Length; i++)
            {
                string key = "SP/Area " + AreaCommands[i];
                var button = areaMenu.controls[i];
                var definition = parameters.parameters.Single(x => x.name == key);
                Require(button.type == VRCExpressionsMenu.Control.ControlType.Button && button.parameter.name == key &&
                    button.value == 1 && definition.valueType == VRCExpressionParameters.ValueType.Bool &&
                    !definition.networkSynced && !definition.saved && definition.defaultValue == 0 && !animator.GetBool(key),
                    "Invalid local Area button " + key);
            }
            foreach (string name in Controls)
            {
                string parameter = "SP/" + name;
                var controls = (name == "HUD" ? hudMenu : abMenu).controls
                    .Where(x => x.parameter?.name == parameter).ToArray();
                Require(controls.Length == 1 && controls[0].type == VRCExpressionsMenu.Control.ControlType.Toggle
                    && controls[0].value == 1, "Invalid menu item " + name);
                Require(menu.controls.All(control => control.parameter == null || control.parameter.name != parameter),
                    "A survey toggle was duplicated at the root of the menu.");
                var definition = parameters.parameters.Single(x => x.name == parameter);
                Require(definition.valueType == VRCExpressionParameters.ValueType.Bool && !definition.networkSynced
                    && !definition.saved && definition.defaultValue == 0, "Invalid local Bool " + parameter);
                Require(!animator.GetBool(parameter), "Default is not off for " + parameter);
            }
            var adjustment = hudMenu.controls.Single(control => control.type == VRCExpressionsMenu.Control.ControlType.TwoAxisPuppet);
            string[] axes = { "SP/HUD X", "SP/HUD Y" };
            Require(adjustment.type == VRCExpressionsMenu.Control.ControlType.TwoAxisPuppet &&
                adjustment.subParameters.Select(parameter => parameter.name).SequenceEqual(axes),
                "The HUD position menu did not reference the horizontal and vertical parameters.");
            foreach (string axis in axes)
            {
                var definition = parameters.parameters.Single(parameter => parameter.name == axis);
                Require(definition.valueType == VRCExpressionParameters.ValueType.Float && !definition.networkSynced &&
                    definition.saved && definition.defaultValue == 0, "Invalid HUD position parameter " + axis);
            }
            var surveyParameters = ScriptableObject.CreateInstance<VRCExpressionParameters>();
            surveyParameters.parameters = parameters.parameters
                .Where(parameter => parameter.name.StartsWith("SP/", StringComparison.Ordinal)).ToArray();
            int cost = surveyParameters.CalcTotalCost();
            Destroy(surveyParameters);
            Require(cost == 0, "Survey expression parameters consumed " + cost + " network bits.");
            Require(target.GetComponentsInChildren<Collider>(true).Length == 0 &&
                target.GetComponentsInChildren<Rigidbody>(true).Length == 0 &&
                target.GetComponentsInChildren<Component>(true).All(c => c != null
                    && !c.GetType().Name.Contains("PhysBone") && !c.GetType().Name.Contains("Raycast")),
                "Avatar prefab added a physics or missing component.");
            Require(hud.sharedMaterial.shader.isSupported && overlay.sharedMaterial.shader.isSupported,
                "A survey shader is unsupported or failed to compile.");
            var area = target.GetComponentsInChildren<MeshRenderer>(true).Single(renderer => renderer.name == "Area Overlay");
            foreach (var material in new[] { hud.sharedMaterial, overlay.sharedMaterial, area.sharedMaterial })
            {
                var atlas = material.GetTexture("_Atlas");
                Require(atlas != null && atlas.name == "FusionPixel-12px-Proportional-Atlas" && atlas.width == 192 && atlas.height == 128 &&
                    atlas.filterMode == FilterMode.Point, "Wrong Fusion Pixel glyph atlas on " + material.name);
            }
            if (locale != null)
            {
                bool localized = locale.labels.Length > 0;
                foreach (var material in new[] { hud.sharedMaterial, overlay.sharedMaterial, area.sharedMaterial })
                {
                    Require(material.GetFloat("_LocaleEnabled") == (localized ? 1 : 0),
                        "Wrong localization flag on " + material.name);
                    if (localized)
                    {
                        var atlas = material.GetTexture("_LocaleLabels");
                        Require(atlas != null && atlas.name == locale.tag + "-Readouts" && atlas.width == 144 && atlas.height == 512 &&
                            atlas.filterMode == FilterMode.Point,
                            "Wrong readout atlas on " + material.name);
                    }
                }
            }
        }

        private void ValidateCarrier(Vector3 a, Vector3 b)
        {
            var baked = new Mesh();
            try
            {
                overlay.BakeMesh(baked);
                Vector3[] vertices = baked.vertices;
                Vector2[] offsets = overlay.sharedMesh.uv2;
                Vector3 Origin(int index) =>
                    overlay.transform.TransformPoint(vertices[index] - new Vector3(offsets[index].x, 0, offsets[index].y));
                Vector3 origin = Origin(0);
                Vector3 actualA = Origin(1);
                Vector3 actualB = Origin(2);
                Require(Vector3.Distance(origin, target.transform.position) < 0.001f &&
                    Vector3.Distance(actualA, a) < 0.001f && Vector3.Distance(actualB, b) < 0.001f,
                    $"Carrier has origin {origin}, A {actualA}, B {actualB}.");
            }
            finally
            {
                Destroy(baked);
            }
        }

        private const int CaptureWidth = 1440;
        private const int CaptureHeight = 810;

        private Color32[] Capture(string filename)
        {
            var texture = RenderTexture.GetTemporary(CaptureWidth, CaptureHeight, 24, RenderTextureFormat.ARGB32);
            var readback = new Texture2D(CaptureWidth, CaptureHeight, TextureFormat.RGB24, false);
            var oldActive = RenderTexture.active;
            var oldTarget = view.targetTexture;
            try
            {
                view.targetTexture = texture;
                view.Render();
                RenderTexture.active = texture;
                readback.ReadPixels(new Rect(0, 0, CaptureWidth, CaptureHeight), 0, 0, false);
                if (filename != null && (locale == null || LocaleCaptures.Contains(filename)))
                {
                    string directory = locale == null ? EvidenceFolder : Path.Combine(EvidenceFolder, "Localization", locale.tag);
                    Directory.CreateDirectory(directory);
                    File.WriteAllBytes(Path.Combine(directory, filename + ".png"), readback.EncodeToPNG());
                }
                return readback.GetPixels32();
            }
            finally
            {
                view.targetTexture = oldTarget;
                RenderTexture.active = oldActive;
                RenderTexture.ReleaseTemporary(texture);
                Destroy(readback);
            }
        }

        private static int ChangedPixels(Color32[] a, Color32[] b)
        {
            return CompareArea(a, b, 0, 0, CaptureWidth, CaptureHeight);
        }

        private static bool ReadoutInkMatches(Color32[] before, Color32[] after)
        {
            for (int i = 0; i < before.Length; i++)
            {
                if (IsReadoutInk(before[i]) != IsReadoutInk(after[i]))
                    return false;
            }
            return true;
        }

        private static bool IsReadoutInk(Color32 pixel) => pixel.r > 220 && pixel.g > 220 && pixel.b > 220;

        private static RectInt HudTextBounds(Color32[] pixels)
        {
            int minX = CaptureWidth, minY = CaptureHeight, maxX = 0, maxY = 0;
            for (int y = 0; y < CaptureHeight; y++)
            for (int x = 0; x < CaptureWidth; x++)
            {
                Color32 pixel = pixels[y * CaptureWidth + x];
                if (pixel.r < 190 || pixel.g < 190 || pixel.b < 190) continue;
                minX = Mathf.Min(minX, x);
                minY = Mathf.Min(minY, y);
                maxX = Mathf.Max(maxX, x);
                maxY = Mathf.Max(maxY, y);
            }
            return new RectInt(minX, minY, maxX - minX, maxY - minY);
        }

        private Vector2 CapturePixel(Vector3 position)
        {
            Vector3 viewport = view.WorldToViewportPoint(position);
            return new Vector2(viewport.x * CaptureWidth, viewport.y * CaptureHeight);
        }

        private void CheckWorldAxes(Color32[] pixels, Vector3 anchor, bool pointA, bool shared = false,
            bool requireAllArms = false)
        {
            Vector2 center = CapturePixel(anchor);
            Require(HasPixel(pixels, center, IsCenterPin),
                $"Anchor center was missing at {anchor:F3}, projected to {center:F2}.");
            const float sample = 0.40f;
            foreach (Vector3 axis in new[] { Vector3.right, Vector3.up, Vector3.forward })
            for (int sign = -1; sign <= 1; sign += 2)
            {
                Vector2 expected = CapturePixel(anchor + axis * (sign * sample));
                if (!requireAllArms && (expected - center).sqrMagnitude < 40) continue;
                Func<Color32, bool> match = !pointA || (shared && sign > 0) ? IsAmber : IsCyan;
                Require(HasPixel(pixels, expected, match),
                    $"World arm {axis * sign} was missing at {anchor:F3}, projected sample {expected:F2}.");
            }
        }

        private static bool HasPixel(Color32[] pixels, Vector2 center, Func<Color32, bool> match)
        {
            int centerX = Mathf.FloorToInt(center.x);
            int centerY = Mathf.FloorToInt(center.y);
            for (int y = Mathf.Max(0, centerY - 1); y <= Mathf.Min(CaptureHeight - 1, centerY + 1); y++)
            for (int x = Mathf.Max(0, centerX - 1); x <= Mathf.Min(CaptureWidth - 1, centerX + 1); x++)
                if (match(pixels[y * CaptureWidth + x])) return true;
            return false;
        }

        private static bool IsCyan(Color32 pixel) => pixel.b > 205 && pixel.g > 190 && pixel.g > pixel.r + 42;

        private static bool IsAmber(Color32 pixel) => pixel.r > 210 && pixel.g > 150 && pixel.g > pixel.b + 36;

        private static bool IsCenterPin(Color32 pixel) => pixel.r > 168 && pixel.g > 195 && pixel.b > 177;

        private static int CompareArea(Color32[] a, Color32[] b, int left, int top, int right, int bottom)
        {
            int count = 0;
            for (int y = top; y < bottom; y++)
            for (int x = left; x < right; x++)
            {
                int index = (CaptureHeight - 1 - y) * CaptureWidth + x;
                Color32 p = a[index];
                Color32 q = b[index];
                if (p.r != q.r || p.g != q.g || p.b != q.b) count++;
            }
            return count;
        }

        private static int CenterChanged(Color32[] a, Color32[] b)
        {
            // Count pixels that gained or lost an axis color, independent of the world backdrop.
            int changed = 0;
            for (int y = CaptureHeight / 2 - 36; y < CaptureHeight / 2 + 36; y++)
            for (int x = CaptureWidth / 2 - 36; x < CaptureWidth / 2 + 36; x++)
            {
                int index = y * CaptureWidth + x;
                if (AxisColor(a[index]) != AxisColor(b[index])) changed++;
            }
            return changed;
        }

        private static int AxisPixels(Color32[] pixels, int color)
        {
            int count = 0;
            for (int y = CaptureHeight / 2 - 36; y < CaptureHeight / 2 + 36; y++)
            for (int x = CaptureWidth / 2 - 36; x < CaptureWidth / 2 + 36; x++)
                if (AxisColor(pixels[y * CaptureWidth + x]) == color) count++;
            return count;
        }

        private static int AxisColor(Color32 pixel)
        {
            if (pixel.r > 208 && pixel.r > pixel.g + 48 && pixel.r > pixel.b + 48) return 0;
            if (pixel.g > 208 && pixel.g > pixel.r + 48 && pixel.g > pixel.b + 48) return 1;
            if (pixel.b > 208 && pixel.b > pixel.r + 48 && pixel.b > pixel.g + 42) return 2;
            return -1;
        }

        private static void IsAt(Transform point, Vector3 position)
        {
            Require(Vector3.Distance(point.position, position) <= 0.001f,
                $"{point.name} at {point.position:F4}; expected {position:F4}.");
        }

        private static void Require(bool condition, string message)
        {
            if (!condition) throw new InvalidOperationException(message);
        }

        private void ReceiveError(string message, string trace, LogType type)
        {
            if (running && (type == LogType.Error || type == LogType.Exception || type == LogType.Assert))
                failure = failure ?? message;
        }

        private void Finish(string error)
        {
            running = false;
            Application.logMessageReceived -= ReceiveError;
            string result = error == null ? "PASS" : "FAIL " + error;
            if (automated)
            {
                File.WriteAllText(StatusPath, result);
                StartCoroutine(StopPlayMode());
            }
            if (error == null) Debug.Log("[Surveyor acceptance] " + result);
            else Debug.LogError("[Surveyor acceptance] " + result);
        }

        private static IEnumerator StopPlayMode()
        {
            yield return null;
            EditorApplication.ExitPlaymode();
        }
    }
}
#endif
