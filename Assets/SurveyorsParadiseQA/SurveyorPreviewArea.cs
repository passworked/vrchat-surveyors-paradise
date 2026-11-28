#if UNITY_EDITOR
using System.Collections.Generic;
using System.Linq;
using UnityEngine;
using VRC.SDK3.Dynamics.Constraint.Components;

namespace SurveyorsParadiseQA
{
    public sealed partial class SurveyorPreview
    {
        private static readonly string[] AreaCommands = { "Record", "Undo", "Close", "Continue", "Clear" };
        private static readonly KeyCode[] AreaKeys = { KeyCode.Q, KeyCode.E, KeyCode.R, KeyCode.T, KeyCode.Y };

        private static void SetAreaView(Vector3 position, Quaternion rotation)
        {
            Shader.SetGlobalVector("_VRChatScreenCameraPos", position);
            Shader.SetGlobalVector("_VRChatScreenCameraRot", new Vector4(rotation.x, rotation.y, rotation.z, rotation.w));
        }

        private IEnumerator<object> CheckArea()
        {
            var capture = target.GetComponentsInChildren<Camera>(true).Single(component => component.name == "Data Camera");
            var marks = target.GetComponentsInChildren<MeshRenderer>(true).Single(component => component.name == "Area Overlay");
            var state = (CustomRenderTexture)marks.sharedMaterial.GetTexture("_AreaState");
            var anchors = Enumerable.Range(1, 8).Select(i => capture.transform.parent.Find("P" + i)
                .GetComponent<VRCPositionConstraint>()).ToArray();
            var rectangle = new[]
            {
                new Vector3(-4, 0, 6), new Vector3(4, 0, 6), new Vector3(4, 0, 12), new Vector3(-4, 0, 12)
            };
            animator.SetBool("SP/HUD", false);
            animator.SetBool("SP/A", true);
            target.transform.SetPositionAndRotation(rectangle[0], Quaternion.identity);
            view.transform.position = new Vector3(0, 8, -1);
            view.transform.LookAt(new Vector3(0, 0, 9));
            SetAreaView(view.transform.position, view.transform.rotation);
            yield return null;
            Require(!capture.enabled && !marks.enabled, "Area should begin idle.");
            Require(marks.sharedMaterial.shader.isSupported && state.material.shader.isSupported, "Area shaders are unsupported.");

            foreach (object step in AreaButton("Close", () =>
            {
                Require(capture.enabled && AreaPixels(capture.targetTexture)[8].b == 1, "Missing minimum-point hint.");
            }, capture)) yield return step;
            for (int i = 0; i < rectangle.Length; i++)
            {
                target.transform.position = rectangle[i];
                yield return null;
                int count = i + 1;
                foreach (object step in AreaButton("Record", () =>
                {
                    Color[] coordinates = AreaPixels(capture.targetTexture);
                    Require(coordinates[8].r == count && anchors.Count(x => x.FreezeToWorld) == count,
                        $"Area record or hold count mismatch at {count}. Captured control {coordinates[8]}.");
                    IsAt(anchors[count - 1].transform, rectangle[count - 1]);
                }, capture)) yield return step;
            }
            animator.SetBool("SP/B", true);
            target.transform.position = new Vector3(0, 0, 5);
            yield return null;
            foreach (object step in AreaButton("Close", null, capture)) yield return step;
            Color[] cells = AreaPixels(state);
            Require(cells[1].b == 0 && Mathf.Abs(cells[1].r - 48) < 0.001f && Mathf.Abs(cells[1].a - 48) < 0.001f &&
                Mathf.Abs(cells[1].g - 28) < 0.001f &&
                cells[2].a == 2, $"Rectangle GPU result {cells[1]}, triangles {cells[2].a}.");
            Require(overlay.bones.Skip(1).All(x => x.GetComponent<VRCPositionConstraint>().FreezeToWorld),
                "Area changed the A/B points.");
            target.transform.rotation = Quaternion.Euler(0, 149, 0);
            yield return null;
            capture.Render();
            yield return null;
            foreach (var pair in anchors.Take(4).Zip(rectangle, (anchor, point) => new { anchor, point }))
                IsAt(pair.anchor.transform, pair.point);

            var combined = Capture("17-area-and-ab");
            int violet = combined.Count(p => (int)p.b > p.r + 17 && (int)p.r > p.g + 20);
            Require(violet > 3000 && combined.Count(IsCyan) > 80 && combined.Count(IsAmber) > 80,
                $"Missing violet area fill or A/B in one frame (violet {violet}, A {combined.Count(IsCyan)}, B {combined.Count(IsAmber)}).");
            animator.SetBool("SP/A", false);
            animator.SetBool("SP/B", false);
            Color interior = cells[2];
            Vector3 face = rectangle[0] + new Vector3(interior.r, interior.g + 0.24f, interior.b);
            view.transform.LookAt(face);
            SetAreaView(view.transform.position, view.transform.rotation);
            capture.Render();
            bool partlyOpen = false;
            float deadline = Time.realtimeSinceStartup + 1.5f;
            while (Time.realtimeSinceStartup < deadline)
            {
                yield return null;
                Color focus = AreaPixels(state)[0];
                partlyOpen |= focus.r == 17 && focus.g > 0 && focus.g < 1;
                if (focus.r == 17 && focus.g >= 0.99f) break;
            }
            Color focused = AreaPixels(state)[0];
            Require(partlyOpen && focused.r == 17 && focused.g >= 0.99f, $"Area face did not animate open ({focused}).");
            Capture("18-area-face-open");
            Quaternion faceView = view.transform.rotation;
            SetAreaView(view.transform.position, faceView * Quaternion.Euler(4, 6, 0));
            capture.Render();
            yield return new WaitForSecondsRealtime(0.35f);
            focused = AreaPixels(state)[0];
            Require(focused.r == 17 && focused.g >= 0.99f, "Area face collapsed while looking at the readout card.");
            SetAreaView(view.transform.position, faceView * Quaternion.Euler(4, 12, 0));
            capture.Render();
            bool partlyClosed = false;
            deadline = Time.realtimeSinceStartup + 1.5f;
            while (Time.realtimeSinceStartup < deadline)
            {
                yield return null;
                Color focus = AreaPixels(state)[0];
                partlyClosed |= focus.r == 17 && focus.g > 0 && focus.g < 1;
                if (focus.r == 0) break;
            }
            Require(partlyClosed && AreaPixels(state)[0].r == 0, "Area face retained focus beside the readout card.");
            foreach (var label in new[]
            {
                new { Id = 1, Anchor = rectangle[0] + Vector3.up * 0.15f, Name = "21-area-point-open" },
                new { Id = 11, Anchor = (rectangle[2] + rectangle[3]) * 0.5f + Vector3.up * 0.10f, Name = "22-area-edge-open" }
            })
            {
                view.transform.LookAt(label.Anchor);
                SetAreaView(view.transform.position, view.transform.rotation);
                capture.Render();
                deadline = Time.realtimeSinceStartup + 1.5f;
                do
                {
                    yield return null;
                    focused = AreaPixels(state)[0];
                }
                while (Time.realtimeSinceStartup < deadline && (focused.r != label.Id || focused.g < 0.99f));
                Require(focused.r == label.Id && focused.g >= 0.99f, $"Area label did not receive gaze focus ({focused}).");
                Capture(label.Name);
            }
            SetAreaView(view.transform.position, Quaternion.Euler(0, 180, 0));

            foreach (object step in AreaButton("Continue", null, capture)) yield return step;
            foreach (object step in AreaButton("Undo", null, capture)) yield return step;
            Require(!anchors[3].FreezeToWorld && anchors.Take(3).All(x => x.FreezeToWorld),
                "Undo did not release only the last area point.");
            foreach (Vector3 point in new[] { new Vector3(-0.5f, 0, 9), rectangle[3] })
            {
                target.transform.position = point;
                yield return null;
                foreach (object step in AreaButton("Record", null, capture)) yield return step;
            }
            foreach (object step in AreaButton("Close", null, capture)) yield return step;
            cells = AreaPixels(state);
            Require(cells[1].b == 0 && Mathf.Abs(cells[1].r - 36) < 0.001f && cells[2].a == 3,
                $"Concave polygon GPU result {cells[1]}, triangles {cells[2].a}.");
            view.transform.LookAt(new Vector3(0, 0, 9));
            Capture("19-area-concave");
            foreach (object step in AreaButton("Clear", null, capture)) yield return step;
            Require(!marks.enabled && !capture.enabled && anchors.All(x => !x.FreezeToWorld), "Clear left active Area data.");
            Vector3[] star = Enumerable.Range(0, 5).Select(i =>
            {
                float angle = i * 4 * Mathf.PI / 5;
                return new Vector3(Mathf.Sin(angle) * 5, 0, 10 + Mathf.Cos(angle) * 5);
            }).ToArray();
            float innerRadius = 5 * Mathf.Cos(2 * Mathf.PI / 5) / Mathf.Cos(Mathf.PI / 5);
            float starArea = 25 * innerRadius * Mathf.Sin(Mathf.PI / 5);
            Vector3[] octagram = Enumerable.Range(0, 8).Select(i =>
            {
                float angle = i * 3 * Mathf.PI / 4;
                return new Vector3(Mathf.Sin(angle) * 5, 0, 10 + Mathf.Cos(angle) * 5);
            }).ToArray();
            float octagramArea = 200 * Mathf.Cos(3 * Mathf.PI / 8) * Mathf.Sin(Mathf.PI / 8) / Mathf.Cos(Mathf.PI / 4);
            var cases = new (string Name, Vector3[] Points, float ProjectedArea, float SurfaceArea, int Regions, int Error, string CaptureName)[]
            {
                ("sloped rectangle", new[] { rectangle[0], rectangle[1], rectangle[2] + Vector3.up * 8,
                    rectangle[3] + Vector3.up * 8 }, 48, 80, 1, 0, "24-area-slope"),
                ("bow tie", new[] { rectangle[0], rectangle[2], rectangle[1], rectangle[3] }, 24, 24, 2, 0, "20-area-crossing"),
                ("pentagram", star, starArea, starArea, 6, 0, "23-area-pentagram"),
                ("reversed pentagram", star.Reverse().ToArray(), starArea, starArea, 6, 0, null),
                ("octagram", octagram, octagramArea, octagramArea, 17, 0, null),
                ("elevated crossing", new[] { rectangle[0], rectangle[2] + Vector3.up * 2, rectangle[1],
                    rectangle[3] + Vector3.up * 4 }, 24, (29 + Mathf.Sqrt(649)) * 0.5f, 2, 0, null),
                ("T-junction", new[] { rectangle[0], rectangle[1], rectangle[2], new Vector3(0, 0, 6), rectangle[3] },
                    24, 24, 2, 0, null),
                ("nested point contact", new[] { new Vector3(-2, 0, 10), new Vector3(4, 0, 10), new Vector3(4, 0, 15),
                    new Vector3(-4, 0, 15), new Vector3(-4, 0, 6), new Vector3(0, 0, 10), new Vector3(-2, 0, 12) },
                    48, 48, 2, 0, null),
                ("duplicate", new[] { rectangle[0], rectangle[1], rectangle[0], rectangle[2] }, 0, 0, 0, 2, null),
                ("overlap", new[] { rectangle[0], rectangle[1], new Vector3(0, 0, 6), rectangle[3] }, 0, 0, 0, 3, null),
                ("vertical triangle", new[] { rectangle[0], new Vector3(0, 8, 6), rectangle[1] }, 0, 0, 0, 4, null),
                ("reversed rectangle", rectangle.Reverse().ToArray(), 48, 48, 1, 0, null)
            };
            foreach (var polygon in cases)
            {
                foreach (Vector3 point in polygon.Points)
                {
                    target.transform.position = point;
                    yield return null;
                    foreach (object step in AreaButton("Record", null, capture)) yield return step;
                }
                foreach (object step in AreaButton("Close", null, capture)) yield return step;
                cells = AreaPixels(state);
                Require(cells[1].b == polygon.Error && cells[4].r == polygon.Regions &&
                    Mathf.Abs(cells[1].r - polygon.ProjectedArea) < 0.001f && Mathf.Abs(cells[1].a - polygon.SurfaceArea) < 0.001f,
                    $"{polygon.Name}: got projected area {cells[1].r}, 3D area {cells[1].a}, error {cells[1].b}, regions {cells[4].r}. " +
                    $"Expected {polygon.ProjectedArea}, {polygon.SurfaceArea}, {polygon.Error}, {polygon.Regions}.");
                if (polygon.Error == 3)
                    Require(cells[3].r == 1 && cells[3].g == 2 && cells[2].a == 0, "Overlapping edges were not identified.");
                if (polygon.Name == "bow tie")
                    Require(cells[2].a == 2 && cells[4].g == 6 && cells[4].b == 5,
                        "Bow tie did not generate one junction and two triangles.");
                if (polygon.Name == "pentagram")
                    Require(cells[2].a == 8 && cells[4].g == 15 && cells[4].b == 10,
                        "Pentagram did not preserve the filled center.");
                if (polygon.Name == "octagram")
                    Require(cells[2].a == 30 && cells[4].g == 40 && cells[4].b == 24,
                        "Octagram did not retain all subdivision triangles.");
                if (polygon.Name == "elevated crossing")
                {
                    Color junction = cells[5 + 4];
                    Require(Mathf.Abs(junction.r - 4) < 0.001f && Mathf.Abs(junction.g - 1.5f) < 0.001f &&
                        Mathf.Abs(junction.b - 3) < 0.001f, $"Crossing did not use the shared display elevation: {junction}.");
                }
                if (polygon.CaptureName != null)
                {
                    Color marker = cells[2];
                    Vector3 center = polygon.Points[0] + new Vector3(marker.r, marker.g, marker.b);
                    // Keep the avatar proxy in the detached test camera's frustum, including on steep slopes.
                    target.transform.position = center;
                    view.transform.LookAt(center + Vector3.up * 0.24f);
                    SetAreaView(view.transform.position, view.transform.rotation);
                    capture.Render();
                    deadline = Time.realtimeSinceStartup + 1.5f;
                    do
                    {
                        yield return null;
                        focused = AreaPixels(state)[0];
                    }
                    while (Time.realtimeSinceStartup < deadline && (focused.r != 17 || focused.g < 0.99f));
                    Require(focused.r == 17 && focused.g >= 0.99f, $"{polygon.Name}: area label did not open.");
                    var frame = Capture(polygon.CaptureName);
                    Require(frame.Count(p => (int)p.b > p.r + 17 && (int)p.r > p.g + 20) > 3000,
                        $"{polygon.Name}: fill missing from the acceptance frame.");
                    SetAreaView(view.transform.position, Quaternion.Euler(0, 180, 0));
                }
                foreach (object step in AreaButton("Clear", null, capture)) yield return step;
            }
            animator.SetBool("IsLocal", false);
            foreach (object step in AreaButton("Record", null, capture)) yield return step;
            Require(!marks.enabled && !capture.enabled && anchors.All(x => !x.FreezeToWorld), "Remote Area recorded a point.");
            Shader.SetGlobalVector("_VRChatScreenCameraRot", Vector4.zero);
        }

        private IEnumerable<object> AreaButton(string name, System.Action held, Camera capture)
        {
            string parameter = "SP/Area " + name;
            animator.SetBool(parameter, true);
            for (int i = 0; i < 4; i++)
            {
                yield return null;
                if (capture.enabled) capture.Render();
            }
            held?.Invoke();
            animator.SetBool(parameter, false);
            for (int i = 0; i < 3; i++)
            {
                yield return null;
                if (capture.enabled) capture.Render();
            }
        }

        private static Color[] AreaPixels(RenderTexture texture)
        {
            var previous = RenderTexture.active;
            var pixels = new Texture2D(texture.width, 1, TextureFormat.RGBAFloat, false, true);
            try
            {
                RenderTexture.active = texture;
                pixels.ReadPixels(new Rect(0, 0, texture.width, 1), 0, 0, false);
                return pixels.GetPixels();
            }
            finally
            {
                RenderTexture.active = previous;
                Destroy(pixels);
            }
        }
    }
}
#endif
