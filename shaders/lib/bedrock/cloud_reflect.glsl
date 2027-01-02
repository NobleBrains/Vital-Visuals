// Vital Visuals — cloud reflection on water (Standard look, not in Bedrock)
//
// Where the water SSR finds nothing, the reflected ray is intersected with the cloud layer. Coverage comes from
// the vanilla clouds.png with the drift tracked by lib/bedrock/cloud_track.glsl (same as the cloud shadows), so
// the reflected clouds match the visible ones. The underside is lit like gbuffers_clouds.fsh (ambient, forward
// in-scattering, wrapped back-lit diffuse) and fades into the sky at the vanilla cloud distance.
// Needs: shadows.glsl (bedrockCloudCoverage, VV_CLOUD_CELL), cloud_track.glsl, fog.glsl (far).

#ifndef VV_CLOUD_REFLECT_GLSL
#define VV_CLOUD_REFLECT_GLSL

#include "/lib/config.glsl"

// rgb = cloud radiance, a = coverage (0 = no cloud: keep the sky reflection)
vec4 vvCloudReflection(sampler2D cloudsTex, vec3 originWorld, vec3 R, vec3 lightDir, vec3 lightRad,
                       vec3 skyAmb) {
    float bottom = vvCloudState.y;
    if (vvCloudState.w < 1.5 || R.y < 0.02 || originWorld.y >= bottom) return vec4(0.0);
    float t = (bottom - originWorld.y) / R.y;
    vec3 hit = originWorld + R * t;
    float dist = length(hit - cameraPosition);
    float fade = clamp(dist / (3.0 * far) - 0.9, 0.0, 1.0);   // gbuffers_clouds distance fade into the sky
    if (fade >= 1.0) return vec4(0.0);

    // Box filter grows with the hit distance: soft cloud edges, no shimmer on waves far away
    vec2 cellPos = (hit.xz + vec2(vvCloudState.x, VV_CLOUD_Z_OFFSET)) / VV_CLOUD_CELL;
    float coverage = bedrockCloudCoverage(cloudsTex, cellPos, clamp(t * 0.015, 1.0, 10.0));
    coverage *= 1.0 - fade;
    if (coverage <= 1e-3) return vec4(0.0);

    // Lighting of the cloud underside (gbuffers_clouds.fsh, normal pointing down) with the vanilla cloud colour the
    // cloud pass stored (dark at night / in rain; white until the clouds were on screen once)
    vec3 cloudCol = (vvCloudColor.a > 0.5) ? vvCloudColor.rgb : vec3(1.0);
    const float maxD = 16.0, sigma = 0.0625, g = 0.5, wrap = 0.307;
    float T = min(maxD, VV_CLOUD_THICKNESS / R.y);
    vec3 color = cloudCol * skyAmb;
    float yMid = bottom + 0.5 * VV_CLOUD_THICKNESS;
    float Tl = (lightDir.y > 0.0) ? min(maxD, (bottom + VV_CLOUD_THICKNESS - yMid) / lightDir.y) : maxD;
    float d = (1.0 + g * g) + 2.0 * g * dot(lightDir, -R);
    float invD = inversesqrt(d);
    float phase = (0.0795774685 * (1.0 - g * g)) * (invD * invD * invD);
    color += lightRad * phase * exp(-Tl * sigma) * (1.0 - smoothstep(0.0, maxD, T * 0.5));
    float NdL = -lightDir.y;
    const float invWrapDen = 1.0 / ((1.0 + wrap) * (1.0 + wrap));
    color += cloudCol * 0.3183098734 * (max((NdL + wrap) * invWrapDen, 0.0)
                             + max((-NdL + wrap) * invWrapDen, 0.0) * (1.0 - smoothstep(0.0, maxD, T))) * lightRad;
    return vec4(color, coverage);
}

// ---- Lightning bolt reflection -------------------------------------------------------------------------------
// The bolt is drawn after deferred and is not in depthtex1, so the water SSR never hits it. Iris'
// lightningBoltPosition (camera relative, w = 1 while a bolt exists) gives its base: the bolt is treated as a
// glowing vertical column, and the reflected ray adds its glow by how close it passes (soft, wider with distance:
// rippled water smears the mirror image anyway).
#include "/lib/bedrock/exposure.glsl"
uniform vec4 lightningBoltPosition;

vec3 vvBoltReflection(vec3 surfPlayerPos, vec3 R) {
    if (lightningBoltPosition.w < 0.5) return vec3(0.0);
    vec3 B = lightningBoltPosition.xyz;
    float rr = dot(R.xz, R.xz);
    if (rr < 1e-6 || R.y <= 0.0) return vec3(0.0);
    float t = dot(B.xz - surfPlayerPos.xz, R.xz) / rr;   // closest approach to the bolt axis in xz
    if (t <= 0.0) return vec3(0.0);
    // Height above the water surface where the ray passes (the bolt strikes ground / water; only the part above the
    // reflecting surface is mirrored, so the surface is used as the base instead of lightningBoltPosition.y)
    float y = t * R.y;
    if (y < 0.0 || y > 160.0) return vec3(0.0);
    float miss = length(surfPlayerPos.xz + R.xz * t - B.xz);
    float w = 0.8 + 0.01 * t;                           // core width + distance blur
    float glow = exp(-0.5 * (miss * miss) / (w * w)) + 0.15 * exp(-0.5 * (miss * miss) / (16.0 * w * w));
    return vec3(0.82, 0.86, 1.0) * (28.0 * getBedrockAvgLuminance() * 0.6) * glow;
}

#endif
