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

struct GlyphSample
{
    int code;
    float2 pixel;
};

GlyphSample MakeGlyph(int code, float2 pixel)
{
    GlyphSample result;
    result.code = code;
    result.pixel = pixel;
    return result;
}

GlyphSample EmptyGlyph()
{
    return MakeGlyph(32, 0);
}

GlyphSample LocalizedGlyph(int row, float2 pixel)
{
    return MakeGlyph(SP_LOCAL_GLYPH + row, pixel);
}

int LocalizedWidth(int row)
{
    // The baker stores the run's advance in the red channel of this texel.
    const int width = SP_LOCAL_COLUMNS * SP_BITMAP_WIDTH;
    float2 uv = float2((width - 0.5) / width, 1 - (row + 0.5 / SP_BITMAP_HEIGHT) / SP_LOCAL_ROWS);
    return (int)round(tex2Dlod(_LocaleLabels, float4(uv, 0, 0)).r * 255);
}

int GlyphAdvance(int glyph)
{
    uint index = (uint)clamp(glyph - 32, 0, SP_SQUARED - 32);
    return (SP_GLYPH_ADVANCES[index >> 2] >> ((index & 3u) * 8u)) & 255u;
}

int PackedGlyph(uint4 text, int character)
{
    uint word = text[character >> 2];
    return (word >> ((character & 3) * 8)) & 255u;
}

int RunWidth(uint4 text, int length)
{
    int width = 0;
    [loop]
    for (int character = 0; character < length; character++)
        width += GlyphAdvance(PackedGlyph(text, character));
    return width;
}

GlyphSample RunGlyph(uint4 text, int length, float2 pixel)
{
    if (pixel.x < 0) return EmptyGlyph();
    [loop]
    for (int character = 0; character < length; character++)
    {
        int glyph = PackedGlyph(text, character);
        int advance = GlyphAdvance(glyph);
        if (pixel.x < advance) return MakeGlyph(glyph, pixel);
        pixel.x -= advance;
    }
    return EmptyGlyph();
}

GlyphSample CenteredRunGlyph(uint4 text, int length, float width, float2 pixel)
{
    pixel.x -= floor((width - RunWidth(text, length)) * 0.5);
    return RunGlyph(text, length, pixel);
}

uint PowerOfTen(int exponent)
{
    static const uint powers[10] =
    {
        1u, 10u, 100u, 1000u, 10000u, 100000u, 1000000u, 10000000u, 100000000u, 1000000000u
    };
    return powers[clamp(exponent, 0, 9)];
}

struct ReadoutNumber
{
    uint whole;
    uint fraction;
    int digits;
    int decimals;
    int sign;
};

ReadoutNumber FormatNumber(float value, int decimals, bool signedValue, int minDigits = 1)
{
    ReadoutNumber number;
    float magnitude = min(abs(value), 99999992.0);
    number.whole = (uint)floor(magnitude);
    uint scale = PowerOfTen(decimals);
    number.fraction = (uint)floor(frac(magnitude) * scale + 0.5);
    if (number.fraction >= scale)
    {
        number.whole++;
        number.fraction = 0u;
    }
    int digits = 1;
    [unroll]
    for (int place = 1; place <= 7; place++)
        digits += number.whole >= PowerOfTen(place) ? 1 : 0;
    number.digits = max(digits, minDigits);
    number.decimals = decimals;
    bool negative = value < 0 && (number.whole != 0u || number.fraction != 0u);
    number.sign = negative ? 45 : (signedValue ? 43 : 0);
    return number;
}

int NumberWidth(ReadoutNumber number)
{
    int width = (number.digits + number.decimals) * SP_DIGIT_ADVANCE;
    if (number.sign != 0) width += GlyphAdvance(number.sign);
    if (number.decimals > 0) width += GlyphAdvance(46);
    return width;
}

GlyphSample NumberGlyph(ReadoutNumber number, float2 pixel)
{
    if (pixel.x < 0) return EmptyGlyph();
    if (number.sign != 0)
    {
        int signWidth = GlyphAdvance(number.sign);
        if (pixel.x < signWidth) return MakeGlyph(number.sign, pixel);
        pixel.x -= signWidth;
    }
    int wholeWidth = number.digits * SP_DIGIT_ADVANCE;
    if (pixel.x < wholeWidth)
    {
        int digit = (int)pixel.x / SP_DIGIT_ADVANCE;
        pixel.x -= digit * SP_DIGIT_ADVANCE;
        return MakeGlyph(48 + (number.whole / PowerOfTen(number.digits - 1 - digit)) % 10u, pixel);
    }
    if (number.decimals == 0) return EmptyGlyph();
    pixel.x -= wholeWidth;
    int decimalWidth = GlyphAdvance(46);
    if (pixel.x < decimalWidth) return MakeGlyph(46, pixel);
    pixel.x -= decimalWidth;
    int fractionalDigit = (int)pixel.x / SP_DIGIT_ADVANCE;
    if (fractionalDigit >= number.decimals) return EmptyGlyph();
    pixel.x -= fractionalDigit * SP_DIGIT_ADVANCE;
    return MakeGlyph(48 + (number.fraction / PowerOfTen(number.decimals - 1 - fractionalDigit)) % 10u, pixel);
}

GlyphSample RightAlignedNumber(float value, int decimals, bool signedValue, float right, float2 pixel)
{
    ReadoutNumber number = FormatNumber(value, decimals, signedValue);
    pixel.x -= right - NumberWidth(number);
    return NumberGlyph(number, pixel);
}

float GlyphInk(GlyphSample glyph, float2 offset = 0)
{
    float2 pixel = glyph.pixel + offset;
    if (glyph.code <= 32 || any(pixel < 0) || pixel.y >= SP_BITMAP_HEIGHT) return 0;
    if (glyph.code >= SP_LOCAL_GLYPH)
    {
        if (pixel.x >= SP_LOCAL_COLUMNS * SP_BITMAP_WIDTH) return 0;
        float2 uv = (float2(0, (glyph.code - SP_LOCAL_GLYPH) * SP_BITMAP_HEIGHT) + floor(pixel) + 0.5) /
            float2(SP_LOCAL_COLUMNS * SP_BITMAP_WIDTH, SP_LOCAL_ROWS * SP_BITMAP_HEIGHT);
        return tex2Dlod(_LocaleLabels, float4(uv.x, 1 - uv.y, 0, 0)).a;
    }
    if (pixel.x >= GlyphAdvance(glyph.code)) return 0;
    uint tile = (uint)(glyph.code - 32);
    float2 tileSize = float2(SP_LATIN_TILE_WIDTH, SP_BITMAP_HEIGHT);
    float2 uv = (float2(tile & 15u, tile >> 4) + (floor(pixel) + 0.5) / tileSize) / float2(16, 8);
    return tex2Dlod(_Atlas, float4(uv.x, 1 - uv.y, 0, 0)).a;
}

float4 PixelType(GlyphSample glyph, float3 color)
{
    float ink = GlyphInk(glyph);
    float shadow = GlyphInk(glyph, float2(-1, -1)) * 0.84;
    return ink > 0.5 ? float4(color, 1) : float4(0.018, 0.025, 0.036, shadow);
}

float SurveyorYaw(float3 forward)
{
    // Clockwise from +Z toward +X.
    return frac(atan2(forward.x, forward.z) / 6.283185307 + 1.0) * 360.0;
}

GlyphSample CompassGlyph(float yaw, float2 pixel)
{
    static const uint directions[8] = { 0x204E, 0x454E, 0x2045, 0x4553, 0x2053, 0x5753, 0x2057, 0x574E };
    uint word = directions[(uint)floor((yaw + 22.5) / 45.0) % 8u];
    return RunGlyph(uint4(word, 0, 0, 0), 2, pixel);
}

GlyphSample ClockGlyph(float time, float2 pixel)
{
    uint seconds = (uint)max(time, 0.0);
    ReadoutNumber hours = FormatNumber((float)(seconds / 3600u), 0, false, 2);
    int width = NumberWidth(hours);
    if (pixel.x < width) return NumberGlyph(hours, pixel);
    pixel.x -= width;
    int colon = GlyphAdvance(58);
    if (pixel.x < colon) return MakeGlyph(58, pixel);
    pixel.x -= colon;
    int minuteWidth = 2 * SP_DIGIT_ADVANCE;
    if (pixel.x < minuteWidth)
        return NumberGlyph(FormatNumber((float)((seconds / 60u) % 60u), 0, false, 2), pixel);
    pixel.x -= minuteWidth;
    if (pixel.x < colon) return MakeGlyph(58, pixel);
    pixel.x -= colon;
    return NumberGlyph(FormatNumber((float)(seconds % 60u), 0, false, 2), pixel);
}

#endif
