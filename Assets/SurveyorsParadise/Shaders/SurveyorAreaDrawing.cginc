#include "UnityCG.cginc"
#include "SurveyorProjection.cginc"
#include "SurveyorReadouts.cginc"
#include "SurveyorAreaData.cginc"

float _AreaCount, _AreaClosed, _AreaHint;
static const float3 Violet = float3(0.79, 0.54, 1);
static const float3 Warning = float3(1, 0.38, 0.66);
static const float2 BodyCell = float2(10, 19);
static const float BodyWidth = 296;
static const float TitleHeight = 26;

struct AreaVertex
{
    float4 position : POSITION;
    float2 role : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};
struct AreaCarrier
{
    float4 position : SV_POSITION;
    nointerpolation int role : TEXCOORD0;
    UNITY_VERTEX_OUTPUT_STEREO_EYE_INDEX
};
struct AreaPixel
{
    float4 position : SV_POSITION;
    float2 layout : TEXCOORD0;
    nointerpolation int kind : TEXCOORD1;
    nointerpolation float4 data : TEXCOORD2;
    UNITY_VERTEX_OUTPUT_STEREO
};

AreaCarrier AreaVert(AreaVertex input)
{
    AreaCarrier output;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_INITIALIZE_OUTPUT(AreaCarrier, output);
    UNITY_INITIALIZE_OUTPUT_STEREO_EYE_INDEX(output);
    output.position = UnityObjectToClipPos(input.position);
    output.role = (int)input.role.x;
    return output;
}

float3 AreaView(float3 offset)
{
    return mul(UNITY_MATRIX_V, float4(AreaData(9).xyz, 1)).xyz + mul((float3x3)UNITY_MATRIX_V, offset);
}

float3 AreaGraphPoint(int index)
{
    // Stored vertices use P1 as their origin, so a cached subdivision stays fixed as the avatar moves.
    return AreaPoint(0) + AreaState(AREA_VERTEX_CELL + index).xyz;
}

void AreaQuad(inout TriangleStream<AreaPixel> stream, float2 topLeft, float2 size, float2 dimensions,
    int kind, float4 data, float2 layout)
{
    AreaPixel output;
    UNITY_INITIALIZE_OUTPUT(AreaPixel, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
    output.kind = kind;
    output.data = data;
    [unroll]
    for (int i = 0; i < 4; i++)
    {
        float2 corner = float2(i & 1, i >> 1);
        output.position = FromPixel(topLeft + size * corner, dimensions);
        output.layout = corner * layout;
        stream.Append(output);
    }
    stream.RestartStrip();
}

#if !defined(AREA_FILL_PASS) && !defined(AREA_STROKE_PASS)
void AreaLabelQuad(inout TriangleStream<AreaPixel> stream, float2 topLeft, float2 size, float2 dimensions,
    int kind, float4 data, float2 layout, bool vr, float3 view, float3 right, float3 down)
{
    if (!vr)
    {
        AreaQuad(stream, ViewToPixel(view, dimensions) + topLeft, size, dimensions, kind, data, layout);
        return;
    }

    AreaPixel output;
    UNITY_INITIALIZE_OUTPUT(AreaPixel, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
    output.kind = kind;
    output.data = data;
    [unroll]
    for (int i = 0; i < 4; i++)
    {
        float2 corner = float2(i & 1, i >> 1);
        float2 offset = topLeft + size * corner;
        output.position = mul(UNITY_MATRIX_P, float4(view + right * offset.x + down * offset.y, 1));
        output.layout = corner * layout;
        stream.Append(output);
    }
    stream.RestartStrip();
}
#endif

void AreaStroke(inout TriangleStream<AreaPixel> stream, float3 a, float3 b, float2 dimensions, float scale, int kind)
{
    float nearPlane = max(_ProjectionParams.y + 0.001, 0.02);
    if (max(-a.z, -b.z) <= nearPlane) return;
    if (-a.z < nearPlane) a = lerp(a, b, (a.z + nearPlane) / (a.z - b.z));
    if (-b.z < nearPlane) b = lerp(b, a, (b.z + nearPlane) / (b.z - a.z));
    float2 start = ViewToPixel(a, dimensions), end = ViewToPixel(b, dimensions);
    float2 segment = end - start;
    float pixels = length(segment);
    if (pixels < 0.5) return;
    float2 normal = float2(-segment.y, segment.x) * (scale * 1.3 / pixels);
    AreaPixel output;
    UNITY_INITIALIZE_OUTPUT(AreaPixel, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
    output.kind = kind;
    [unroll]
    for (int i = 0; i < 4; i++)
    {
        output.position = FromPixel((i < 2 ? start : end) + ((i & 1) ? normal : -normal), dimensions);
        output.layout = float2(i < 2 ? 0 : pixels / scale, (i & 1) ? 1 : -1);
        stream.Append(output);
    }
    stream.RestartStrip();
}

[maxvertexcount(24)]
void AreaGeom(triangle AreaCarrier input[3], inout TriangleStream<AreaPixel> stream)
{
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input[0]);
    if (!IsSurveyCamera() || AreaData(9).w < 0.5) return;
    int role = input[0].role;
    int count = clamp((int)(_AreaCount + 0.5), 0, AREA_POINT_CAPACITY);
    bool closed = _AreaClosed > 0.5;
    float4 stats = AreaState(1), patch = AreaState(2), outline = AreaState(3);
    bool fresh = (int)outline.z == count && (outline.w > 0.5) == closed;
    int error = fresh ? (int)stats.z : 0;
    bool valid = fresh && error == 0 && patch.w > 0;
#ifdef AREA_FILL_PASS
    if (role < 1 || role > 16 || !closed || !valid) return;
    int first = (role - 1) * 6;
    int end = min(first + 6, (int)patch.w);
    AreaPixel output;
    UNITY_INITIALIZE_OUTPUT(AreaPixel, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
    [loop]
    for (int triangleIndex = first; triangleIndex < end; triangleIndex++)
    {
        int4 triangleData = (int4)AreaState(AREA_TRIANGLE_CELL + triangleIndex);
        output.kind = triangleData.w;
        [unroll]
        for (int corner = 0; corner < 3; corner++)
        {
            float3 position = AreaGraphPoint(triangleData[corner]) + float3(0, 0.012, 0);
            output.position = mul(UNITY_MATRIX_P, float4(AreaView(position), 1));
            stream.Append(output);
        }
        stream.RestartStrip();
    }
#else
    if (role == 18 || role > 20) return;
    float2 dimensions = EyeDimensions();
    float scale = max(0.8, dimensions.y / 1080);
    if (role == 19)
    {
        #ifdef AREA_STROKE_PASS
        if (!closed && count > 0)
            AreaStroke(stream, AreaView(AreaPoint(count - 1)), AreaView(0), dimensions, scale, -3);
        #endif
        return;
    }
    #ifdef AREA_STROKE_PASS
    if (closed && valid && role >= 1 && role <= 16)
    {
        int first = (role - 1) * 3;
        int end = min(first + 3, (int)AreaState(4).y);
        [loop]
        for (int segmentIndex = first; segmentIndex < end; segmentIndex++)
        {
            int2 segment = (int2)AreaState(AREA_SEGMENT_CELL + segmentIndex).xy;
            AreaStroke(stream, AreaView(AreaGraphPoint(segment.x)), AreaView(AreaGraphPoint(segment.y)), dimensions, scale, -2);
        }
    }
    #endif
    if (role == 20)
    {
        #ifndef AREA_STROKE_PASS
        int hint = _AreaHint > 0.5 ? (int)_AreaHint : error;
        if (hint == 0 && (count == 0 || closed)) return;
        float4 p = ProjectViewPlane(float2(0.27, 0.26));
        float2 center = (0.5 + p.xy / p.w * float2(0.5, -0.5 * _ProjectionParams.x)) * dimensions;
        AreaQuad(stream, center - float2(96, 13) * scale, float2(192, 26) * scale, dimensions,
            -6, float4(count, hint, 0, 0), float2(18, 1));
        #endif
        return;
    }
    if (!AreaLabelExists(role, count, closed, valid)) return;
    bool isPoint = role <= 8;
    bool isEdge = role > 8 && role < AREA_FACE_LABEL;
    int edge = role - 9;
    float3 position = AreaPoint(role - 1);
    float3 a = AreaPoint(edge), b = AreaPoint((edge + 1) % max(1, count));
    float3 anchor = position + float3(0, 0.15, 0);
    #ifdef AREA_STROKE_PASS
    if (isEdge && !valid)
    {
        int kind = error == 3 && (outline.x == edge + 1 || outline.y == edge + 1) ? -4 : -2;
        AreaStroke(stream, AreaView(a), AreaView(b), dimensions, scale, kind);
    }
    if (isPoint)
    {
        float3 tip = AreaView(position);
        if (-tip.z > _ProjectionParams.y)
            AreaQuad(stream, ViewToPixel(tip, dimensions) - 6 * scale, 12 * scale, dimensions, -5, 0, 1);
        AreaStroke(stream, tip, AreaView(anchor), dimensions, scale * 0.45, -2);
    }
    #else
    if (isEdge) anchor = AreaEdgeLabelPosition(edge, count, closed);
    if (role == AREA_FACE_LABEL)
        anchor = AreaPoint(0) + patch.xyz + float3(0, 0.24, 0);

    float3 view = AreaView(anchor);
    if (-view.z <= max(_ProjectionParams.y, 0.02)) return;
    float4 observer = AreaData(10);
    bool vr = observer.w > 0.5;
    float3 right = 0, down = 0;
    if (vr)
    {
        float3 towardLabel = anchor - observer.xyz;
        float distanceToLabel = length(towardLabel);
        if (distanceToLabel < 0.001) return;
        float3 worldRight, worldUp;
        AreaLabelAxes(towardLabel / distanceToLabel, worldRight, worldUp);
        float verticalFocalScale = abs(UNITY_MATRIX_P[1][1]);
        #if defined(USING_STEREO_MATRICES)
            verticalFocalScale = abs((unity_StereoMatrixP[0][1][1] + unity_StereoMatrixP[1][1][1]) * 0.5);
        #endif
        // Match the original angular scale with one world-space quad shared by both eyes.
        float metersPerPixel = 2 * distanceToLabel / (dimensions.y * verticalFocalScale);
        right = mul((float3x3)UNITY_MATRIX_V, worldRight * metersPerPixel);
        down = mul((float3x3)UNITY_MATRIX_V, -worldUp * metersPerPixel);
    }
    float4 focus = AreaState(0);
    float opening = (int)focus.x == role ? smoothstep(0, 1, focus.y) : 0;
    int columns = isPoint ? 2 : (isEdge ? 5 : 6);
    float2 titleSize = float2(columns * 10 + 14, TitleHeight) * scale;
    float2 top = -titleSize * 0.5;
    float4 values = 0;
    if (isPoint) values.xyz = AreaData(9).xyz + position;
    if (isEdge)
    {
        float3 delta = b - a;
        float horizontal = length(delta.xz);
        values = float4(horizontal, length(delta), delta.y,
            horizontal > 0.00001 ? DisplayBearing(SurveyorYaw(delta)) : -999);
    }
    if (role == AREA_FACE_LABEL) values = float4(stats.w, stats.xy, AreaState(4).x);
    if (opening > 0)
    {
        int rows = AreaLabelRows(role, role == AREA_FACE_LABEL ? (int)values.w : 0);
        float2 size = float2(BodyWidth, rows * BodyCell.y + 10) * scale;
        AreaLabelQuad(stream, float2(-size.x * 0.5, top.y + titleSize.y),
            float2(size.x, size.y * opening), dimensions, 100 + role, values, float2(1, opening), vr, view, right, down);
    }
    AreaLabelQuad(stream, top, titleSize, dimensions, role, float4(count, 0, 0, 0), 1, vr, view, right, down);
    #endif
#endif
}

GlyphSample AreaTitle(int label, float width, int count, float2 pixel)
{
    if (label <= 8)
        return CenteredRunGlyph(uint4(80u | ((uint)(48 + label) << 8), 0, 0, 0), 2, width, pixel);
    if (label == AREA_FACE_LABEL)
    {
        if (_LocaleEnabled > 0.5) return LocalizedGlyph(SP_LOCAL_AREA_TITLE, pixel);
        return CenteredRunGlyph(uint4(0x41455241u, 0x20203120u, 0, 0), 6, width, pixel); // AREA 1
    }
    int start = label - 8;
    int end = (start % max(1, count)) + 1;
    uint word = 0x502d0050u | ((uint)(48 + start) << 8);
    return CenteredRunGlyph(uint4(word, 48 + end, 0, 0), 5, width, pixel);
}

GlyphSample AreaStatus(float2 pixel, int count, int error)
{
    const int width = 18 * SP_BITMAP_WIDTH;
    if (error < 1 || error > 5)
    {
        uint word = (uint)(48 + count) | (47u << 8) | (56u << 16);
        return CenteredRunGlyph(uint4(word, 0, 0, 0), 3, width, pixel);
    }
    if (_LocaleEnabled > 0.5)
    {
        static const int localMessages[5] =
        {
            SP_LOCAL_NEED_POINTS, SP_LOCAL_DUPLICATE, SP_LOCAL_OVERLAP, SP_LOCAL_DEGENERATE, SP_LOCAL_POINT_LIMIT
        };
        return LocalizedGlyph(localMessages[error - 1], pixel);
    }
    static const uint4 messages[5] =
    {
        uint4(0x4445454eu, 0x50203320u, 0x544e494fu, 0x20202053u), // NEED 3 POINTS
        uint4(0x4c505544u, 0x54414349u, 0x4f502045u, 0x20544e49u), // DUPLICATE POINT
        uint4(0x5245564fu, 0x2050414cu, 0, 0),                    // OVERLAP
        uint4(0x45474544u, 0x4152454eu, 0x20204554u, 0),          // DEGENERATE
        uint4(0x4f502038u, 0x20544e49u, 0x494d494cu, 0x20202054u)  // 8 POINT LIMIT
    };
    static const int lengths[5] = { 13, 15, 7, 10, 13 };
    return CenteredRunGlyph(messages[error - 1], lengths[error - 1], width, pixel);
}

GlyphSample AreaDetail(int label, int row, float2 pixel, float4 data)
{
    if (label >= 9 && label <= 16) return MeasurementGlyph(row, pixel, data, 0, 0);
    if (label <= 8)
    {
        if (pixel.x < 3 * SP_BITMAP_WIDTH)
            return RunGlyph(uint4((uint)(88 + row) | (58u << 8), 0, 0, 0), 2, pixel);
        return RightAlignedNumber(data[row], 3, false, 20 * SP_BITMAP_WIDTH, pixel);
    }
    if (pixel.x < 11 * SP_BITMAP_WIDTH)
    {
        if (_LocaleEnabled > 0.5)
        {
            static const int readings[5] =
            {
                SP_LOCAL_SURFACE_AREA, SP_LOCAL_PROJECTED_AREA, SP_LOCAL_PERIMETER, SP_LOCAL_POINTS, SP_LOCAL_REGIONS
            };
            return LocalizedGlyph(readings[row], pixel);
        }
        if (row == 0) return RunGlyph(uint4(0x41204433u, 0x00616572u, 0, 0), 7, pixel); // 3D Area
        if (row == 1) return RunGlyph(uint4(0x6a6f7250u, 0x65746365u, 0x72412064u, 0x00006165u), 14, pixel); // Projected Area
        if (row == 2) return RunGlyph(uint4(0x69726550u, 0x6574656du, 0x20202072u, 0), 9, pixel);
        if (row == 3) return RunGlyph(uint4(0x6e696f50u, 0x20207374u, 0, 0), 6, pixel);
        return RunGlyph(uint4(0x69676552u, 0x20736e6fu, 0, 0), 7, pixel);
    }
    const int numberRight = 22 * SP_BITMAP_WIDTH;
    if (pixel.x < numberRight)
    {
        float number = row < 3 ? data[row] : (row == 3 ? (int)(_AreaCount + 0.5) : data.w);
        return RightAlignedNumber(number, row < 3 ? 2 : 0, false, numberRight, pixel);
    }
    if (row >= 3) return EmptyGlyph();
    pixel.x -= numberRight + GlyphAdvance(32);
    return RunGlyph(uint4(109u | ((uint)SP_SQUARED << 8), 0, 0, 0), row < 2 ? 2 : 1, pixel);
}

float4 AreaFrag(AreaPixel input) : SV_Target
{
#ifdef AREA_FILL_PASS
    float shade = ((input.kind - 1) % 3) * 0.5;
    return float4(lerp(float3(0.50, 0.22, 0.82), float3(0.70, 0.36, 0.93), shade), 0.29);
#else
    int kind = input.kind;
    if (kind == -5)
    {
        float2 p = abs(input.layout - 0.5);
        float alpha = max(1 - smoothstep(0.045, 0.105, abs(p.x + p.y - 0.35)),
            1 - smoothstep(0.06, 0.13, max(p.x, p.y)));
        return float4(Violet, alpha);
    }
    if (kind >= -4 && kind <= -2)
    {
        if (kind == -3) clip(0.54 - frac(input.layout.x / 15));
        return float4(kind == -4 ? Warning : Violet,
            (kind == -3 ? 0.62 : 0.93) * (1 - smoothstep(0.45, 1, abs(input.layout.y))));
    }
    if (kind == -6)
    {
        float2 uv = float2(input.layout.x, (input.layout.y * 26 - 4) / 18);
        float ink = GlyphInk(AreaStatus(uv * SP_BITMAP_CELL, (int)input.data.x, (int)input.data.y));
        return lerp(float4(0.065, 0.037, 0.092, 0.84),
            float4(input.data.y > 0 ? Warning : Violet, 1), ink);
    }
    if (kind < 100)
    {
        int columns = kind <= 8 ? 2 : (kind <= 16 ? 5 : 6);
        float2 uv = float2((input.layout.x * (columns * 10 + 14) - 7) / 10, (input.layout.y * TitleHeight - 4) / 18);
        float ink = uv.x >= 0 && uv.x < columns && uv.y >= 0 && uv.y < 1 ?
            GlyphInk(AreaTitle(kind, columns * SP_BITMAP_WIDTH, (int)input.data.x, uv * SP_BITMAP_CELL)) : 0;
        float2 border = min(input.layout, 1 - input.layout);
        return lerp(float4(0.073, 0.042, 0.105, 0.92), float4(Violet, 1),
            max(ink, (border.x < 0.015 || border.y < 0.055) ? 0.95 : 0));
    }
    int label = kind - 100;
    int rows = AreaLabelRows(label, label == AREA_FACE_LABEL ? (int)input.data.w : 0);
    float2 uv = (input.layout * float2(BodyWidth, rows * BodyCell.y + 10) - float2(8, 5)) / BodyCell;
    float fade = smoothstep(0.12, 0.85, AreaState(0).y);
    float ink = 0;
    if (uv.y >= 0 && uv.y < rows && uv.x >= 0 && uv.x < 28)
    {
        int row = (int)uv.y;
        float2 pixel = float2(uv.x, frac(uv.y)) * SP_BITMAP_CELL;
        ink = GlyphInk(AreaDetail(label, row, pixel, input.data)) * fade;
    }
    float border = min(input.layout.x, 1 - input.layout.x) < 0.009 ? 0.6 : 0;
    return lerp(float4(0.052, 0.029, 0.08, 0.97 * fade), float4(0.93, 0.86, 1, fade), max(ink, border));
#endif
}
