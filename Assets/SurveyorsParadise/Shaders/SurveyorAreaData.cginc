#ifndef SURVEYOR_AREA_DATA_INCLUDED
#define SURVEYOR_AREA_DATA_INCLUDED

#define AREA_POINT_CAPACITY 8
#define AREA_DATA_WIDTH 16
// Eight edges can have at most twenty pairwise non-neighbor contacts. Each contact splits two edges.
#define AREA_MAX_VERTICES 28
#define AREA_MAX_SEGMENTS 48
#define AREA_MAX_HALF_EDGES (2 * AREA_MAX_SEGMENTS)
#define AREA_MAX_TRIANGLES AREA_MAX_HALF_EDGES
#define AREA_VERTEX_CELL 5
#define AREA_TRIANGLE_CELL (AREA_VERTEX_CELL + AREA_MAX_VERTICES)
#define AREA_SEGMENT_CELL (AREA_TRIANGLE_CELL + AREA_MAX_TRIANGLES)
#define AREA_STATUS_WIDTH (AREA_SEGMENT_CELL + AREA_MAX_SEGMENTS)
#define AREA_FACE_LABEL 17

sampler2D _AreaData;
sampler2D _AreaState;

// Capture cells: eight world-axis offsets, controls, frame origin, eye offset and VR mode, forward and right.
// Update cells: gaze, measurements (projected area, horizontal perimeter, error, surface area),
// label offset, outline status, counts, vertices, triangles and segments.
float4 AreaData(int column)
{
    return tex2Dlod(_AreaData, float4((column + 0.5) / AREA_DATA_WIDTH, 0.5, 0, 0));
}

float4 AreaState(int column)
{
    return tex2Dlod(_AreaState, float4((column + 0.5) / AREA_STATUS_WIDTH, 0.5, 0, 0));
}

float3 AreaPoint(int index)
{
    return AreaData(clamp(index, 0, AREA_POINT_CAPACITY - 1)).xyz;
}

float CrossXZ(float2 a, float2 b)
{
    return a.x * b.y - a.y * b.x;
}

float TurnXZ(float2 a, float2 b, float2 c)
{
    return CrossXZ(b - a, c - a);
}

float3 AreaCentroid(float3 a, float3 b, float3 c)
{
    return a + ((b - a) + (c - a)) / 3;
}

bool AreaLabelExists(int id, int count, bool closed, bool valid)
{
    if (id >= 1 && id <= 8) return id <= count;
    if (id >= 9 && id <= 16) return id - 9 < count - (closed ? 0 : 1);
    return id == AREA_FACE_LABEL && closed && valid;
}

int AreaLabelRows(int id, int regions)
{
    if (id == AREA_FACE_LABEL) return regions > 1 ? 5 : 4;
    return id > AREA_POINT_CAPACITY ? 4 : 3;
}

void AreaLabelAxes(float3 towardLabel, out float3 right, out float3 up)
{
    // Use world up to remove head roll, including when the observer looks down at the label.
    float3 horizontal = float3(towardLabel.z, 0, -towardLabel.x);
    float lengthSquared = dot(horizontal, horizontal);
    right = lengthSquared > 0.000001 ? horizontal * rsqrt(lengthSquared) : float3(1, 0, 0);
    up = normalize(cross(towardLabel, right));
}

float3 AreaEdgeLabelPosition(int edge, int count, bool closed)
{
    float3 a = AreaPoint(edge), b = AreaPoint((edge + 1) % count);
    float3 center = a + (b - a) * 0.5;
    if (closed)
    {
        [loop]
        for (int other = 0; other < count; other++)
        {
            if (other == edge) continue;
            float3 c = AreaPoint(other), d = AreaPoint((other + 1) % count);
            float3 separation = center - (c + (d - c) * 0.5);
            float tolerance = max(0.05, min(length(b - a), length(d - c)) * 0.015);
            if (dot(separation, separation) < tolerance * tolerance)
            {
                // Two crossed edges can share a midpoint. Keep both names on their respective edges.
                center = a + (b - a) * 0.37;
                break;
            }
        }
    }
    return center + float3(0, 0.10, 0);
}

float3 AreaLabelPosition(int id, float3 points[AREA_POINT_CAPACITY], int count, bool closed, float3 interior)
{
    if (id <= 8) return points[id - 1] + float3(0, 0.15, 0);
    if (id == AREA_FACE_LABEL) return interior + float3(0, 0.24, 0);
    return AreaEdgeLabelPosition(id - 9, count, closed);
}

#endif
