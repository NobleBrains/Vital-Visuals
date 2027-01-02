// Vital Visuals — 1:1 Port of Bedrock Screen-Space Reflections (SSR) for Water
//
// Spec:
//   - bedrock_shaders/ScreenSpaceReflections/SSRRayMarch/Fragment_bc0b688dc2.glsl
//   - bedrock_config/renderer/platform_config/pc/reflection_configuration.pc.json:
//       thickness       = 0.025 (relative to linear depth)
//       fading_distance = 0.75  (smoothstep(0.75, 1.0, stepRatio))
//
// Notes:
//   - Traces against opaque-only depth (depthtex1) and lit opaque scene (colortex0)
//     so water never self-intersects and reflects terrain, trees, cliffs, and icebergs.
//   - Screen-space linear march in (uv.x, uv.y, depth01) is exact under perspective
//     projection, followed by 8 binary-search refinement steps for crisp edges.

#include "/lib/config.glsl"
#include "/lib/lod/lod_depth.glsl"

const int   VV_SSR_MAX_STEPS    = VV_SSR_STEPS;
// Adaptive step count: a ray needs no more linear steps than every VV_SSR_STRIDE_PX screen pixels, so short rays
// (reflections of nearby shores, steep views) stop paying for the long ones. The binary search refines the hit.
const float VV_SSR_STRIDE_PX    = 6.0;
const int   VV_SSR_MIN_STEPS    = 12;
const int   VV_SSR_BINARY_STEPS = VV_SSR_BIN_STEPS;
const float VV_SSR_THICKNESS    = 0.025; // reflection_configuration.pc.json
const float VV_SSR_FADE_DIST    = 0.90;  // reflection_configuration.pc.json

// Linear view depth (-z) from a standard 0..1 depth sample of a perspective projection (exact, no near/far needed)
float vvLinearFromProj(float depth01, mat4 proj) {
    // GL projection: ndcZ = (P22 z + P32) / -z  ->  -z = P32 / (ndcZ + P22)  (both negative)
    return proj[3][2] / min(depth01 * 2.0 - 1.0 + proj[2][2], -1e-7);
}

// Linear depth of the opaque scene at uv: vanilla depth, else (Voxy) LOD depth, else "sky" (-1)
float vvSsrSceneLin(sampler2D opaqueDepthTex, vec2 uv, mat4 proj) {
    float d = textureLod(opaqueDepthTex, uv, 0.0).r;
    if (d < 0.56) return -1.0;   // reject first-person hand pixels in depthtex1
    if (d < 0.999999) return vvLinearFromProj(d, proj);
#ifdef VV_LOD
    float dl = textureLod(VV_LOD_OPAQUE_DEPTH, uv, 0.0).r;
    if (dl < 0.999999) return vvLinearFromProj(dl, VV_LOD_PROJ);
#endif
    return -1.0;
}

// Returns vec4(reflectedColor.rgb, confidence in [0, 1]).
// maxDist: farthest reflected distance (vanilla far, or the Voxy LOD distance: LOD mountains are reflected too).
// The march interpolates screen xy and 1/w linearly (exact under perspective, independent of the far plane),
// so rays may run past the vanilla far plane into the LOD terrain.
vec4 traceBedrockWaterSSR(
    vec3 waterViewPos,
    vec3 viewDir,
    vec3 waterViewNormal,
    mat4 proj,
    float nearPlane,
    float maxDist,
    vec2 viewSize,
    sampler2D colorTex,
    sampler2D opaqueDepthTex,
    sampler2D flagTex
) {
#if VV_SSR_ENABLED == 0
    return vec4(0.0);
#endif
    vec3 R = reflect(viewDir, waterViewNormal);

    // Rays pointing strongly toward the camera quickly leave the view frustum
    float camFade = 1.0 - smoothstep(-0.1, 0.35, R.z);
    if (camFade <= 1e-4) {
        return vec4(0.0);
    }

    // Small normal bias avoids self-intersection with adjacent shoreline blocks
    float originDist = -waterViewPos.z;
    vec3 rayStart = waterViewPos + waterViewNormal * (0.04 + 0.002 * originDist);

    float maxRayDist = maxDist;
    if (R.z > 1e-7) {
        float distToNear = ((-nearPlane * 1.1) - rayStart.z) / R.z;
        maxRayDist = min(maxRayDist, max(distToNear, 0.0));
    }
    if (maxRayDist <= 0.1) {
        return vec4(0.0);
    }

    vec3 rayEnd = rayStart + R * maxRayDist;

    vec4 clipStart = proj * vec4(rayStart, 1.0);
    vec4 clipEnd   = proj * vec4(rayEnd, 1.0);
    float invWStart = 1.0 / clipStart.w;
    float invWEnd   = 1.0 / clipEnd.w;
    vec2 ssStart = (clipStart.xy * invWStart) * 0.5 + 0.5;
    if (ssStart.x < 0.0 || ssStart.x > 1.0 || ssStart.y < 0.0 || ssStart.y > 1.0) {
        return vec4(0.0);
    }
    vec2 ssEnd   = (clipEnd.xy * invWEnd) * 0.5 + 0.5;
    vec2 ssDelta = ssEnd - ssStart;

    // Clamp screen-space ray to [0, 1] viewport bounds so steps aren't wasted off-screen
    float tMax = 1.0;
    if (ssDelta.x >  1e-5) tMax = min(tMax, (1.0 - ssStart.x) / ssDelta.x);
    if (ssDelta.x < -1e-5) tMax = min(tMax, (0.0 - ssStart.x) / ssDelta.x);
    if (ssDelta.y >  1e-5) tMax = min(tMax, (1.0 - ssStart.y) / ssDelta.y);
    if (ssDelta.y < -1e-5) tMax = min(tMax, (0.0 - ssStart.y) / ssDelta.y);
    if (tMax <= 1e-4) {
        return vec4(0.0);
    }

    // Require at least a tiny screen-space travel
    vec2 ssSpan = ssDelta * tMax;
    float ssLen = length(ssSpan);
    if (ssLen < 1e-4) {
        return vec4(0.0);
    }

    float ssLenPx = length(ssSpan * viewSize);
    int numSteps = clamp(int(ceil(ssLenPx / VV_SSR_STRIDE_PX)), min(VV_SSR_MIN_STEPS, VV_SSR_MAX_STEPS), VV_SSR_MAX_STEPS);
    float dt = tMax / float(numSteps);
    vec2 dUv = ssDelta * dt;
    float dInvW = (invWEnd - invWStart) * dt;

    vec2 uv = ssStart;
    float invW = invWStart;
    float prevInvW = invWStart;

    bool hit = false;
    int hitStep = -1;
    vec2 hitUv = vec2(0.0);

    for (int i = 1; i <= numSteps; ++i) {
        uv += dUv;
        invW += dInvW;
        float sceneLin = vvSsrSceneLin(opaqueDepthTex, uv, proj);

        // Ignore sky pixels; test sceneLin * invW <= 1.0 before dividing (rayLin = 1 / invW)
        if (sceneLin > 0.0 && sceneLin * invW <= 1.0) {
            float rayLin = 1.0 / invW;
            float prevRayLin = 1.0 / prevInvW;
            float stepDepth = abs(rayLin - prevRayLin);
            float thickness = max(max(0.08 * sceneLin, stepDepth * 1.5), 0.5);

            // Bedrock SSRRayMarch line 196: scene <= ray && prevRay <= scene + thickness
            if (prevRayLin <= (sceneLin + thickness)) {
                hit = true;
                hitStep = i;
                hitUv = uv;
                break;
            }
        }
        prevInvW = invW;
    }

    if (!hit) {
        return vec4(0.0);
    }

    // Binary search refinement between (hitStep - 1) and hitStep (0 divisions across all steps)
    float lo = float(hitStep - 1);
    float hi = float(hitStep);
    float bestT = hi;
    for (int b = 0; b < VV_SSR_BINARY_STEPS; ++b) {
        float mid = 0.5 * (lo + hi);
        vec2 midUv = ssStart + dUv * mid;
        float midInvW = invWStart + dInvW * mid;
        float midSceneLin = vvSsrSceneLin(opaqueDepthTex, midUv, proj);

        if (midSceneLin > 0.0 && midSceneLin * midInvW < 1.0) {
            hi = mid;
            bestT = mid;
            hitUv = midUv;
        } else {
            lo = mid;
        }
    }

    // Confidence fading (Bedrock SSRRayMarch lines 249-266)
    vec2 ndc = clamp(abs(hitUv * 2.0 - 1.0), 0.0, 1.0);
    vec2 n2 = ndc * ndc;
    vec2 n4 = n2 * n2;
    float edgeX = 1.0 - n4.x * n4.x;
    float edgeY = 1.0 - n2.y * n4.y;
    float edgeFade = edgeX * edgeY;

    float distFade = 1.0 - smoothstep(VV_SSR_FADE_DIST, 1.0, bestT / float(numSteps));
    float confidence = clamp(min(edgeFade, distFade) * camFade, 0.0, 1.0);

    // Opaque name tag text (forward flag colortex4.b = 0.25, gbuffer_entity.fsh) sits in depthtex1 but is a screen
    // overlay, not a world surface: no reflection of it (it showed up in the water like a wall of white blocks)
    if (abs(textureLod(flagTex, hitUv, 0.0).b - 0.25) < 0.1) {
        return vec4(0.0);
    }
    vec3 hitColor = textureLod(colorTex, hitUv, 0.0).rgb;
    return vec4(max(hitColor, vec3(0.0)), confidence);
}
