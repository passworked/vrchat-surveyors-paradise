#ifndef SURVEYOR_AREA_SUBDIVISION_INCLUDED
#define SURVEYOR_AREA_SUBDIVISION_INCLUDED

static const float AreaPositionTolerance = 0.00001;
static const float AreaTurnTolerance = 0.0000001;

struct AreaSubdivision
{
    int vertexCount;
    int triangleCount;
    int segmentCount;
    int regionCount;
    int2 overlap;
    float projectedArea;
    float surfaceArea;
    float perimeter;
    float largestTriangle;
    float3 labelOffset;
};

// Returns 1 for an isolated contact, 2 for collinear overlap, or 0 for disjoint segments.
int AreaSegmentContact(float2 a, float2 b, float2 c, float2 d, out float2 parameters)
{
    parameters = 0;
    if (any(max(a, b) < min(c, d) - AreaPositionTolerance) ||
        any(max(c, d) < min(a, b) - AreaPositionTolerance)) return 0;
    float2 ab = b - a, cd = d - c;
    float abLength = length(ab), cdLength = length(cd);
    float determinant = CrossXZ(ab, cd);
    if (abs(determinant) <= AreaTurnTolerance)
    {
        if (abs(CrossXZ(ab, c - a)) > AreaPositionTolerance * abLength ||
            abs(CrossXZ(ab, d - a)) > AreaPositionTolerance * abLength) return 0;
        float2 ontoAB = float2(dot(c - a, ab), dot(d - a, ab)) / abLength;
        float overlap = min(abLength, max(ontoAB.x, ontoAB.y)) - max(0, min(ontoAB.x, ontoAB.y));
        return overlap > AreaPositionTolerance ? 2 : 0;
    }
    float2 t = float2(CrossXZ(c - a, cd), CrossXZ(c - a, ab)) / determinant;
    float2 tolerance = AreaPositionTolerance / float2(abLength, cdLength);
    if (any(t < -tolerance) || any(t > 1 + tolerance)) return 0;
    parameters = saturate(t);
    return 1;
}

int AreaEndpoint(float2 a, float2 b, float t, int start, int end)
{
    float tolerance = AreaPositionTolerance / length(b - a);
    if (t <= tolerance) return start;
    if (t >= 1 - tolerance) return end;
    return -1;
}

// Offsets at a junction share one elevation. At an existing point its recorded Y takes priority.
void AreaIncludeHeight(int node, int edge, float height, inout float3 vertices[AREA_MAX_VERTICES],
    inout uint contributors[AREA_MAX_VERTICES])
{
    uint bit = 1u << edge;
    if ((contributors[node] & bit) == 0)
    {
        contributors[node] |= bit;
        vertices[node] += float3(0, height, 0);
    }
}

int AreaBuildSegments(float3 points[AREA_POINT_CAPACITY], int count, inout AreaSubdivision shape,
    out float3 vertices[AREA_MAX_VERTICES], out int2 segments[AREA_MAX_SEGMENTS])
{
    int contacts[AREA_POINT_CAPACITY * AREA_POINT_CAPACITY];
    uint contributors[AREA_MAX_VERTICES];
    [loop]
    for (int cell = 0; cell < AREA_POINT_CAPACITY * AREA_POINT_CAPACITY; cell++) contacts[cell] = -1;
    [loop]
    for (int vertex = 0; vertex < AREA_MAX_VERTICES; vertex++) contributors[vertex] = 0;
    shape.vertexCount = count;
    [loop]
    for (int pointId = 0; pointId < count; pointId++) vertices[pointId] = points[pointId] - points[0];

    bool hasTurn = false;
    [loop]
    for (int i = 0; i < count; i++)
    {
        float2 a = vertices[i].xz;
        float2 b = vertices[(i + 1) % count].xz;
        shape.perimeter += length(b - a);
        hasTurn = hasTurn || abs(TurnXZ(0, vertices[1].xz, a)) > AreaTurnTolerance;
        [loop]
        for (int j = i + 1; j < count; j++)
        {
            float2 distance = a - vertices[j].xz;
            if (dot(distance, distance) <= AreaPositionTolerance * AreaPositionTolerance) return 2;
        }
    }
    if (!hasTurn) return 4;

    [loop]
    for (int edge = 0; edge < count; edge++)
    {
        int end = (edge + 1) % count;
        float3 a = vertices[edge], b = vertices[end];
        [loop]
        for (int other = edge + 1; other < count; other++)
        {
            int otherEnd = (other + 1) % count;
            float3 c = vertices[other], d = vertices[otherEnd];
            float2 t;
            int contact = AreaSegmentContact(a.xz, b.xz, c.xz, d.xz, t);
            if (contact == 2)
            {
                shape.overlap = int2(edge + 1, other + 1);
                return 3;
            }
            if (contact == 0 || end == other || otherEnd == edge) continue;

            int node = max(AreaEndpoint(a.xz, b.xz, t.x, edge, end),
                AreaEndpoint(c.xz, d.xz, t.y, other, otherEnd));
            float3 onAB = lerp(a, b, t.x), onCD = lerp(c, d, t.y);
            if (node < 0)
            {
                float2 intersection = (onAB.xz + onCD.xz) * 0.5;
                // Reuse one node at a T-junction or where several edges cross at the same location.
                [loop]
                for (int candidate = 0; candidate < shape.vertexCount; candidate++)
                {
                    float2 distance = intersection - vertices[candidate].xz;
                    if (dot(distance, distance) <= AreaPositionTolerance * AreaPositionTolerance)
                    {
                        node = candidate;
                        break;
                    }
                }
                if (node < 0)
                {
                    if (shape.vertexCount >= AREA_MAX_VERTICES) return 4;
                    node = shape.vertexCount++;
                    vertices[node] = float3(intersection.x, 0, intersection.y);
                }
            }
            if (node >= count)
            {
                AreaIncludeHeight(node, edge, onAB.y, vertices, contributors);
                AreaIncludeHeight(node, other, onCD.y, vertices, contributors);
            }
            contacts[edge * AREA_POINT_CAPACITY + other] = node;
            contacts[other * AREA_POINT_CAPACITY + edge] = node;
        }
    }
    [loop]
    for (int node = count; node < shape.vertexCount; node++)
        vertices[node] *= float3(1, rcp((float)max(1u, countbits(contributors[node]))), 1);

    [loop]
    for (int edgeId = 0; edgeId < count; edgeId++)
    {
        int endId = (edgeId + 1) % count;
        float2 origin = vertices[edgeId].xz;
        float2 direction = vertices[endId].xz - origin;
        int order[AREA_POINT_CAPACITY];
        order[0] = edgeId;
        order[1] = endId;
        int orderedCount = 2;
        [loop]
        for (int otherId = 0; otherId < count; otherId++)
        {
            int split = contacts[edgeId * AREA_POINT_CAPACITY + otherId];
            if (split < 0 || split == edgeId || split == endId) continue;
            float cut = dot(vertices[split].xz - origin, direction);
            int insert = 1;
            [loop]
            for (; insert < orderedCount - 1; insert++)
            {
                int previous = order[insert];
                if (previous == split || cut < dot(vertices[previous].xz - origin, direction)) break;
            }
            if (order[insert] == split) continue;
            if (orderedCount >= AREA_POINT_CAPACITY) return 4;
            [loop]
            for (int slot = orderedCount; slot > insert; slot--) order[slot] = order[slot - 1];
            order[insert] = split;
            orderedCount++;
        }
        [loop]
        for (int segment = 0; segment + 1 < orderedCount; segment++)
        {
            if (shape.segmentCount >= AREA_MAX_SEGMENTS) return 4;
            segments[shape.segmentCount++] = int2(order[segment], order[segment + 1]);
        }
    }
    return 0;
}

// Ear clipping also walks outlines that touch themselves at a shared graph vertex.
bool AreaFillRegion(inout AreaSubdivision shape, float3 vertices[AREA_MAX_VERTICES],
    inout int4 triangles[AREA_MAX_TRIANGLES], inout int ring[AREA_MAX_HALF_EDGES], int remaining, float twiceArea)
{
    float filled = 0;
    [loop]
    for (int step = 0; step < AREA_MAX_HALF_EDGES - 2 && remaining >= 3; step++)
    {
        int ear = -1, flat = -1;
        int3 corners = 0;
        float triangleTurn = 0;
        [loop]
        for (int index = 0; index < remaining; index++)
        {
            int previous = index == 0 ? remaining - 1 : index - 1;
            int next = index + 1 == remaining ? 0 : index + 1;
            int3 ids = int3(ring[previous], ring[index], ring[next]);
            float2 a = vertices[ids.x].xz, b = vertices[ids.y].xz, c = vertices[ids.z].xz;
            float turn = TurnXZ(a, b, c);
            if (abs(turn) <= AreaTurnTolerance && (ids.x == ids.z || dot(b - a, b - c) <= 0)) flat = index;
            if (turn <= AreaTurnTolerance) continue;

            bool occupied = false;
            [loop]
            for (int node = 0; node < remaining; node++)
            {
                int id = ring[node];
                if (any(ids == id)) continue;
                float2 q = vertices[id].xz;
                if (TurnXZ(a, b, q) >= 0 && TurnXZ(b, c, q) >= 0 && TurnXZ(c, a, q) >= 0)
                {
                    occupied = true;
                    break;
                }
            }
            if (occupied) continue;
            ear = index;
            corners = ids;
            triangleTurn = turn;
            break;
        }
        if (ear >= 0)
        {
            if (shape.triangleCount >= AREA_MAX_TRIANGLES) return false;
            triangles[shape.triangleCount++] = int4(corners, shape.regionCount);
            float3 a = vertices[corners.x];
            float3 b = vertices[corners.y];
            float3 c = vertices[corners.z];
            shape.surfaceArea += 0.5 * length(cross(b - a, c - a));
            filled += triangleTurn;
            if (triangleTurn > shape.largestTriangle + max(triangleTurn, shape.largestTriangle) * 0.0001)
            {
                shape.largestTriangle = triangleTurn;
                shape.labelOffset = AreaCentroid(a, b, c);
            }
        }
        else
        {
            if (flat < 0) return false;
            ear = flat;
        }
        [loop]
        for (int shift = ear; shift + 1 < remaining; shift++) ring[shift] = ring[shift + 1];
        remaining--;
    }
    return abs(filled - twiceArea) <= max(AreaTurnTolerance, twiceArea * 0.0001);
}

int AreaBuildSubdivision(float3 points[AREA_POINT_CAPACITY], int count, out AreaSubdivision shape,
    out float3 vertices[AREA_MAX_VERTICES], out int4 triangles[AREA_MAX_TRIANGLES], out int2 segments[AREA_MAX_SEGMENTS])
{
    shape = (AreaSubdivision)0;
    if (count < 3) return 1;
    int error = AreaBuildSegments(points, count, shape, vertices, segments);
    if (error != 0) return error;
    const float fullTurn = 6.283185307;
    int first[AREA_MAX_VERTICES];
    int sibling[AREA_MAX_HALF_EDGES];
    float angle[AREA_MAX_HALF_EDGES];
    int next[AREA_MAX_HALF_EDGES];
    int visited[AREA_MAX_HALF_EDGES];
    int edgeCount = shape.segmentCount * 2;
    [loop]
    for (int vertex = 0; vertex < shape.vertexCount; vertex++) first[vertex] = -1;
    [loop]
    for (int edge = 0; edge < edgeCount; edge++)
    {
        int2 nodes = segments[edge >> 1];
        if ((edge & 1) != 0) nodes = nodes.yx;
        float2 direction = (vertices[nodes.y] - vertices[nodes.x]).xz;
        angle[edge] = atan2(direction.y, direction.x);
        sibling[edge] = first[nodes.x];
        first[nodes.x] = edge;
        visited[edge] = 0;
    }

    // At each junction, the clockwise successor from the reverse edge keeps the face to our left.
    [loop]
    for (int incoming = 0; incoming < edgeCount; incoming++)
    {
        int2 pair = segments[incoming >> 1];
        int destination = (incoming & 1) == 0 ? pair.y : pair.x;
        int reverse = incoming ^ 1;
        int successor = reverse;
        float smallest = fullTurn;
        [loop]
        for (int outgoing = first[destination]; outgoing >= 0; outgoing = sibling[outgoing])
        {
            if (outgoing == reverse) continue;
            float clockwise = angle[reverse] - angle[outgoing];
            if (clockwise <= 0) clockwise += fullTurn;
            if (clockwise < smallest)
            {
                successor = outgoing;
                smallest = clockwise;
            }
        }
        next[incoming] = successor;
    }

    int ring[AREA_MAX_HALF_EDGES];
    [loop]
    for (int start = 0; start < edgeCount; start++)
    {
        if (visited[start] != 0) continue;
        int edge = start;
        int length = 0;
        int2 basePair = segments[start >> 1];
        float2 origin = vertices[(start & 1) == 0 ? basePair.x : basePair.y].xz;
        float twiceArea = 0;
        [loop]
        for (int step = 0; step < edgeCount; step++)
        {
            if (visited[edge] != 0) break;
            visited[edge] = 1;
            int2 nodes = segments[edge >> 1];
            if ((edge & 1) != 0) nodes = nodes.yx;
            ring[length++] = nodes.x;
            twiceArea += CrossXZ(vertices[nodes.x].xz - origin, vertices[nodes.y].xz - origin);
            edge = next[edge];
        }
        if (edge != start) return 4;
        if (length < 3 || twiceArea <= AreaTurnTolerance) continue;
        shape.regionCount++;
        shape.projectedArea += 0.5 * twiceArea;
        if (!AreaFillRegion(shape, vertices, triangles, ring, length, twiceArea)) return 4;
    }
    return shape.regionCount > 0 && shape.triangleCount > 0 ? 0 : 4;
}

#endif
