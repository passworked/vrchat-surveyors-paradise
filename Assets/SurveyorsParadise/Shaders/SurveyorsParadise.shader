Shader "Surveyors Paradise/World Measurements"
{
    Properties
    {
        [NoScaleOffset] _Atlas ("Fusion Pixel 12 px glyph atlas", 2D) = "white" {}
        [HideInInspector] _LocaleLabels ("Localized label atlas", 2D) = "black" {}
        [HideInInspector] _LocaleEnabled ("Localized labels enabled", Float) = 0
        _SurveyScale ("Survey marker and label scale", Range(0.55, 1.6)) = 1
        _PointAColor ("Point A", Color) = (0.29, 0.94, 1, 1)
        _PointBColor ("Point B", Color) = (1, 0.73, 0.32, 1)
        [HideInInspector] _SP_A ("A", Float) = 0
        [HideInInspector] _SP_B ("B", Float) = 0
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Overlay+90"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
            "DisableBatching" = "True"
            "VRCFallback" = "Hidden"
        }
        Pass
        {
            Name "SURVEY_OVERLAY"
            Cull Off
            ZWrite Off
            ZTest Always
            Blend SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma geometry Geom
            #pragma require geometry
            #pragma fragment Frag
            #pragma multi_compile_instancing
            #include "UnityCG.cginc"
            #include "SurveyorProjection.cginc"
            #include "SurveyorReadouts.cginc"

            float _SurveyScale, _SP_A, _SP_B;
            float4 _PointAColor, _PointBColor;
            static const float2 PointPanelCells = float2(19, 3.8);

            struct MeshInput
            {
                float4 position : POSITION;
                float2 primitive : TEXCOORD0;
                float2 originOffset : TEXCOORD1;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Carrier
            {
                float4 localPosition : SV_POSITION;
                nointerpolation uint primitive : TEXCOORD0;
                UNITY_VERTEX_OUTPUT_STEREO_EYE_INDEX
            };

            struct Overlay
            {
                float4 position : SV_POSITION;
                float2 uv : TEXCOORD0;
                nointerpolation uint primitive : TEXCOORD1;
                nointerpolation float4 readings : TEXCOORD2;
                nointerpolation float4 extra : TEXCOORD3;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            Carrier Vert(MeshInput input)
            {
                Carrier output;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_OUTPUT_STEREO_EYE_INDEX(output);
                output.localPosition = input.position;
                output.localPosition.xz -= input.originOffset;
                output.primitive = (uint)input.primitive.x;
                return output;
            }

            void EmitQuad(float2 topLeft, float2 topRight, float2 bottomLeft, float2 bottomRight,
                float2 dimensions, inout Overlay output, inout TriangleStream<Overlay> stream)
            {
                output.position = FromPixel(topLeft, dimensions);
                output.uv = float2(0, 0);
                stream.Append(output);
                output.position = FromPixel(topRight, dimensions);
                output.uv = float2(1, 0);
                stream.Append(output);
                output.position = FromPixel(bottomLeft, dimensions);
                output.uv = float2(0, 1);
                stream.Append(output);
                output.position = FromPixel(bottomRight, dimensions);
                output.uv = float2(1, 1);
                stream.Append(output);
                stream.RestartStrip();
            }

            void Rectangle(float2 corner, float2 size, float2 dimensions,
                inout Overlay output, inout TriangleStream<Overlay> stream)
            {
                EmitQuad(corner, corner + float2(size.x, 0), corner + float2(0, size.y),
                    corner + size, dimensions, output, stream);
            }

            float3 LocalToView(float4 localPosition)
            {
                return mul(UNITY_MATRIX_V, mul(unity_ObjectToWorld, localPosition)).xyz;
            }

            bool ProjectSegment(float3 start, float3 end, float near, float2 dimensions,
                out float2 p, out float2 q, out float2 interval)
            {
                p = q = 0;
                interval = float2(0, 1);
                if (start.z > -near && end.z > -near) return false;
                // Clip before the perspective divide, retaining the original segment parameters.
                if (start.z > -near)
                    interval.x = (-near - start.z) / (end.z - start.z);
                if (end.z > -near)
                    interval.y = (-near - start.z) / (end.z - start.z);
                p = ViewToPixel(lerp(start, end, interval.x), dimensions);
                q = ViewToPixel(lerp(start, end, interval.y), dimensions);
                return dot(q - p, q - p) > 0.0001;
            }

            void ScreenStroke(float2 p, float2 q, float width, float2 dimensions,
                inout Overlay output, inout TriangleStream<Overlay> stream)
            {
                float2 side = normalize(float2(p.y - q.y, q.x - p.x)) * width;
                EmitQuad(p - side, q - side, p + side, q + side, dimensions, output, stream);
            }

            void DrawAnchor(float3 target, float arm, float near, float2 dimensions, bool coincident,
                inout Overlay output, inout TriangleStream<Overlay> stream)
            {
                bool centerVisible = target.z <= -near;
                float2 center = centerVisible ? ViewToPixel(target, dimensions) : 0;
                float strokeWidth = max(2.15, 2.65 * dimensions.y / 1080.0);
                // Rotate fixed metric world-axis offsets into the view without adding them to large world coordinates.
                float3 worldAxes[3] = { float3(1, 0, 0), float3(0, 1, 0), float3(0, 0, 1) };
                [unroll]
                for (int axis = 0; axis < 3; axis++)
                {
                    float3 offset = mul((float3x3)UNITY_MATRIX_V, worldAxes[axis]) * arm;
                    float2 p, q, interval;
                    if (ProjectSegment(target - offset, target + offset, near, dimensions, p, q, interval))
                    {
                        float2 direction = q - p;
                        float split = interval.x >= 0.5 ? -1.0 : 2.0;
                        if (centerVisible)
                            split = dot(center - p, direction) / dot(direction, direction);
                        output.extra = float4(1, split, coincident ? 1 : 0, 0);
                        ScreenStroke(p, q, strokeWidth, dimensions, output, stream);
                    }
                }

                if (centerVisible)
                {
                    float radius = max(2.7, 3.4 * dimensions.y / 1080.0);
                    output.extra = float4(2, 0, 0, 0);
                    Rectangle(center - radius, 2 * radius, dimensions, output, stream);
                }
            }

            void Measurement(float3 delta, out float4 distances, out float elevation)
            {
                float horizontal = length(delta.xz);
                float spatial = length(delta);
                float azimuth = horizontal > 0 ? DisplayBearing(SurveyorYaw(delta)) : -999;
                elevation = spatial > 0 ? atan2(delta.y, horizontal) * SP_RAD_TO_DEG : -999;
                distances = float4(horizontal, spatial, delta.y, azimuth);
            }

            bool InViewport(float2 pixel, float2 dimensions)
            {
                return all(pixel >= 0) && all(pixel <= dimensions);
            }

            bool PanelsOverlap(float2 a, float2 aSize, float2 b, float2 bSize, float gap)
            {
                return all(a < b + bSize + gap) && all(b < a + aSize + gap);
            }

            float2 KeepOnScreen(float2 corner, float2 size, float2 dimensions)
            {
                return round(clamp(corner, 8, max(8, dimensions - size - 8)));
            }

            #if defined(USING_STEREO_MATRICES)
            bool InBothEyes(float4 world, float near)
            {
                float4 left = mul(unity_StereoMatrixVP[0], world);
                float4 right = mul(unity_StereoMatrixVP[1], world);
                return min(left.w, right.w) >= near && all(abs(left.xy) <= left.w) && all(abs(right.xy) <= right.w);
            }
            #endif

            void StakeoutPanel(float2 corner, float2 size, float2 group, float2 dimensions,
                inout Overlay output, inout TriangleStream<Overlay> stream)
            {
                #if defined(USING_STEREO_MATRICES)
                    // Both eyes see the same readout plane when a point leaves the view.
                    float scale = min(0.74 / group.x, min(0.27 / group.y, 1.25 / dimensions.y));
                    [unroll]
                    for (int vertex = 0; vertex < 4; vertex++)
                    {
                        output.uv = float2(vertex & 1, vertex >> 1);
                        float2 offset = corner + output.uv * size - float2(group.x * 0.5, 0);
                        output.position = ProjectViewPlane(float2(offset.x * scale, -0.055 - offset.y * scale));
                        stream.Append(output);
                    }
                    stream.RestartStrip();
                #else
                    float2 room = max(1, dimensions - 16) / group;
                    float fit = min(1, min(room.x, room.y));
                    float2 fitted = group * fit;
                    float2 origin = KeepOnScreen(float2((dimensions.x - fitted.x) * 0.5, dimensions.y * 0.82 - fitted.y),
                        fitted, dimensions);
                    Rectangle(origin + corner * fit, size * fit, dimensions, output, stream);
                #endif
            }

            [maxvertexcount(20)]
            void Geom(triangle Carrier input[3], inout TriangleStream<Overlay> stream)
            {
                uint primitive = input[0].primitive;
                bool lockedA = _SP_A > 0.5;
                bool lockedB = _SP_B > 0.5;
                if (primitive > 5 || (!lockedA && !lockedB) || !IsSurveyCamera()) return;
                bool stakeout = lockedA != lockedB;

                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input[0]);
                Overlay output;
                UNITY_INITIALIZE_OUTPUT(Overlay, output);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
                output.primitive = primitive;
                float2 dimensions = EyeDimensions();
                float scale = dimensions.y / 1080.0;
                float surveyPixels = min(round(1.36 * scale * _SurveyScale), floor((dimensions.x - 16) / (12 * (SP_LABEL_COLUMNS + 1))));
                float2 surveyCell = SP_BITMAP_CELL * (1.5 * max(1, surveyPixels));

                // The first carrier is rigidly attached to the Avatar origin and is the live endpoint.
                float4 localA = lockedA ? input[1].localPosition : input[0].localPosition;
                float4 localB = lockedB ? input[2].localPosition : input[0].localPosition;
                float3 a = LocalToView(localA);
                float3 b = LocalToView(localB);
                float near = max(_ProjectionParams.y, 0.001);
                if (primitive == 2)
                {
                    float2 p, q, interval;
                    if (ProjectSegment(a, b, near, dimensions, p, q, interval))
                    {
                        output.extra.xy = interval;
                        ScreenStroke(p, q, max(1.6, 2.0 * scale), dimensions, output, stream);
                    }
                    return;
                }

                float2 pixelA = ViewToPixel(a, dimensions);
                float2 pixelB = ViewToPixel(b, dimensions);
                float3 midpoint = (a + b) * 0.5;
                float2 pixel = ViewToPixel(midpoint, dimensions);
                bool showA = a.z <= -near && InViewport(pixelA, dimensions);
                bool showB = b.z <= -near && InViewport(pixelB, dimensions);
                bool showMidpoint = midpoint.z <= -near && InViewport(pixel, dimensions);
                float4 worldA = mul(unity_ObjectToWorld, localA);
                float4 worldB = mul(unity_ObjectToWorld, localB);
                bool dock = stakeout && !(showA && showB && showMidpoint);
                #if defined(USING_STEREO_MATRICES)
                    dock = stakeout && !(InBothEyes(worldA, near) && InBothEyes(worldB, near)
                        && InBothEyes((worldA + worldB) * 0.5, near));
                #endif
                float gap = max(10, 18 * scale);
                float2 pointSize = surveyCell * PointPanelCells;
                float2 labelDimensions = surveyCell * float2(SP_LABEL_COLUMNS + 1, SP_LABEL_ROWS + 0.8);
                float2 dockSize = float2(pointSize.x * 2 + gap, pointSize.y + gap + labelDimensions.y);
                float2 cardA = KeepOnScreen(pixelA - pointSize - gap, pointSize, dimensions);
                float2 cardB = KeepOnScreen(pixelB + float2(gap, -pointSize.y - gap), pointSize, dimensions);
                if (!dock && showA && showB && PanelsOverlap(cardA, pointSize, cardB, pointSize, gap))
                {
                    float below = max(pixelB.y + gap, cardA.y + pointSize.y + gap);
                    float above = cardA.y - gap - pointSize.y;
                    cardB.y = below + pointSize.y <= dimensions.y - 8 ? below : max(8, above);
                }

                if (primitive == 3 || primitive == 4)
                {
                    bool pointA = primitive == 3;
                    float3 target = pointA ? a : b;
                    float arm = 0.45 * _SurveyScale;
                    bool coincident = all(localA.xyz == localB.xyz);
                    if (dock || (pointA ? showA : showB))
                    {
                        output.extra = 0;
                        output.extra.w = (pointA ? !lockedA : !lockedB) ? 1 : 0;
                        output.readings = pointA ? worldA : worldB;
                        if (dock)
                            StakeoutPanel(float2(pointA ? 0 : pointSize.x + gap, 0), pointSize, dockSize, dimensions, output, stream);
                        else
                            Rectangle(pointA ? cardA : cardB, pointSize, dimensions, output, stream);
                    }
                    if (pointA || !coincident)
                        DrawAnchor(target, arm, near, dimensions, coincident, output, stream);
                    return;
                }

                if (!dock && !showMidpoint) return;

                float3 delta = mul((float3x3)unity_ObjectToWorld,
                    localB.xyz - localA.xyz);
                // Stakeout directions and elevation differences are from the live endpoint toward the target.
                bool towardA = stakeout && lockedA;
                Measurement(towardA ? -delta : delta, output.readings, output.extra.x);
                output.extra.y = stakeout ? (towardA ? 1 : 2) : 0;
                if (dock)
                {
                    StakeoutPanel(float2((dockSize.x - labelDimensions.x) * 0.5, pointSize.y + gap),
                        labelDimensions, dockSize, dimensions, output, stream);
                    return;
                }

                float2 side = float2(gap, 8 * scale - labelDimensions.y * 0.5);
                if (pixel.x + gap + labelDimensions.x > dimensions.x - 8)
                    side.x = -gap - labelDimensions.x;
                float2 labelCorner = KeepOnScreen(pixel + side, labelDimensions, dimensions);
                if ((showA && PanelsOverlap(labelCorner, labelDimensions, cardA, pointSize, gap)) ||
                    (showB && PanelsOverlap(labelCorner, labelDimensions, cardB, pointSize, gap)))
                {
                    float arm = 0.45 * _SurveyScale;
                    float armPixels = 0.5 * dimensions.y * abs(UNITY_MATRIX_P[1][1]) * arm / max(near, -midpoint.z - arm);
                    float bottom = max(pixel.y + armPixels,
                        max(showA ? cardA.y + pointSize.y : 0, showB ? cardB.y + pointSize.y : 0));
                    float top = min(pixel.y - armPixels, min(showA ? cardA.y : dimensions.y, showB ? cardB.y : dimensions.y));
                    float y = bottom + gap;
                    if (y + labelDimensions.y > dimensions.y - 8)
                        y = top - gap - labelDimensions.y;
                    labelCorner = KeepOnScreen(float2(pixel.x - labelDimensions.x * 0.5, y), labelDimensions, dimensions);
                }
                Rectangle(labelCorner, labelDimensions, dimensions, output, stream);
            }

            float4 PointPanel(float2 uv, bool pointA, bool live, float3 position, float3 color)
            {
                float2 panel = uv * PointPanelCells;
                float4 result = float4(0.024, 0.044, 0.066, 0.89);
                if (panel.y < 0.10)
                {
                    result = float4(color, 0.94);
                }
                else if (panel.x < 3)
                {
                    float2 letter = (panel - float2(0.5, 0.7)) * 0.5 * SP_BITMAP_CELL;
                    float ink = GlyphInk(CenteredRunGlyph(uint4(pointA ? 65 : 66, 0, 0, 0), 1, SP_BITMAP_WIDTH, letter));
                    if (live)
                    {
                        float2 pixel = (panel - float2(0.32, 2.95)) * SP_BITMAP_CELL / 0.60;
                        GlyphSample glyph;
                        if (_LocaleEnabled > 0.5) glyph = LocalizedGlyph(SP_LOCAL_LIVE, pixel);
                        else glyph = CenteredRunGlyph(uint4(0x4556494cu, 0, 0, 0), 4, 4 * SP_BITMAP_WIDTH, pixel); // LIVE
                        ink = max(ink, GlyphInk(glyph));
                    }
                    result = lerp(result, float4(color, 1), ink);
                }
                else
                {
                    float2 cells = panel - float2(3.5, 0.5);
                    if (all(cells >= 0) && cells.x < 15 && cells.y < 3)
                    {
                        int row = (int)cells.y;
                        float2 pixel = float2(cells.x, frac(cells.y)) * SP_BITMAP_CELL;
                        float ink = cells.x < 1 ? GlyphInk(MakeGlyph(88 + row, pixel)) :
                            GlyphInk(RightAlignedNumber(position[row], 3, false, 15 * SP_BITMAP_WIDTH, pixel));
                        float3 tint = cells.x < 1 ? color : float3(0.96, 0.98, 1);
                        result = lerp(result, float4(tint, 1), ink);
                    }
                }
                return result;
            }

            float4 PointMarker(Overlay input)
            {
                bool pointA = input.primitive == 3;
                float3 color = pointA ? _PointAColor.rgb : _PointBColor.rgb;
                float4 marker = 0;
                if (input.extra.x == 0)
                {
                    marker = PointPanel(input.uv, pointA, input.extra.w > 0.5, input.readings.xyz, color);
                }
                else if (input.extra.x == 1)
                {
                    bool positive = input.uv.x >= input.extra.y;
                    if (input.extra.z > 0.5)
                        color = positive ? _PointBColor.rgb : _PointAColor.rgb;
                    else if (!positive)
                        color *= 0.78;
                    float across = abs(input.uv.y * 2 - 1);
                    float core = 1 - smoothstep(0.26, 0.54, across);
                    float border = 1 - smoothstep(0.61, 0.97, across);
                    marker = float4(lerp(float3(0.015, 0.021, 0.03), color, core), max(core, border * 0.9));
                }
                else
                {
                    float radius = length(input.uv * 2 - 1);
                    float core = 1 - smoothstep(0.35, 0.74, radius);
                    float border = 1 - smoothstep(0.72, 1, radius);
                    marker = float4(lerp(float3(0.015, 0.021, 0.03), lerp(color, 1, 0.75), core), border);
                }
                return marker;
            }

            float4 Frag(Overlay input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                if (input.primitive == 2)
                {
                    float across = abs(input.uv.y * 2 - 1);
                    float3 color = lerp(_PointAColor.rgb, _PointBColor.rgb, lerp(input.extra.x, input.extra.y, input.uv.x));
                    return float4(lerp(color, float3(0.02, 0.025, 0.035), smoothstep(0.29, 0.69, across)),
                        0.96 * (1 - smoothstep(0.74, 1, across)));
                }
                if (input.primitive == 3 || input.primitive == 4)
                    return PointMarker(input);

                float2 labelUv = input.uv * float2(SP_LABEL_COLUMNS + 1, SP_LABEL_ROWS + 0.8);
                float2 cells = labelUv - float2(0.5, 0.5);
                float4 panel = float4(0.024, 0.044, 0.066, 0.87);
                if (labelUv.y < 0.10)
                    return float4(lerp(_PointAColor.rgb, _PointBColor.rgb, input.uv.x), 0.92);
                if (any(cells < 0) || any(cells >= float2(SP_LABEL_COLUMNS, SP_LABEL_ROWS))) return panel;
                int row = (int)cells.y;
                float2 pixel = float2(cells.x, frac(cells.y)) * SP_BITMAP_CELL;
                GlyphSample glyph = MeasurementGlyph(row, pixel, input.readings, input.extra.x, (int)input.extra.y);
                float3 tint = cells.x < 11 ? float3(0.69, 0.83, 0.91) : float3(0.96, 0.98, 1);
                return lerp(panel, float4(tint, 1), GlyphInk(glyph));
            }
            ENDCG
        }
    }
}
