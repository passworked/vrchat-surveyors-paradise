Shader "Surveyors Paradise/Area Update"
{
    Properties { [HideInInspector] _AreaData ("Coordinates", 2D) = "black" {} }
    SubShader
    {
        Cull Off ZWrite Off ZTest Always
        Pass
        {
            CGPROGRAM
            #pragma target 4.5
            #pragma vertex CustomRenderTextureVertexShader
            #pragma fragment UpdateArea
            #include "UnityCustomRenderTexture.cginc"
            #include "SurveyorAreaData.cginc"
            #include "SurveyorAreaSubdivision.cginc"

            float4 PreviousAreaCell(int cell)
            {
                return tex2Dlod(_SelfTexture2D, float4((cell + 0.5) / AREA_STATUS_WIDTH, 0.5, 0, 0));
            }

            float4 Focus(float3 points[AREA_POINT_CAPACITY], int count, bool closed, bool valid, float3 interior, int regions)
            {
                const float acquireCosine = 0.99955; // About 1.7 degrees around the title.
                const float retainCosine = 0.99945;
                const float releaseDelay = 0.09;
                float4 previous = PreviousAreaCell(0);
                int owner = (int)previous.x;
                float opening = saturate(previous.y);
                float dwell = previous.z;
                int pending = (int)previous.w;
                float3 eye = AreaData(10).xyz, forward = AreaData(11).xyz, right = AreaData(12).xyz;
                float3 up = cross(forward, right);
                float dt = clamp(unity_DeltaTime.x, 0, 0.05);
                if (count == 0 || AreaData(8).w < 0.5) return 0;

                if (owner != 0 && AreaLabelExists(owner, count, closed, valid))
                {
                    float3 toTitle = AreaLabelPosition(owner, points, count, closed, interior) - eye;
                    float depth = dot(toTitle, forward);
                    float x = dot(toTitle, right), y = dot(toTitle, up);
                    float3 direction = normalize(toTitle);
                    bool title = dot(direction, forward) >= retainCosine;
                    // Keep the open card readable without reserving space above or far below it.
                    float cardDepth = 0.101 + (AreaLabelRows(owner, regions) - 3) * 0.027;
                    float bottom = 0.021 + cardDepth * smoothstep(0, 1, opening);
                    bool body = opening > 0 && depth > 0 && abs(x) <= 0.19 * depth &&
                        y >= 0.010 * depth && y <= bottom * depth;
                    if (title || body)
                    {
                        dwell = 0;
                        opening = min(1, opening + dt / 0.18);
                    }
                    else
                    {
                        dwell += dt;
                        if (dwell >= releaseDelay) opening = max(0, opening - dt / 0.14);
                        if (opening <= 0 && dwell >= releaseDelay) return 0;
                    }
                    return float4(owner, opening, dwell, 0);
                }

                if (owner != 0) { dwell = 0; pending = 0; }
                int candidate = 0;
                float best = acquireCosine;
                [loop]
                for (int id = 1; id <= AREA_FACE_LABEL; id++)
                {
                    if (!AreaLabelExists(id, count, closed, valid)) continue;
                    float3 toward = AreaLabelPosition(id, points, count, closed, interior) - eye;
                    if (dot(toward, toward) <= 0.0016) continue;
                    float score = dot(normalize(toward), forward);
                    if (score > best) { best = score; candidate = id; }
                }
                if (candidate == 0) return 0;
                dwell = candidate == pending ? dwell + dt : dt;
                return dwell >= 0.12 ? float4(candidate, min(1, dt / 0.18), 0, 0) : float4(0, 0, dwell, candidate);
            }

            float4 UpdateArea(v2f_customrendertexture input) : SV_Target
            {
                int cell = min(AREA_STATUS_WIDTH - 1, (int)(input.globalTexcoord.x * AREA_STATUS_WIDTH));
                float4 controls = AreaData(8);
                int count = clamp((int)(controls.x + 0.5), 0, AREA_POINT_CAPACITY);
                bool closed = controls.y > 0.5;
                if (count == 0) return 0;
                float4 previous = PreviousAreaCell(3);
                bool cached = closed && previous.w > 0.5 && (int)previous.z == count;
                if (cached && cell != 0) return PreviousAreaCell(cell);
                if (!closed && cell != 0) return cell == 3 ? float4(0, 0, count, 0) : 0;

                float3 points[AREA_POINT_CAPACITY];
                [unroll]
                for (int i = 0; i < AREA_POINT_CAPACITY; i++) points[i] = AreaPoint(i);
                if (!closed) return Focus(points, count, false, false, 0, 0);
                if (cached)
                {
                    float4 label = PreviousAreaCell(2);
                    return Focus(points, count, true, label.w > 0, points[0] + label.xyz, (int)PreviousAreaCell(4).x);
                }

                // All points are locked by this state. Only rebuild when the user closes a new outline.
                AreaSubdivision shape;
                float3 vertices[AREA_MAX_VERTICES];
                int4 triangles[AREA_MAX_TRIANGLES];
                int2 segments[AREA_MAX_SEGMENTS];
                int error = AreaBuildSubdivision(points, count, shape, vertices, triangles, segments);
                if (cell == 0) return Focus(points, count, true, error == 0, points[0] + shape.labelOffset, shape.regionCount);
                if (cell == 1) return float4(error == 0 ? shape.projectedArea : 0, shape.perimeter,
                    error, error == 0 ? shape.surfaceArea : 0);
                if (cell == 3) return float4(shape.overlap, count, 1);
                if (error != 0) return 0;
                if (cell == 2) return float4(shape.labelOffset, shape.triangleCount);
                if (cell == 4) return float4(shape.regionCount, shape.segmentCount, shape.vertexCount, 0);
                if (cell < AREA_TRIANGLE_CELL)
                    return cell - AREA_VERTEX_CELL < shape.vertexCount ? float4(vertices[cell - AREA_VERTEX_CELL], 0) : 0;
                if (cell < AREA_SEGMENT_CELL)
                    return cell - AREA_TRIANGLE_CELL < shape.triangleCount ? triangles[cell - AREA_TRIANGLE_CELL] : 0;
                return cell - AREA_SEGMENT_CELL < shape.segmentCount ? float4(segments[cell - AREA_SEGMENT_CELL], 0, 0) : 0;
            }
            ENDCG
        }
    }
}
