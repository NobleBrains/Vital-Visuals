#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Bedrock PopulateVolume (3D Froxel Scattering Injection)
// Spec: bedrock_shaders/PopulateVolume/Populate/Compute_0e55361420.glsl

layout(local_size_x = 8, local_size_y = 8, local_size_z = 4) in;
const ivec3 workGroups = ivec3(16, 9, 16); // 128 x 72 x 64 froxels

#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/volumetrics.glsl"
#include "/lib/bedrock/biome_medium.glsl"

#if defined(VV_DIM_OVERWORLD)
#define VV_SHADOW_SAMPLE
#include "/lib/bedrock/shadows.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
uniform sampler2D vvCloudsTex;
#endif

layout(rgba16f) uniform writeonly image3D vvVolInject;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferProjection;
uniform sampler2D depthtex0;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform int isEyeInWater;
uniform ivec2 eyeBrightnessSmooth;
uniform float frameTimeCounter;

// Precomputed once per 8x8x4 workgroup (saves 255/256 redundant time-of-day table lookups!)
shared vec3  sWorldLightDir;
shared vec3  sViewLightDir;
shared vec3  sLightRad;
shared vec3  sAmbientScatter;
shared float sFogCeil;
shared float sWaterFogEnd;

#if defined(VV_DIM_OVERWORLD)
// Air beyond the shadow map (shadowDistance 128, froxels reach 250): Bedrock leaves it fully lit (SampleCascadedShadows:
// visibility starts at 1 and only cascade hits lower it), which makes everything far away glow when the sun sets behind
// a mountain. Ours: march towards the light in view space and test the opaque depth buffer; a surface in front of the
// march point (within a thickness that grows with the distance) blocks the light. Applied wherever the shadow map
// reports light: casters beyond the map are missing from it also for air inside the map.
float vvScreenSpaceLightVis(vec3 viewPos, vec3 viewLightDir) {
    float dist = 6.0;
    for (int i = 0; i < 14; i++) {
        vec3 p = viewPos + viewLightDir * dist;
        if (p.z > -0.5) break;
        vec4 clip = gbufferProjection * vec4(p, 1.0);
        vec3 ndc = clip.xyz / clip.w;
        if (any(greaterThan(abs(ndc.xy), vec2(1.0)))) break;   // left the screen: unknown -> lit
        float d = textureLod(depthtex0, ndc.xy * 0.5 + 0.5, 0.0).r;
        if (d < 1.0) {
            vec4 sv = gbufferProjectionInverse * vec4(ndc.xy, d * 2.0 - 1.0, 1.0);
            float sceneZ = -sv.z / sv.w;
            float pz = -p.z;
            if (sceneZ < pz && pz - sceneZ < max(24.0, 0.35 * dist)) return 0.0;
        }
        dist *= 1.45;
    }
    return 1.0;
}
#endif

void main() {
    ivec3 gid = ivec3(gl_GlobalInvocationID.xyz);
    if (gid.x >= VV_VOL_DIM_I.x || gid.y >= VV_VOL_DIM_I.y || gid.z >= VV_VOL_DIM_I.z) {
        return;
    }

#if !defined(VV_DIM_OVERWORLD)
    imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
    return;
#else
    if (gl_LocalInvocationIndex == 0u) {
        float brTime = fract(sunAngle - 0.25);
        float sunIllum  = vvSunIlluminance(brTime) * (1.0 - rainStrength);
        float moonIllum = vvMoonIlluminance(brTime) * (1.0 - rainStrength);
        vec3  sunCol    = vvSunColor(brTime);
        vec3  moonCol   = vvMoonColor(brTime);

        bool useSun = vvDirectionalIsSun(brTime);
        vec3 L = normalize(useSun ? sunPosition : moonPosition);
        sWorldLightDir = normalize(mat3(gbufferModelViewInverse) * L);
        sViewLightDir  = L;
        sLightRad      = useSun ? (sunCol * sunIllum) : (moonCol * moonIllum * vvMoonDirectionalFade(brTime));

        vec3 skyTint;
        if (isEyeInWater == 1) {
            skyTint = vec3(0.083125, 0.49386, 0.860588);
        } else {
            skyTint = vvSkyAmbientColor(rainStrength);
        }
        float skyIntensity = vvSkyAmbientIntensity(vvSunIlluminance(brTime), vvMoonIlluminance(brTime));
        sAmbientScatter = (skyTint * skyIntensity) * VV_VOL_INV_4PI;
        sFogCeil        = vvGetBiomeFogCeiling();
        sWaterFogEnd    = vvGetActiveWaterFogEnd();
    }
    barrier();

    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    if (isEyeInWater != 1 && eyeSkyLight <= 1e-4) {
        imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
        return;
    }

    vec3 froxelUvw = (vec3(gid) + vec3(0.5)) / VV_VOL_DIM;
    float viewZ = vvVolSliceToViewZ(froxelUvw.z);

    // Reconstruct view-space position along this pixel's ray at exact linear depth -viewZ
    vec4 rayClip = gbufferProjectionInverse * vec4(froxelUvw.xy * 2.0 - 1.0, 1.0, 1.0);
    vec3 rayView = rayClip.xyz / max(rayClip.w, 1e-5);
    vec3 viewPos = rayView * (viewZ / max(-rayView.z, 1e-5));
    vec3 viewDir = normalize(viewPos);

    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 worldPos  = playerPos + cameraPosition;
    vec3 worldDir  = normalize(mat3(gbufferModelViewInverse) * viewDir);

    float sigmaT;
    vec3 sigmaS;
    float phaseG;
    if (isEyeInWater == 1) {
        // Exact Bedrock underwater 3D Froxel medium (PopulateVolume Compute_91f37fefcf.glsl lines 156-159,
        // RenderDoc underwater_t9000: WaterAlbedoExtinction = [0.022877, 0.254416, 0.927091, 0.112349], g = 0.6,
        // FogAndDistanceControl fades extinction to 0 at active transition_fog waterFogEnd)
        float distFade = 1.0 - clamp(viewZ / max(sWaterFogEnd, 1.0), 0.0, 1.0);
        sigmaT = 0.112349 * distFade;
        sigmaS = vec3(0.022877, 0.254416, 0.927091) * sigmaT;
        phaseG = 0.6;
    } else {
        // Exact Bedrock height fog (PopulateVolume Compute_91f37fefcf.glsl line 155):
        // clamp(HeightFogScaleBias.x * playerPos.y + HeightFogScaleBias.y, 0.0, 1.0)
        // where HeightFogScaleBias = [-1.0, zero_density_height - cameraPosition.y] -> clamp(fogCeil - worldPos.y, 0.0, 1.0)
        float heightFactor = clamp(sFogCeil - worldPos.y, 0.0, 1.0);
        // Per-biome air medium (PopulateVolume lines 155-159): extinction = height * AirAlbedoExtinction.w,
        // scattering = albedo * extinction. eyeSkyLight and the rain boost are Iris-side compromises.
        sigmaT = vvAirAlbedoExt.a * heightFactor * eyeSkyLight * mix(1.0, 2.0, rainStrength);
        sigmaS = vvAirAlbedoExt.rgb * sigmaT;
        phaseG = vvAirPhase.x;
    }
    if (sigmaT <= 1e-7) {
        imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
        return;
    }

    // 1-tap shadow map visibility in 3D space -> true crepuscular god-rays & mountain shadows
    float shadowVis = 1.0;
    vec4 sp = shadowProjection * (shadowModelView * vec4(playerPos, 1.0));
    sp.xyz /= max(sp.w, 1e-5);
    float edgeDist = max(abs(sp.x), abs(sp.y));
    bool inMap = edgeDist < 0.98 && sp.z > -1.0 && sp.z < 1.0;
    if (inMap) {
        sp.xy = distortShadowClip(sp.xy);
        sp.z *= 0.5;
        vec3 sCoord = sp.xyz * 0.5 + 0.5;
        float mapDepth = textureLod(shadowtex0, sCoord.xy, 0.0).r;
        float lit = (sCoord.z - 0.0012 <= mapDepth) ? 1.0 : 0.0;
        float fade = smoothstep(0.85, 0.98, edgeDist);
        shadowVis = mix(lit, 1.0, fade);
    }

    // Casters beyond the map (a mountain more than 128 blocks away in front of the low sun) are missing from it,
    // also for air inside the map: test the depth buffer wherever the map reports light
    if (shadowVis > 0.0) shadowVis = min(shadowVis, vvScreenSpaceLightVis(viewPos, sViewLightDir));

    // Cloud shadow in the air volume: Bedrock 9x9 PCF (~2.6 blocks), combined via min()
    // (SampleCascadedShadows lines 252, 291)
    shadowVis = min(shadowVis, sampleBedrockCloudShadow(vvCloudsTex, worldPos, sWorldLightDir, rainStrength, VV_CLOUD_SHADOW_PCF_VOLUME));

    // Forward-scattered direct orbital light (Henyey-Greenstein, air = g.x, underwater = g.y = 0.6)
    float cosTheta = dot(worldDir, sWorldLightDir);
    float phase = vvHenyeyGreenstein(cosTheta, phaseG);
    vec3 directScatter = sLightRad * shadowVis * phase;

    vec3 inScatter = (directScatter + sAmbientScatter) * sigmaS;
    imageStore(vvVolInject, gid, vec4(inScatter, sigmaT));
#endif
}
