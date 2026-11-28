#ifndef SURVEYOR_READOUTS_INCLUDED
#define SURVEYOR_READOUTS_INCLUDED

#include "SurveyorGlyphs.cginc"

static const int SP_HUD_COLUMNS = 53;
static const int SP_HUD_ROWS = 8;
static const int SP_LABEL_COLUMNS = 27;
static const int SP_LABEL_ROWS = 5;

// Labels use four glyph codes per word, from the least significant byte to the most significant.
static const uint4 HudLabels[8] =
{
    uint4(0x205a5958u, 0x20202020u, 0u, 0u), // XYZ
    uint4(0x64697247u, 0x20202020u, 0u, 0u), // Grid
    uint4(0x69636146u, 0x2020676eu, 0u, 0u), // Facing
    uint4(0x77656956u, 0x20202020u, 0u, 0u), // View
    uint4(0x65657053u, 0x20202064u, 0u, 0u), // Speed
    uint4(0x20535046u, 0x20202020u, 0u, 0u), // FPS
    uint4(0x6d617246u, 0x20202065u, 0u, 0u), // Frame
    uint4(0x73736553u, 0x206e6f69u, 0u, 0u)  // Session
};
static const uint4 YawLabel = uint4(0x20776159u, 0u, 0u, 0u); // "Yaw "
static const uint4 PitchLabel = uint4(0x50202f20u, 0x68637469u, 0x20202020u, 0u); // " / Pitch "
static const uint4 SpeedUnit = uint4(0x732f6d20u, 0u, 0u, 0u); // " m/s"
static const uint4 FrameUnit = uint4(0x20736d20u, 0u, 0u, 0u); // " ms"
static const int LocalHudRows[8] =
{
    -1, SP_LOCAL_GRID, SP_LOCAL_FACING, SP_LOCAL_VIEW, SP_LOCAL_SPEED, -1, SP_LOCAL_FRAME, SP_LOCAL_SESSION
};
static const int LocalMeasurementRows[5] =
{
    SP_LOCAL_HORIZONTAL, SP_LOCAL_SLOPE, SP_LOCAL_HEIGHT_DIFF, SP_LOCAL_AZIMUTH, SP_LOCAL_ELEVATION
};

GlyphSample CoordinateGlyph(float3 position, int decimals, float2 pixel)
{
    const uint4 divider = uint4(0x00202f20u, 0, 0, 0); // " / "
    int dividerWidth = RunWidth(divider, 3);
    [unroll]
    for (int axis = 0; axis < 3; axis++)
    {
        ReadoutNumber number = FormatNumber(position[axis], decimals, false);
        int width = NumberWidth(number);
        if (pixel.x < width) return NumberGlyph(number, pixel);
        pixel.x -= width;
        if (axis < 2 && pixel.x < dividerWidth) return RunGlyph(divider, 3, pixel);
        pixel.x -= dividerWidth;
    }
    return EmptyGlyph();
}

float DisplayBearing(float degrees)
{
    return degrees >= 359.995 ? 0.0 : degrees;
}

GlyphSample ViewAngleGlyph(float2 angles, float2 pixel)
{
    bool localized = _LocaleEnabled > 0.5;
    int yawWidth = localized ? LocalizedWidth(SP_LOCAL_YAW) + GlyphAdvance(32) + 1 : RunWidth(YawLabel, 4);
    if (pixel.x < yawWidth)
    {
        if (localized) return LocalizedGlyph(SP_LOCAL_YAW, pixel);
        return RunGlyph(YawLabel, 4, pixel);
    }
    pixel.x -= yawWidth;
    ReadoutNumber yaw = FormatNumber(DisplayBearing(angles.x), 2, false);
    int width = NumberWidth(yaw);
    if (pixel.x < width) return NumberGlyph(yaw, pixel);
    pixel.x -= width;
    int degree = GlyphAdvance(SP_DEGREE);
    if (pixel.x < degree) return MakeGlyph(SP_DEGREE, pixel);
    pixel.x -= degree;

    int pitchWidth = localized ? LocalizedWidth(SP_LOCAL_PITCH) + GlyphAdvance(32) + 1 : RunWidth(PitchLabel, 9);
    if (pixel.x < pitchWidth)
    {
        if (localized) return LocalizedGlyph(SP_LOCAL_PITCH, pixel);
        return RunGlyph(PitchLabel, 9, pixel);
    }
    pixel.x -= pitchWidth;
    ReadoutNumber pitch = FormatNumber(angles.y, 2, false);
    width = NumberWidth(pitch);
    if (pixel.x < width) return NumberGlyph(pitch, pixel);
    pixel.x -= width;
    return MakeGlyph(SP_DEGREE, pixel);
}

GlyphSample HudGlyph(int row, float2 pixel, float3 position, float2 angles, float speed, float dt, float time)
{
    const int labelWidth = 8 * SP_BITMAP_WIDTH;
    if (pixel.x < labelWidth)
    {
        if (_LocaleEnabled > 0.5 && LocalHudRows[row] >= 0) return LocalizedGlyph(LocalHudRows[row], pixel);
        return RunGlyph(HudLabels[row], 8, pixel);
    }
    pixel.x -= labelWidth;
    if (row == 0) return CoordinateGlyph(position, 3, pixel);
    if (row == 1) return CoordinateGlyph(floor(position), 0, pixel);
    if (row == 2) return CompassGlyph(angles.x, pixel);
    if (row == 3) return ViewAngleGlyph(angles, pixel);
    if (row == 7) return ClockGlyph(time, pixel);
    if (row != 4 && dt <= 0) return MakeGlyph(SP_DASH, pixel);

    float value = row == 4 ? speed : (row == 5 ? rcp(dt) : dt * 1000.0);
    ReadoutNumber number = FormatNumber(value, row == 5 ? 1 : 2, false);
    int width = NumberWidth(number);
    if (pixel.x < width) return NumberGlyph(number, pixel);
    pixel.x -= width;
    if (row == 4) return RunGlyph(SpeedUnit, 4, pixel);
    if (row == 6) return RunGlyph(FrameUnit, 3, pixel);
    return EmptyGlyph();
}

GlyphSample MeasurementGlyph(int row, float2 pixel, float4 distances, float elevation, int target)
{
    static const uint4 labels[5] =
    {
        uint4(0x69726f48u, 0x746e6f7au, 0x20206c61u, 0u), // Horizontal
        uint4(0x706f6c53u, 0x20202065u, 0u, 0u),         // Slope
        uint4(0x20204800u | (uint)SP_DELTA, 0u, 0u, 0u), // Delta H
        uint4(0x6d697a41u, 0x20687475u, 0u, 0u),         // Azimuth
        uint4(0x76656c45u, 0x6f697461u, 0x2020206eu, 0u)  // Elevation
    };
    if (pixel.x < 11 * SP_BITMAP_WIDTH)
    {
        if (_LocaleEnabled > 0.5)
        {
            int localized = LocalMeasurementRows[row];
            if (row == 3 && target != 0) localized = target == 1 ? SP_LOCAL_TO_A : SP_LOCAL_TO_B;
            return LocalizedGlyph(localized, pixel);
        }
        uint4 label = labels[row];
        if (row == 3 && target != 0)
            label = uint4(0x74207a41u, target == 1 ? 0x2041206fu : 0x2042206fu, 0u, 0u); // Az to A / B
        return RunGlyph(label, 11, pixel);
    }
    const int numberRight = 24 * SP_BITMAP_WIDTH;
    bool angle = row >= 3;
    float value = row == 4 ? elevation : distances[min(row, 3)];
    if (angle && value < -180.0)
    {
        pixel.x -= numberRight - GlyphAdvance(SP_DASH);
        return MakeGlyph(SP_DASH, pixel);
    }
    if (pixel.x < numberRight) return RightAlignedNumber(value, 2, row == 2, numberRight, pixel);
    pixel.x -= numberRight + (angle ? 0 : GlyphAdvance(32));
    return MakeGlyph(angle ? SP_DEGREE : 109, pixel);
}

#endif
