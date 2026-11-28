Shader "Surveyors Paradise/Area Overlay"
{
    Properties
    {
        _Atlas ("Glyph atlas", 2D) = "white" {}
        [HideInInspector] _LocaleLabels ("Localized label atlas", 2D) = "black" {}
        [HideInInspector] _LocaleEnabled ("Localized labels enabled", Float) = 0
        [HideInInspector] _AreaData ("Coordinates", 2D) = "black" {}
        [HideInInspector] _AreaState ("Area state", 2D) = "black" {}
        [HideInInspector] _AreaCount ("Recorded points", Float) = 0
        [HideInInspector] _AreaClosed ("Closed", Float) = 0
        [HideInInspector] _AreaHint ("Hint", Float) = 0
    }
    SubShader
    {
        Tags { "Queue" = "Transparent+100" "DisableBatching" = "True" "VRCFallback" = "Hidden" }
        Cull Off ZWrite Off Blend SrcAlpha OneMinusSrcAlpha
        Pass
        {
            Name "Area Fill"
            ZTest LEqual
            CGPROGRAM
            #pragma target 4.5
            #pragma vertex AreaVert
            #pragma geometry AreaGeom
            #pragma require geometry
            #pragma fragment AreaFrag
            #pragma multi_compile_instancing
            #define AREA_FILL_PASS
            #include "SurveyorAreaDrawing.cginc"
            ENDCG
        }
        Pass
        {
            Name "Area Strokes"
            ZTest Always
            CGPROGRAM
            #pragma target 4.5
            #pragma vertex AreaVert
            #pragma geometry AreaGeom
            #pragma require geometry
            #pragma fragment AreaFrag
            #pragma multi_compile_instancing
            #define AREA_STROKE_PASS
            #include "SurveyorAreaDrawing.cginc"
            ENDCG
        }
        Pass
        {
            Name "Area Labels"
            ZTest Always
            CGPROGRAM
            #pragma target 4.5
            #pragma vertex AreaVert
            #pragma geometry AreaGeom
            #pragma require geometry
            #pragma fragment AreaFrag
            #pragma multi_compile_instancing

            #include "SurveyorAreaDrawing.cginc"
            ENDCG
        }
    }
}
