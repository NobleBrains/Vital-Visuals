// Vital Visuals — Port of Bedrock TAAU (Temporal Anti-Aliasing Upscaling), run at native resolution
//
// Spec:
//   - bedrock_shaders/Upscaling/TAAU/Fragment_5b6c198c2f.glsl   (resolve: 3x3 variance clip, Catmull-Rom history, blend)
//   - bedrock_shaders/ActorPrepass/GeometryPrepass/Vertex_*.glsl (SubPixelOffset added to u_proj[2].xy)
//   - bedrock_shaders/ActorPrepass/GeometryPrepass/Fragment_*.glsl
//       motion = uv(u_viewProj * worldPos) - uv(u_prevViewProj * prevWorldPos)  (unjittered, UV units)
//
// Iris adaptations (documented in docs/KNOWN_GAPS.md GAP-06):
//   - Iris has no per-pixel motion buffer: motion is reconstructed from depth + camera reprojection
//     (exact for static world geometry; moving entities rely on the variance clip, like a missing MV).
//   - Native resolution only (Bedrock ResolutionRatios = 1.0): no upscaling.
//   - TAAUpscalingParameters and the jitter sequence are not present in any captured frame (the
//     reference captures use bilinear upscaling). Values below are placeholders until a capture with
//     Hochskalierungsmodus = TAAU is dumped with tools/rd_dump_uniforms.py.

#ifndef VV_TAA_GLSL
#define VV_TAA_GLSL

// TAAUpscalingParameters: x = clip width while moving, y = clip width at rest,
//                         z = clip towards current colour (1) vs. plain clamp (0),
//                         w = use longest 3x3 motion vector (1) vs. centre (0)
// PLACEHOLDER — replace with the captured Bedrock values.
const vec4  VV_TAA_PARAMS     = vec4(1.0, 1.25, 1.0, 1.0);
const float VV_TAA_FP_EPSILON = 1e-5; // ResolutionRatiosAndFPEpsilon.z (placeholder)

// Halton(2,3) 8-sample sub-pixel jitter in pixels, range (-0.5, 0.5). PLACEHOLDER sequence.
vec2 vvTaaJitterPixels(int frame) {
    const vec2 seq[8] = vec2[8](
        vec2( 0.0,      -0.166667),
        vec2(-0.25,      0.166667),
        vec2( 0.25,     -0.388889),
        vec2(-0.375,    -0.055556),
        vec2( 0.125,     0.277778),
        vec2(-0.125,    -0.277778),
        vec2( 0.375,     0.055556),
        vec2(-0.4375,    0.388889)
    );
    return seq[frame & 7];
}

// Clip-space offset to add to gl_Position.xy (multiplied by w so it is a constant NDC shift).
vec2 vvTaaJitterNdc(int frame, vec2 viewSize) {
    return vvTaaJitterPixels(frame) * 2.0 / viewSize;
}

// Ray/AABB clip from history towards the current colour (Bedrock TAAU, TAAUpscalingParameters.z != 0).
vec3 vvTaaClip(vec3 hist, vec3 cur, vec3 lo, vec3 hi) {
    bool outside = any(greaterThan(hist, hi)) || any(lessThan(hist, lo));
    if (!outside) {
        return hist;
    }
    vec3 dir = cur - hist;
    float lenSq = dot(dir, dir);
    if (lenSq > 0.0) {
        dir *= inversesqrt(lenSq);
    }
    float tNear = -65000.0;
    float tFar  =  65000.0;
    bool miss = false;
    for (int i = 0; i < 3; i++) {
        if (abs(dir[i]) > VV_TAA_FP_EPSILON) {
            float t0 = (lo[i] - hist[i]) / dir[i];
            float t1 = (hi[i] - hist[i]) / dir[i];
            float tMin = min(t0, t1);
            float tMax = max(t0, t1);
            tNear = max(tNear, tMin);
            tFar  = min(tFar, tMax);
            if (tNear > tFar || tFar < 0.0) {
                miss = true;
            }
        } else if (hist[i] < lo[i] || hist[i] > hi[i]) {
            miss = true;
        }
    }
    if (miss) {
        return min(hi, max(lo, hist));
    }
    return hist + dir * (tNear > 0.0 ? tNear : tFar);
}

// 9-tap Catmull-Rom history fetch at pixel position `pos` (pixel units, centres at +0.5).
// Returns rgb = interpolated history, a = centre-tap alpha (validity flag).
vec4 vvTaaSampleHistoryAlpha(sampler2D hist, vec2 pos, vec2 invSize) {
    vec2 base = floor(pos - 0.5);
    vec2 f = clamp(pos - (base + 0.5), 0.0, 1.0);
    vec2 f2 = f * f;
    vec2 f3 = f2 * f;
    vec2 w0 = f2 - (f3 + f) * 0.5;
    vec2 w1 = f3 * 1.5 - f2 * 2.5 + 1.0;
    vec2 w3 = (f3 - f2) * 0.5;
    vec2 w2 = 1.0 - w0 - w1 - w3;
    vec2 w12 = w1 + w2;
    vec2 uv0  = (base - 0.5) * invSize;
    vec2 uv12 = (base + 0.5 + w2 / w12) * invSize;
    vec2 uv3  = (base + 2.5) * invSize;
    vec4 c11 = textureLod(hist, vec2(uv12.x, uv12.y), 0.0);
    vec3 c =
        textureLod(hist, vec2(uv0.x,  uv0.y),  0.0).rgb * (w0.x  * w0.y)  +
        textureLod(hist, vec2(uv0.x,  uv12.y), 0.0).rgb * (w0.x  * w12.y) +
        textureLod(hist, vec2(uv0.x,  uv3.y),  0.0).rgb * (w0.x  * w3.y)  +
        textureLod(hist, vec2(uv12.x, uv0.y),  0.0).rgb * (w12.x * w0.y)  +
        c11.rgb * (w12.x * w12.y) +
        textureLod(hist, vec2(uv12.x, uv3.y),  0.0).rgb * (w12.x * w3.y)  +
        textureLod(hist, vec2(uv3.x,  uv0.y),  0.0).rgb * (w3.x  * w0.y)  +
        textureLod(hist, vec2(uv3.x,  uv12.y), 0.0).rgb * (w3.x  * w12.y) +
        textureLod(hist, vec2(uv3.x,  uv3.y),  0.0).rgb * (w3.x  * w3.y);
    return vec4(max(c, vec3(0.0)), c11.a);
}

vec3 vvTaaSampleHistory(sampler2D hist, vec2 pos, vec2 viewSize) {
    return vvTaaSampleHistoryAlpha(hist, pos, 1.0 / viewSize).rgb;
}

#endif
