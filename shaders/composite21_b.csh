#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/LocalExposure/GaussianDownsample/Fragment_d61d874ed9.glsl
// Gaussian-weighted mean of log2 luminance over the bloom pyramid 1/16 level (colortex8,
// Bedrock 135x84), radius GaussianBlurParams.x = 12 taps, step .y = 1, sigma^2 = 0.5 * 12^2.
// Output: vvLeLogLum (r16f, 1/16 screen), sampled bilinearly by ApplyLocalExposure.

#include "/lib/bedrock/bilateral_grid.glsl"
#include "/lib/bedrock/bloom.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

const vec2 workGroupsRender = vec2(0.0625, 0.0625);

layout(r16f) uniform writeonly image2D vvLeLogLum;

uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

void main() {
    vec2 view = vec2(viewWidth, viewHeight);
    ivec2 outSize = imageSize(vvLeLogLum);
    ivec2 pix = ivec2(gl_GlobalInvocationID.xy);
    if (pix.x >= outSize.x || pix.y >= outSize.y) {
        return;
    }
    // Level texel size inside the full-size colortex8 is 1 / view; the level spans 1/16 of it.
    vec2 levelSize = floor(view * 0.0625);
    vec2 levelUv = (vec2(pix) + 0.5) / vec2(outSize);     // v_texcoord0 of the 135x84 target
    vec2 maxUv = bloomMaxUv(view, 0.0625);                // ViewportScale.zw clamp
    const int steps = VV_LE_BLUR_RADIUS / VV_LE_BLUR_STEP;
    const float sigma2 = 0.5 * float(VV_LE_BLUR_RADIUS * VV_LE_BLUR_RADIUS);
    float sumW = 0.0;
    float sumL = 0.0;
    for (int i = -steps; i <= steps; i++) {
        for (int j = -steps; j <= steps; j++) {
            vec2 o = vec2(float(i), float(j)) * float(VV_LE_BLUR_STEP);
            float w = exp(-dot(o, o) / sigma2);
            vec2 uv = min((levelUv + o / levelSize) * 0.0625, maxUv);
            vec3 c = textureLod(colortex8, uv, 0.0).rgb;
            float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
            if (isnan(luma)) {
                luma = 0.0;
            }
            sumL += w * log2(clamp(luma, VV_BG_LUM_MIN, VV_BG_LUM_MAX));
            sumW += w;
        }
    }
    imageStore(vvLeLogLum, pix, vec4(sumL / sumW, 0.0, 0.0, 0.0));
}
