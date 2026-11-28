#ifndef SURVEYOR_GLYPHS_INCLUDED
#define SURVEYOR_GLYPHS_INCLUDED

#include "SurveyorLocalLabelRows.cginc"

sampler2D _Atlas;
sampler2D _LocaleLabels;
float _LocaleEnabled;

static const int SP_DEGREE = 127;
static const int SP_DELTA = 128;
static const int SP_DASH = 129;
static const int SP_SQUARED = 130;
static const int SP_LOCAL_GLYPH = 256;
static const float SP_RAD_TO_DEG = 57.295779513;
static const float2 SP_BITMAP_CELL = float2(SP_BITMAP_WIDTH, SP_BITMAP_HEIGHT);

int LocalizedGlyph(int row, int column)
{
    if (column < 0 || column >= SP_LOCAL_COLUMNS) return 32;
    return SP_LOCAL_GLYPH + row * SP_LOCAL_COLUMNS + column;
}

int GlyphFromLabel(uint4 label, int column)
{
    uint slot = (uint)clamp(column, 0, 15);
    uint word = slot < 4u ? label.x : (slot < 8u ? label.y : (slot < 12u ? label.z : label.w));
    return column == (int)slot ? (int)((word >> ((slot & 3u) * 8u)) & 255u) : 32;
}

uint PowerOfTen(int exponent)
{
    static const uint powers[10] =
    {
        1u, 10u, 100u, 1000u, 10000u, 100000u, 1000000u, 10000000u, 100000000u, 1000000000u
    };
    return powers[clamp(exponent, 0, 9)];
}

int NumberGlyph(float value, int column, int width, int decimals, bool signedValue)
{
    if (column < 0 || column >= width) return 32;

    float magnitude = min(abs(value), 99999992.0);
    uint whole = (uint)floor(magnitude);
    uint scale = PowerOfTen(decimals);
    uint fraction = (uint)floor(frac(magnitude) * scale + 0.5);
    if (fraction >= scale)
    {
        whole++;
        fraction = 0u;
    }

    int right = width - 1 - column;
    if (right < decimals) return 48 + (fraction / PowerOfTen(right)) % 10u;
    if (decimals > 0 && right == decimals) return 46;
    int place = right - decimals - (decimals > 0 ? 1 : 0);
    uint divisor = PowerOfTen(place);
    if (place == 0 || whole >= divisor) return 48 + (whole / divisor) % 10u;
    if (place == 1 || whole >= divisor / 10u)
    {
        if (value < 0 && (whole != 0u || fraction != 0u)) return 45;
        if (signedValue) return 43;
    }
    return 32;
}

float GlyphInk(int glyph, float2 cellUv)
{
    if (glyph >= SP_LOCAL_GLYPH)
    {
        // One row stores the whole translated label. Sample across cell boundaries so CJK characters
        // can use their natural width while the numeric columns keep their original positions.
        if (cellUv.y < 0 || cellUv.y >= 1) return 0;
        int cell = glyph - SP_LOCAL_GLYPH;
        int row = cell / SP_LOCAL_COLUMNS;
        int column = cell - row * SP_LOCAL_COLUMNS;
        float2 uv = (float2(column, row) + cellUv) / float2(SP_LOCAL_COLUMNS, SP_LOCAL_ROWS);
        return tex2Dlod(_LocaleLabels, float4(uv.x, 1 - uv.y, 0, 0)).a;
    }
    if (glyph <= 32 || any(cellUv < 0) || any(cellUv >= 1)) return 0;
    uint index = (uint)glyph - 32u;
    float2 tile = float2(index & 15u, index >> 4);
    float2 pixel = floor(cellUv * SP_BITMAP_CELL) + 0.5;
    float2 uv = (tile + pixel / SP_BITMAP_CELL) / float2(16, 8);
    return tex2Dlod(_Atlas, float4(uv.x, 1 - uv.y, 0, 0)).a;
}

float4 PixelType(int glyph, float2 uv, float3 color)
{
    float ink = GlyphInk(glyph, uv);
    float shadow = GlyphInk(glyph, uv - 1.0 / SP_BITMAP_CELL) * 0.84;
    if (glyph >= SP_LOCAL_GLYPH)
    {
        float visibleShadow = shadow * (1 - ink);
        float alpha = ink + visibleShadow;
        return float4((color * ink + float3(0.018, 0.025, 0.036) * visibleShadow) / max(alpha, 0.001), alpha);
    }
    return ink > 0.5 ? float4(color, 1) : float4(0.018, 0.025, 0.036, shadow);
}

float SurveyorYaw(float3 forward)
{
    // Clockwise from +Z toward +X.
    return frac(atan2(forward.x, forward.z) / 6.283185307 + 1.0) * 360.0;
}

int CompassGlyph(float yaw, int column)
{
    static const uint compass[8] =
    {
        0x204E, 0x454E, 0x2045, 0x4553, 0x2053, 0x5753, 0x2057, 0x574E
    };
    return (compass[(uint)floor((yaw + 22.5) / 45.0) % 8u] >> (8 * column)) & 255u;
}

int ClockGlyph(float time, int column)
{
    uint seconds = (uint)max(time, 0.0);
    uint hours = seconds / 3600u;
    int hourColumns = hours < 100u ? 2 : (hours < 1000u ? 3 : 4);
    if (column < 0 || column > hourColumns + 5) return 32;
    if (column < hourColumns)
        return 48 + (hours / PowerOfTen(hourColumns - 1 - column)) % 10u;
    column -= hourColumns;
    if (column == 0 || column == 3) return 58;
    uint part = column < 3 ? (seconds / 60u) % 60u : seconds % 60u;
    return 48 + (column == 1 || column == 4 ? part / 10u : part % 10u);
}

#endif
