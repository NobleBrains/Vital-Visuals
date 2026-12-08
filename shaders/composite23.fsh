#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Bedrock TAAU resolve (bedrock_shaders/Upscaling/TAAU/Fragment_5b6c198c2f.glsl) at native resolution.
// Reads the HDR final colour (colortex14), reprojects the persistent history (colortex15, ping-ponged
// by Iris because this pass reads and writes it) and writes the resolved colour back to colortex15.
// final.fsh grades/tonemaps colortex15. With VV_TAA = 0 this pass is a plain copy.

#include "/lib/iris/buffers.glsl"
#include "/lib/config.glsl"
#include "/lib/bedrock/taa.glsl"

uniform sampler2D colortex14;
uniform sampler2D colortex15;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

in vec2 vTexCoord;

/* RENDERTARGETS: 15 */
layout(location = 0) out vec4 outHistory;

// Hand geometry is drawn with Iris' hand depth range; it moves with the camera.
const float VV_TAA_HAND_DEPTH = 0.56;

// Bedrock motion vector (UV units, unjittered): uv(current) - uv(previous frame).
vec2 vvTaaMotion(ivec2 texel, vec2 viewSize, vec2 jitterUv) {
    float depth = texelFetch(depthtex0, texel, 0).r;
    if (depth < VV_TAA_HAND_DEPTH) {
        return vec2(0.0);
    }
    // The pixel saw the surface through a projection shifted by the jitter: undo it.
    vec2 uv = (vec2(texel) + 0.5) / viewSize - jitterUv;
    vec4 viewPos = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    viewPos /= viewPos.w;
    vec3 playerPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;
    if (depth >= 1.0) {
        // Sky: direction only (infinitely far, camera translation has no parallax)
        playerPos -= gbufferModelViewInverse[3].xyz;
        vec4 prevClip = gbufferPreviousProjection * vec4(mat3(gbufferPreviousModelView) * playerPos, 1.0);
        return uv - (prevClip.xy / prevClip.w * 0.5 + 0.5);
    }
    vec3 prevPlayer = playerPos + (cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * (gbufferPreviousModelView * vec4(prevPlayer, 1.0));
    return uv - (prevClip.xy / prevClip.w * 0.5 + 0.5);
}

bool vvTaaFinite(vec3 c) {
    return !(any(isnan(c)) || any(isinf(c)));
}

void main() {
    ivec2 pix = ivec2(gl_FragCoord.xy);
    vec2 viewSize = vec2(viewWidth, viewHeight);
    ivec2 maxPix = ivec2(viewSize) - 1;

    vec3 cur = max(texelFetch(colortex14, pix, 0).rgb, vec3(0.0));
    if (!vvTaaFinite(cur)) {
        cur = vec3(0.0);
    }

#if VV_TAA == 0
    outHistory = vec4(cur, 0.0);
    return;
#else
    vec2 jitterPx = vvTaaJitterPixels(frameCounter);
    vec2 jitterUv = jitterPx / viewSize;

    // 3x3 neighbourhood moments + motion (centre, or longest when TAAUpscalingParameters.w != 0)
    vec3 sum = cur;
    vec3 sumSq = cur * cur;
    vec2 motion = vvTaaMotion(pix, viewSize, jitterUv);
    for (int dx = -1; dx <= 1; dx++) {
        for (int dy = -1; dy <= 1; dy++) {
            if (dx == 0 && dy == 0) {
                continue;
            }
            ivec2 p = clamp(pix + ivec2(dx, dy), ivec2(0), maxPix);
            vec3 c = max(texelFetch(colortex14, p, 0).rgb, vec3(0.0));
            if (!vvTaaFinite(c)) {
                c = vec3(0.0);
            }
            if (VV_TAA_PARAMS.w != 0.0) {
                vec2 m = vvTaaMotion(p, viewSize, jitterUv);
                if (dot(m, m) > dot(motion, motion)) {
                    motion = m;
                }
            }
            sum += c;
            sumSq += c * c;
        }
    }

    vec2 motionPx = motion * viewSize;
    vec3 mean = sum * (1.0 / 9.0);
    vec3 sigma = sqrt(max(vec3(0.0), sumSq * (1.0 / 9.0) - mean * mean));
    float moving = smoothstep(0.0, 1.0, length(motionPx));
    float gamma = mix(VV_TAA_PARAMS.y, VV_TAA_PARAMS.x, moving);
    vec3 lo = mean - sigma * gamma;
    vec3 hi = mean + sigma * gamma;

    vec2 histPos = clamp(vec2(pix) + 0.5 - motionPx, vec2(0.0), viewSize - 1.0);
    vec3 hist = vvTaaSampleHistory(colortex15, histPos, viewSize);
    // History validity: alpha is 1 once written; 0 after Iris (re)creates the buffer.
    bool valid = texelFetch(colortex15, clamp(ivec2(histPos), ivec2(0), maxPix), 0).a > 0.5
              && vvTaaFinite(hist);

    vec3 clipped = (VV_TAA_PARAMS.z != 0.0) ? vvTaaClip(hist, cur, lo, hi)
                                            : min(hi, max(lo, hist));

    // Bedrock blend: sample-to-pixel-centre distance of the (jittered) input texel
    vec2 d = -jitterPx - round(-jitterPx);
    float alpha = valid ? max(moving, clamp(1.0 - dot(d, d), 0.05, 1.0)) * 0.1 : 1.0;

    outHistory = vec4(mix(clipped, cur, alpha), 1.0);
#endif
}
