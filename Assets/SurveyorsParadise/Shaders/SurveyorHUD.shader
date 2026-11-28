Shader "Surveyors Paradise/First Person HUD"
{
    Properties
    {
        [NoScaleOffset] _Atlas ("Fusion Pixel 12 px glyph atlas", 2D) = "white" {}
        [HideInInspector] _LocaleLabels ("Localized label atlas", 2D) = "black" {}
        [HideInInspector] _LocaleEnabled ("Localized labels enabled", Float) = 0
        _HudScale ("HUD scale", Range(0.55, 1.6)) = 1
        [HideInInspector] _SP_Speed ("Speed (m/s)", Float) = 0
        [HideInInspector] _SP_Session ("Session seconds", Float) = 0
        [HideInInspector] _SP_HudX ("HUD horizontal offset", Float) = 0
        [HideInInspector] _SP_HudY ("HUD vertical offset", Float) = 0
        [HideInInspector] _SP_VR ("VR mode", Float) = 0
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Overlay+95"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
            "DisableBatching" = "True"
            "VRCFallback" = "Hidden"
        }
        Pass
        {
            Name "SURVEY_HUD"
            Cull Off
            ZWrite Off
            ZTest Always
            Blend SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_instancing
            #include "UnityCG.cginc"
            #include "SurveyorProjection.cginc"
            #include "SurveyorReadouts.cginc"

            float _HudScale, _SP_Speed, _SP_Session;
            float _SP_HudX, _SP_HudY, _SP_VR;

            struct Vertex
            {
                float4 position : POSITION;
                float2 uv : TEXCOORD0;
                float2 kind : TEXCOORD1;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct HUDPixel
            {
                float4 position : SV_POSITION;
                float2 uv : TEXCOORD0;
                nointerpolation float kind : TEXCOORD1;
                nointerpolation float3 world : TEXCOORD2;
                nointerpolation float3 view : TEXCOORD3;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            bool IsVrView()
            {
                #if defined(USING_STEREO_MATRICES)
                    return true;
                #else
                    return _SP_VR > 0.5;
                #endif
            }

            float4 VrTextPosition(float2 uv)
            {
                // Place the entire panel near the shared forward view. Both eyes project the same plane.
                float2 halfArea = float2(0.43, 0.31);
                float width = min(0.60 * _HudScale, 0.72);
                float2 size = float2(width, width * (SP_BITMAP_CELL.y * SP_HUD_ROWS) / (SP_BITMAP_CELL.x * SP_HUD_COLUMNS));
                float2 stick = clamp(float2(_SP_HudX, _SP_HudY), -1, 1);
                float2 position = float2(0.20, 0.76);
                position += stick * lerp(position, 1 - position, step(0, stick));
                float2 origin = lerp(-halfArea, halfArea - size, position);
                float2 plane = origin + float2(uv.x, 1 - uv.y) * size;
                return ProjectViewPlane(plane);
            }

            float2 ViewAngles()
            {
                float3 forward = -UNITY_MATRIX_V[2].xyz;
                float3 right = UNITY_MATRIX_V[0].xyz;
                float3 bearing = dot(forward.xz, forward.xz) >= 0.00000001
                    ? forward : float3(-right.z, 0, right.x);
                return float2(SurveyorYaw(bearing), atan2(forward.y, length(forward.xz)) * SP_RAD_TO_DEG);
            }

            HUDPixel Vert(Vertex input)
            {
                UNITY_SETUP_INSTANCE_ID(input);
                HUDPixel output;
                UNITY_INITIALIZE_OUTPUT(HUDPixel, output);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
                output.uv = input.uv;
                output.kind = input.kind.x;
                bool vrView = IsVrView();
                if (!IsSurveyCamera() || (vrView && output.kind > 0.5))
                {
                    output.position = float4(2, 2, 0.5, 1);
                }
                else
                {
                    float2 dimensions = EyeDimensions();
                    float scale = dimensions.y / 1080.0;
                    if (output.kind < 0.5)
                    {
                        if (vrView)
                        {
                            output.kind = 2;
                            output.position = VrTextPosition(input.uv);
                        }
                        else
                        {
                            // Scale the source texels by whole screen pixels.
                            float2 nativeSize = SP_BITMAP_CELL * float2(SP_HUD_COLUMNS, SP_HUD_ROWS);
                            float pixels = min(round(2 * max(1, scale) * _HudScale),
                                floor(dimensions.x * 0.86 / nativeSize.x));
                            float2 size = nativeSize * max(1, pixels);
                            float2 padding = float2(14, 12) * scale;
                            float2 farCorner = max(0, dimensions - size - padding);
                            float2 corner = lerp(min(padding, farCorner), farCorner,
                                saturate(float2(_SP_HudX, -_SP_HudY)));
                            output.position = FromPixel(round(corner) + input.uv * size, dimensions);
                        }
                        output.world = mul(unity_ObjectToWorld, float4(0, 0, 0, 1)).xyz;
                        output.view = float3(ViewAngles(), unity_DeltaTime.z);
                    }
                    else
                    {
                        float radius = 55 * scale * _HudScale;
                        output.position = FromPixel(dimensions * 0.5 + (input.uv * 2 - 1) * radius, dimensions);
                        output.view.x = scale * _HudScale;
                    }
                }
                return output;
            }

            float4 Axes(float2 uv, float scale)
            {
                float2 samplePosition = (uv * 2 - 1) * 55;
                float3 worldAxes[3] = { float3(1, 0, 0), float3(0, 1, 0), float3(0, 0, 1) };
                float3 colors[3] = { float3(1, 0.12, 0.12), float3(0.20, 1, 0.32), float3(0.19, 0.37, 1) };
                float bestDepth = -2;
                float bestOutline = 0;
                float bestInk = 0;
                float3 ink = 0;
                float edge = 0.6 / max(scale, 0.1);
                [unroll]
                for (int index = 0; index < 3; index++)
                {
                    float3 view = mul((float3x3)UNITY_MATRIX_V, worldAxes[index]);
                    float2 tip = float2(view.x, -view.y) * (39 * 4 / (4 - view.z));
                    float lengthSquared = dot(tip, tip);
                    if (lengthSquared < 1) continue;
                    float distance = length(samplePosition - tip * saturate(dot(samplePosition, tip) / lengthSquared));
                    float core = 1 - smoothstep(1.28 - edge, 1.28 + edge, distance);
                    bestOutline = max(bestOutline, 1 - smoothstep(2.35 - edge, 2.35 + edge, distance));
                    if (core > 0 && view.z >= bestDepth)
                    {
                        bestDepth = view.z;
                        bestInk = core;
                        ink = colors[index];
                    }
                }
                return float4(lerp(float3(0.01, 0.015, 0.025), ink, bestInk), max(bestInk, bestOutline * 0.87));
            }

            float VrGlyphCoverage(GlyphSample glyph, float2 offset, float2 dx, float2 dy)
            {
                return 0.25 * (GlyphInk(glyph, offset - dx - dy) + GlyphInk(glyph, offset + dx - dy)
                    + GlyphInk(glyph, offset - dx + dy) + GlyphInk(glyph, offset + dx + dy));
            }

            float4 Frag(HUDPixel input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                float4 color = 0;
                if (input.kind != 1)
                {
                    float2 cells = input.uv * float2(SP_HUD_COLUMNS, SP_HUD_ROWS);
                    int row = clamp((int)cells.y, 0, SP_HUD_ROWS - 1);
                    float2 pixel = float2(cells.x, frac(cells.y)) * SP_BITMAP_CELL;
                    GlyphSample glyph = HudGlyph(row, pixel, input.world, input.view.xy, _SP_Speed, input.view.z, _SP_Session);
                    float3 tint = cells.x < 8 ? float3(0.72, 0.85, 0.92) : float3(0.96, 0.98, 1);
                    if (input.kind == 2)
                    {
                        float2 dx = ddx(cells) * SP_BITMAP_CELL * 0.3;
                        float2 dy = ddy(cells) * SP_BITMAP_CELL * 0.3;
                        float ink = sqrt(VrGlyphCoverage(glyph, 0, dx, dy));
                        float shadow = VrGlyphCoverage(glyph, float2(-1, -1), dx, dy) * 0.80 * (1 - ink);
                        float alpha = ink + shadow;
                        color = float4((tint * ink + float3(0.018, 0.025, 0.036) * shadow) / max(alpha, 0.001), alpha);
                    }
                    else
                    {
                        color = PixelType(glyph, tint);
                    }
                }
                else
                {
                    color = Axes(input.uv, input.view.x);
                }
                return color;
            }
            ENDCG
        }
    }
}
