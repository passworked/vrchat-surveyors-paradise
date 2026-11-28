#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using UnityEngine;
using VRC.SDK3.Avatars.ScriptableObjects;

namespace SurveyorsParadiseQA
{
    [Serializable]
    public sealed class SurveyorLocaleCatalog
    {
        [Serializable]
        public sealed class Locale
        {
            public string tag;
            public string[] menu;
            public string[] labels;
        }

        public Locale[] locales;

        public static SurveyorLocaleCatalog Load()
        {
            const string path = "Assets/SurveyorsParadiseQA/Localization/SurveyorLocales.json";
            return JsonUtility.FromJson<SurveyorLocaleCatalog>(File.ReadAllText(path));
        }

        public static IEnumerable<VRCExpressionsMenu.Control> Traverse(VRCExpressionsMenu.Control control)
        {
            yield return control;
            if (control.type != VRCExpressionsMenu.Control.ControlType.SubMenu || control.subMenu == null) yield break;
            foreach (var child in control.subMenu.controls)
                foreach (var descendant in Traverse(child)) yield return descendant;
        }
    }
}
#endif
