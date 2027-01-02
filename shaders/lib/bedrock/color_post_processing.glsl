#include "/lib/config.glsl"
// Vital Visuals — 1:1 Port of Bedrock ColorPostProcessing
//
// Spec:
//   - bedrock_shaders/ColorPostProcessing/ColorPostProcess/Fragment_b72bb1a669.glsl
//   - bedrock_config/color_grading/color_grading.json
//   - bedrock_config/renderer/shared_config/deferred_lighting_configuration.shared.json
//   - RenderDoc uniform dump: calib_t06_uniforms.json / calib_t00_uniforms.json
//
// Pipeline order (exact Bedrock):
//   1. Color Temperature (CAT02 chromatic adaptation, Planckian locus CIE 1960 uv)
//   2. Pre-tonemap Color Grading (contrast around pivot=avgLum, saturation, gain, offset)
//   3. Exposure scaling: (0.18 / avgLum) * keyValue
//   4. Generic Tonemapper (case 5, Timothy Lottes with highlight crosstalk)
//   5. Gamma encoding: pow(max(mapped, 0.0), 1.0 / gamma) when optimize_gamma_correction=true

const vec3 VV_LUMA_WEIGHTS = vec3(0.2126, 0.7152, 0.0722);

// Verified from RenderDoc ColorPostProcessing/FSH#0 (identical day & night)
const vec4 VV_GENERIC_TONEMAP_PARAMS = vec4(
    1.0,                 // contrast
    0.9972649812698364,  // scale
    1.367523193359375,   // offset
    25.0                 // crosstalk
);
const float VV_GENERIC_TONEMAP_CROSSTALK_SAT = 8.0;

// Default color_grading.json values (minecraft:default_color_grading)
struct BedrockColorGradingParams {
    bool  temperatureEnabled;
    float temperatureKelvin;
    int   temperatureType; // Bedrock ColorGrading_Temperature_Params.z: JSON "color_temperature" = 1 (RenderDoc calib2_t00 eid 18298: [1, 6500, 1, 0])
    vec3  contrast;
    vec3  saturation;
    vec3  gain;
    vec3  offset;
    vec3  gamma;
};

BedrockColorGradingParams defaultBedrockColorGrading() {
    BedrockColorGradingParams p;
    p.temperatureEnabled = true;
    p.temperatureKelvin  = 6500.0;
    p.temperatureType    = 1;
    p.contrast           = vec3(1.15);
    p.saturation         = vec3(1.05);
    p.gain               = vec3(1.0);
    p.offset             = vec3(0.0);
    p.gamma              = vec3(2.2);
    return p;
}

// Lines 90-107 of Fragment_b72bb1a669.glsl
mat3 bedrockColorTemperatureMatrix(float kelvin, int mode) {
    // Note: Bedrock shader uses transpose(mat3(row0, row1, row2)) in GLSL column-major layout
    const mat3 XYZ_TO_CAT02 = transpose(mat3(
        vec3( 0.7328,  0.4296, -0.1624),
        vec3(-0.7036,  1.6975,  0.0061),
        vec3( 0.0030,  0.0136,  0.9834)
    ));
    const mat3 RGB_TO_CONE = transpose(mat3(
        vec3(0.390, 0.550, 0.009),
        vec3(0.071, 0.963, 0.001),
        vec3(0.023, 0.128, 0.936)
    ));
    const mat3 CONE_TO_RGB = transpose(mat3(
        vec3( 2.859, -1.629, -0.025),
        vec3(-0.210,  1.158,  0.000),
        vec3(-0.042, -0.118,  1.069)
    ));

    // D65 reference white
    vec3 d65xyY = vec3(0.31272, 0.32903, 1.0);
    vec3 d65XYZ = vec3((d65xyY.x * d65xyY.z) / d65xyY.y, d65xyY.z, ((1.0 - d65xyY.x - d65xyY.y) * d65xyY.z) / d65xyY.y);
    vec3 refCone = XYZ_TO_CAT02 * d65XYZ;

    // Planckian locus CIE 1960 uv approximation
    float T = kelvin;
    float T2 = T * T;
    vec2 uv = vec2(
        (0.8601177334785461 + 0.00015411825734190643 * T + 1.2864121856637212e-7 * T2) /
        (1.0 + 0.0008424202096648514 * T + 7.081451371959702e-7 * T2),
        (0.31739872694015503 + 4.228062607580796e-5 * T + 4.204816761443908e-8 * T2) /
        (1.0 - 2.8974181986995973e-5 * T + 1.6145605741257896e-7 * T2)
    );
    vec3 tgtXyY = vec3(vec2(3.0 * uv.x, 2.0 * uv.y) / (2.0 * uv.x - 8.0 * uv.y + 4.0), 1.0);
    vec3 tgtXYZ = vec3((tgtXyY.x * tgtXyY.z) / tgtXyY.y, tgtXyY.z, ((1.0 - tgtXyY.x - tgtXyY.y) * tgtXyY.z) / tgtXyY.y);
    vec3 tgtCone = XYZ_TO_CAT02 * tgtXYZ;

    vec3 ratio = (mode == 0) ? (refCone / tgtCone) : (tgtCone / refCone);
    mat3 diag = mat3(
        vec3(ratio.x, 0.0, 0.0),
        vec3(0.0, ratio.y, 0.0),
        vec3(0.0, 0.0, ratio.z)
    );
    return CONE_TO_RGB * (diag * RGB_TO_CONE);
}

vec3 applyBedrockColorTemperature(vec3 color, float kelvin, int mode) {
    return bedrockColorTemperatureMatrix(kelvin, mode) * color;
}

// Lines 879-885 of Fragment_b72bb1a669.glsl (case 5: Generic tonemapper)
vec3 applyBedrockGenericTonemap(vec3 c) {
    c = max(c, vec3(0.0));
    float peak = max(c.r, max(c.g, c.b));
    if (peak <= 1e-6) {
        return vec3(0.0);
    }
    // VV_GENERIC_TONEMAP_PARAMS.x == 1.0 -> pow(peak, 1.0) == peak
    float mappedPeak = peak / (VV_GENERIC_TONEMAP_PARAMS.y * peak + VV_GENERIC_TONEMAP_PARAMS.z);
    vec3 chroma = max(c * (1.0 / peak), vec3(0.0));
    // VV_GENERIC_TONEMAP_PARAMS.w == 25.0 -> d^25 via 5 multiplies instead of pow()
    float d = clamp(mappedPeak, 0.0, 1.0);
    float d2 = d * d;
    float d4 = d2 * d2;
    float d8 = d4 * d4;
    float desat = (d8 * d8) * d8 * d;
    // VV_GENERIC_TONEMAP_CROSSTALK_SAT == 8.0 -> x^(1/8) via 3x sqrt and x^8 via 3 multiplies
    vec3 m = mix(sqrt(sqrt(sqrt(chroma))), vec3(1.0), vec3(desat));
    vec3 m2 = m * m;
    vec3 m4 = m2 * m2;
    vec3 mapped = (m4 * m4) * mappedPeak;
    return max(mapped, vec3(0.0));
}

// The other ColorPostProcess cases (lines 395-1010), selected by tone_mapping.operator (VV_TONEMAP). whiteSq =
// (exposure x white point)^2; LuminanceMinMaxAndWhitePointAndMinWhitePoint.zw = (94371.84, 1.0) in every capture,
// max(z, w) is used (lines 377-383, 390-391).
const float VV_TONEMAP_WHITE_POINT = 94371.84375;
vec3 vvHableCurve(vec3 x) {
    return ((x * (x * 0.15 + 0.05) + 0.004) / (x * (x * 0.15 + 0.5) + 0.06)) - 0.0666666627;
}
vec3 applyBedrockTonemap(vec3 c, float exposure) {
#if VV_TONEMAP == 1
    // case 1: Reinhard (per channel, with white point)
    float whiteSq = (exposure * VV_TONEMAP_WHITE_POINT) * (exposure * VV_TONEMAP_WHITE_POINT);
    return (c * (1.0 + c / whiteSq)) / (1.0 + c);
#elif VV_TONEMAP == 2
    // case 2: Reinhard on luminance
    float whiteSq = (exposure * VV_TONEMAP_WHITE_POINT) * (exposure * VV_TONEMAP_WHITE_POINT);
    float l = dot(c, VV_LUMA_WEIGHTS);
    return (l > 1e-6) ? c * (((l * (1.0 + l / whiteSq)) / (1.0 + l)) / l) : vec3(0.0);
#elif VV_TONEMAP == 3
    // case 3: Hable (filmic), input x 2, normalised by the curve at whiteSq
    float whiteSq = (exposure * VV_TONEMAP_WHITE_POINT) * (exposure * VV_TONEMAP_WHITE_POINT);
    return vvHableCurve(c * 2.0) / vvHableCurve(vec3(whiteSq));
#elif VV_TONEMAP == 4
    // case 4: ACES (input matrix, RRT + ODT fit, output matrix)
    const mat3 acesIn  = transpose(mat3(vec3(0.59719, 0.35458, 0.04823), vec3(0.07600, 0.90834, 0.01566),
                                        vec3(0.02840, 0.13383, 0.83777)));
    const mat3 acesOut = transpose(mat3(vec3(1.60475, -0.53108, -0.07367), vec3(-0.10208, 1.10813, -0.00605),
                                        vec3(-0.00327, -0.07276, 1.07602)));
    vec3 v = acesIn * c;
    vec3 fit = (v * (v + 0.0245786) - 0.000090537) / (v * (v * 0.983729 + 0.4329510) + 0.238081);
    return clamp(acesOut * fit, 0.0, 1.0);
#else
    // case 5: Generic (Bedrock default)
    return applyBedrockGenericTonemap(c);
#endif
}

// Fast-path overload using screen-constant grading values precomputed in final.vsh
// colorTempMatScaled = colorTempMat / pivot, so pivot * exposure cancels to (0.18 * keyValue).
vec3 bedrockColorPostProcessPrecomputed(
    vec3 hdrLinear,
    mat3 colorTempMatScaled,
    float exposure,
    float keyScale,
    float contrast,
    float saturation,
    float invGamma
) {
    vec3 c = max(colorTempMatScaled * hdrLinear, vec3(0.0));
    c = pow(c, vec3(contrast));
    float luma = dot(c, VV_LUMA_WEIGHTS);
    c = max(mix(vec3(luma), c, saturation), vec3(0.0));
    vec3 mapped = applyBedrockTonemap(c * keyScale, exposure);
    vec3 display = pow(max(mapped, vec3(0.0)), vec3(invGamma));
    return clamp(display, 0.0, 1.0);
}

// Full ColorPostProcessing pass (linear HDR -> display-encoded [0, 1])
vec3 bedrockColorPostProcess(vec3 hdrLinear, float avgLum, float keyValue, BedrockColorGradingParams p) {
    vec3 c = max(hdrLinear, vec3(0.0));
    float pivot = max(avgLum, 1e-5);

    // 1. Color temperature
    if (p.temperatureEnabled) {
        c = applyBedrockColorTemperature(c, p.temperatureKelvin, p.temperatureType);
    }

    // 2. Contrast around pivot (= avgLum * ColorGrading_Misc.x, where Misc.x = 1.0)
    c = max(vec3(pivot) * pow(max(c, vec3(0.0)) / vec3(pivot), p.contrast), vec3(0.0));

    // 3. Saturation, Gain, Offset (line 375)
    float luma = dot(c, VV_LUMA_WEIGHTS);
    c = max(mix(vec3(luma), c, p.saturation), vec3(0.0));
    c = max(c * p.gain, vec3(0.0));
    c = max(c + vec3(pivot) * p.offset, vec3(0.0));

    // 4. Exposure scaling (lines 385-386)
    float exposure = (0.18 / pivot) * keyValue;
    vec3 exposed = c * exposure;

    // 5. Tonemapper (Bedrock default: generic, case 5)
    vec3 mapped = applyBedrockTonemap(exposed, exposure);

    // 6. Gamma encoding (ColorGrading_Misc2.x = 1.0 -> optimize_gamma_correction = true)
    vec3 display = pow(max(mapped, vec3(0.0)), vec3(1.0) / p.gamma);
    return clamp(display, 0.0, 1.0);
}
