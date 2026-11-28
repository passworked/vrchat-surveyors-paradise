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

int NumberWidth(float value, int decimals)
{
    float rounded = abs(value) + 0.5 / PowerOfTen(decimals);
    int digits = 1;
    [unroll]
    for (int place = 1; place <= 7; place++)
        digits += rounded >= (float)PowerOfTen(place) ? 1 : 0;
    int signColumn = value < 0 && rounded >= 1.0 / (float)PowerOfTen(decimals) ? 1 : 0;
    return digits + signColumn + (decimals > 0 ? 1 + decimals : 0);
}

int CoordinateGlyph(float3 position, int column, int decimals)
{
    int3 widths = int3(NumberWidth(position.x, decimals), NumberWidth(position.y, decimals),
        NumberWidth(position.z, decimals));
    int3 offsets = int3(0, widths.x + 3, widths.x + widths.y + 6);
    int axis = column >= offsets.z ? 2 : (column >= offsets.y ? 1 : 0);
    int slot = column - offsets[axis];
    int width = widths[axis];
    return axis < 2 && slot == width + 1 ? 47 : NumberGlyph(position[axis], slot, width, decimals, false);
}

float DisplayBearing(float degrees)
{
    return degrees >= 359.995 ? 0.0 : degrees;
}

int HudGlyph(int row, int column, float3 position, float2 viewAngles, float speed, float dt, float time)
{
    int glyph = 32;
    column -= 8;
    if (column < 0)
        glyph = _LocaleEnabled > 0.5 && LocalHudRows[row] >= 0 ?
            LocalizedGlyph(LocalHudRows[row], column + 8) : GlyphFromLabel(HudLabels[row], column + 8);
    else if (row == 0)
        glyph = CoordinateGlyph(position, column, 3);
    else if (row == 1)
        glyph = CoordinateGlyph(floor(position), column, 0);
    else if (row == 2)
        glyph = column < 2 ? CompassGlyph(viewAngles.x, column) : 32;
    else if (row == 3)
    {
        if (column < 4) glyph = _LocaleEnabled > 0.5 ? LocalizedGlyph(SP_LOCAL_YAW, column) : GlyphFromLabel(YawLabel, column);
        else if (column < 10) glyph = NumberGlyph(DisplayBearing(viewAngles.x), column - 4, 6, 2, false);
        else if (column == 10 || column == 27) glyph = SP_DEGREE;
        else if (column < 20) glyph = _LocaleEnabled > 0.5 ? LocalizedGlyph(SP_LOCAL_PITCH, column - 11) :
            GlyphFromLabel(PitchLabel, column - 11);
        else glyph = NumberGlyph(viewAngles.y, column - 20, 7, 2, false);
    }
    else if (row == 4)
    {
        int width = NumberWidth(speed, 2);
        glyph = column < width ? NumberGlyph(speed, column, width, 2, false)
            : GlyphFromLabel(SpeedUnit, column - width);
    }
    else if (row == 5 || row == 6)
    {
        if (dt <= 0)
            glyph = column == 0 ? SP_DASH : 32;
        else
        {
            int decimals = row == 5 ? 1 : 2;
            float value = row == 5 ? rcp(dt) : dt * 1000.0;
            int width = NumberWidth(value, decimals);
            if (column < width) glyph = NumberGlyph(value, column, width, decimals, false);
            else if (row == 6) glyph = GlyphFromLabel(FrameUnit, column - width);
        }
    }
    else
        glyph = ClockGlyph(time, column);
    return glyph;
}

int MeasurementGlyph(int row, int column, float4 distances, float elevation, int target)
{
    static const uint4 labels[5] =
    {
        uint4(0x69726f48u, 0x746e6f7au, 0x20206c61u, 0u), // Horizontal
        uint4(0x706f6c53u, 0x20202065u, 0u, 0u),         // Slope
        uint4(0x20204800u | (uint)SP_DELTA, 0u, 0u, 0u), // ΔH
        uint4(0x6d697a41u, 0x20687475u, 0u, 0u),         // Azimuth
        uint4(0x76656c45u, 0x6f697461u, 0x2020206eu, 0u)  // Elevation
    };
    int glyph = 32;
    if (column < 11)
    {
        if (_LocaleEnabled > 0.5)
        {
            int localized = LocalMeasurementRows[row];
            if (row == 3 && target != 0) localized = target == 1 ? SP_LOCAL_TO_A : SP_LOCAL_TO_B;
            return LocalizedGlyph(localized, column);
        }
        uint4 label = labels[row];
        if (row == 3 && target != 0)
            label = uint4(0x74207a41u, target == 1 ? 0x2041206fu : 0x2042206fu, 0u, 0u); // Az to A / B
        glyph = GlyphFromLabel(label, column);
    }
    else if (column >= 12)
    {
        bool angle = row >= 3;
        float value = row == 4 ? elevation : distances[min(row, 3)];
        if (angle && value < -180.0) glyph = column == 23 ? SP_DASH : 32;
        else if (column < 24) glyph = NumberGlyph(value, column - 12, 12, 2, row == 2);
        else if (angle) glyph = column == 24 ? SP_DEGREE : 32;
        else if (column == 25) glyph = 109;
    }
    return glyph;
}

#endif
