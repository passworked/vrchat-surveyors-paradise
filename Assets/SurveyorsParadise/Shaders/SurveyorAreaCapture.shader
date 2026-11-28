Shader "Surveyors Paradise/Area Coordinate Capture"
{
    Properties
    {
        [HideInInspector] _AreaCount ("Recorded points", Float) = 0
        [HideInInspector] _AreaClosed ("Closed", Float) = 0
        [HideInInspector] _AreaHint ("Hint", Float) = 0
        [HideInInspector] _AreaVR ("VR mode", Float) = 0
    }
    SubShader
    {
        Tags { "Queue" = "Overlay+1000" "DisableBatching" = "True" "VRCFallback" = "Hidden" }
        Pass
        {
            Cull Off
            ZTest Always
            ZWrite Off
            Blend Off
            CGPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma geometry Geom
            #pragma require geometry
            #pragma fragment Frag
            #include "UnityCG.cginc"
            #include "SurveyorAreaData.cginc"

            float _AreaCount, _AreaClosed, _AreaHint, _AreaVR;
            float3 _VRChatScreenCameraPos;
            float4 _VRChatScreenCameraRot;

            struct Vertex
            {
                float4 position : POSITION;
                float2 cell : TEXCOORD0;
                float2 offset : TEXCOORD1;
            };
            struct Carrier
            {
                float4 position : SV_POSITION;
                nointerpolation int cell : TEXCOORD0;
            };
            struct DataPixel
            {
                float4 position : SV_POSITION;
                nointerpolation float4 value : TEXCOORD0;
            };

            Carrier Vert(Vertex input)
            {
                Carrier output;
                output.position = input.position;
                output.position.xz -= input.offset;
                output.cell = (int)input.cell.x;
                return output;
            }

            float3 RotateByQuaternion(float4 rotation, float3 direction)
            {
                return direction + 2 * cross(rotation.xyz, cross(rotation.xyz, direction) + rotation.w * direction);
            }

            [maxvertexcount(4)]
            void Geom(triangle Carrier input[3], inout TriangleStream<DataPixel> stream)
            {
                if (unity_OrthoParams.w < 0.5 || abs(_ProjectionParams.y - 0.0371) > 0.0001 ||
                    abs(_ProjectionParams.z - 0.3617) > 0.0001 ||
                    any(abs(_ScreenParams.xy - float2(AREA_DATA_WIDTH, 1)) > 0.5)) return;

                int column = input[0].cell;
                if (column >= AREA_DATA_WIDTH) return;
                float3 origin = mul(unity_ObjectToWorld, float4(0, 0, 0, 1)).xyz;
                bool cameraValid = dot(_VRChatScreenCameraRot, _VRChatScreenCameraRot) > 0.5;
                DataPixel output;
                output.value = 0;
                if (column < AREA_POINT_CAPACITY)
                    output.value = float4(mul((float3x3)unity_ObjectToWorld, input[0].position.xyz), 1);
                else if (column == 8)
                    output.value = float4(_AreaCount, _AreaClosed, _AreaHint, cameraValid ? 1 : 0);
                else if (column == 9)
                    output.value = float4(origin, 1);
                else if (column == 10)
                    output.value = float4(_VRChatScreenCameraPos - origin, _AreaVR);
                else if (column == 11)
                    output.value = float4(RotateByQuaternion(_VRChatScreenCameraRot, float3(0, 0, 1)), 0);
                else if (column == 12)
                    output.value = float4(RotateByQuaternion(_VRChatScreenCameraRot, float3(1, 0, 0)), 0);

                [unroll]
                for (int vertex = 0; vertex < 4; vertex++)
                {
                    float x = ((column + (vertex & 1)) / (float)AREA_DATA_WIDTH) * 2 - 1;
                    float y = vertex < 2 ? 1 : -1;
                    output.position = float4(x, y, 0.5, 1);
                    stream.Append(output);
                }
                stream.RestartStrip();
            }

            float4 Frag(DataPixel input) : SV_Target
            {
                return input.value;
            }
            ENDCG
        }
    }
}
