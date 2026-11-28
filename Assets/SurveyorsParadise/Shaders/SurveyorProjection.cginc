#ifndef SURVEYOR_PROJECTION_INCLUDED
#define SURVEYOR_PROJECTION_INCLUDED

float _VRChatCameraMode, _VRChatMirrorMode, _VRChatFaceMirrorMode;

bool IsSurveyCamera()
{
    return _VRChatCameraMode == 0 && _VRChatMirrorMode == 0 && _VRChatFaceMirrorMode == 0
        && unity_OrthoParams.w < 0.5;
}

float2 EyeDimensions()
{
    #if defined(UNITY_SINGLE_PASS_STEREO)
        return _ScreenParams.xy * unity_StereoScaleOffset[unity_StereoEyeIndex].xy;
    #else
        return _ScreenParams.xy;
    #endif
}

float2 ViewToPixel(float3 view, float2 dimensions)
{
    float4 projected = mul(UNITY_MATRIX_P, float4(view, 1));
    float2 ndc = projected.xy / max(projected.w, 0.000001);
    return (0.5 + ndc * float2(0.5, -0.5 * _ProjectionParams.x)) * dimensions;
}

float4 FromPixel(float2 pixel, float2 dimensions)
{
    float2 ndc = (pixel / dimensions - 0.5) * float2(2, -2 * _ProjectionParams.x);
    return float4(ndc, 0.5, 1);
}

float4 ProjectViewPlane(float2 plane)
{
    #if defined(USING_STEREO_MATRICES)
        float3 betweenEyes = (unity_StereoWorldSpaceCameraPos[1] - unity_StereoWorldSpaceCameraPos[0]) * 0.5;
        float3 right = normalize(unity_StereoMatrixV[0][0].xyz + unity_StereoMatrixV[1][0].xyz);
        float3 up = normalize(unity_StereoMatrixV[0][1].xyz + unity_StereoMatrixV[1][1].xyz);
        float3 forward = -normalize(unity_StereoMatrixV[0][2].xyz + unity_StereoMatrixV[1][2].xyz);
        float3 relative = betweenEyes * (unity_StereoEyeIndex == 0 ? 1 : -1)
            + (forward + right * plane.x + up * plane.y) * 2.5;
        float3 eye = mul((float3x3)UNITY_MATRIX_V, relative);
    #else
        float3 eye = float3(plane, -1) * 2.5;
    #endif
    float4 projected = mul(UNITY_MATRIX_P, float4(eye, 1));
    projected.z = 0.5 * projected.w;
    return projected;
}

#endif
