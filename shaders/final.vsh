#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/color_post_processing.glsl"

out vec2 vTexCoord;

// Screen-constant color grading parameters computed once per fullscreen quad vertex
flat out mat3 vColorTempMatScaled;
flat out vec4 vGradeParams;   // (exposure, contrast, saturation, invGamma)

void main() {
    gl_Position = ftransform();
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;

    vec4 biomeGrade = vvGetBiomeColorGrade();
    float pivot = max(getBedrockAvgLuminance(), 1e-5);
    vColorTempMatScaled = bedrockColorTemperatureMatrix(biomeGrade.x, 1) * (1.0 / pivot);
    vGradeParams = vec4(
        (0.18 / pivot) * VV_EXPOSURE_KEY_VALUE,
        biomeGrade.y * float(VV_CONTRAST) / 100.0,
        biomeGrade.z * float(VV_SATURATION) / 100.0,
        1.0 / biomeGrade.w
    );
}
