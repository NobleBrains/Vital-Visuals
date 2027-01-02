#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Bedrock PopulateVolume (3D Froxel Scattering Injection)
// Spec: bedrock_shaders/PopulateVolume/Populate/Compute_0e55361420.glsl

layout(local_size_x = 8, local_size_y = 8, local_size_z = 4) in;
#include "/lib/config.glsl"
#if VV_VOL_RES == 1
const ivec3 workGroups = ivec3(32, 18, 16); // 256 x 144 x 64 froxels
#else
const ivec3 workGroups = ivec3(16, 9, 16);  // 128 x 72 x 64 froxels
#endif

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

// Precomputed once per 8x8x4 workgroup (saves 255/256 redundant time-of-day table lookups & matrix muls!)
shared vec3  sWorldLightDir;
shared vec3  sViewLightDir;
shared vec3  sLightRad;
shared vec3  sAmbientScatter;
shared float sFogCeil;
shared float sWaterFogEnd;
shared mat4  sShadowMVP;
shared vec4  sLightClipDir;
shared vec4  sAirAlbedoExt;
shared float sAirPhaseG;
shared float sSliceViewZ[4];
shared float sSliceLen[4];
shared vec4  sShadowStepX;
shared vec4  sShadowStepY;

#if defined(VV_DIM_OVERWORLD)
// Air beyond the shadow map (shadowDistance 128, froxels reach 250): Bedrock leaves it fully lit (SampleCascadedShadows:
// visibility starts at 1 and only cascade hits lower it), which makes everything far away glow when the sun sets behind
// a mountain. Ours: march towards the light in view space and test the opaque depth buffer; a surface in front of the
// march point (within a thickness that grows with the distance) blocks the light. Applied wherever the shadow map
// reports light: casters beyond the map are missing from it also for air inside the map.
float vvScreenSpaceLightVis(vec3 viewPos) {
    vec4 clipOrigin = gbufferProjection * vec4(viewPos, 1.0);
    float p22 = gbufferProjectionInverse[2][2];
    float p32 = gbufferProjectionInverse[3][2];
    float p23 = gbufferProjectionInverse[2][3];
    float p33 = gbufferProjectionInverse[3][3];
    float dist = 6.0;
    for (int i = 0; i < 14; i++) {
        float pz = -(viewPos.z + sViewLightDir.z * dist);
        if (pz < 0.5) break;
        vec4 clip = clipOrigin + sLightClipDir * dist;
        vec2 ndcXY = clip.xy / clip.w;
        if (any(greaterThan(abs(ndcXY), vec2(1.0)))) break;   // left the screen: unknown -> lit
        float d = textureLod(depthtex0, ndcXY * 0.5 + 0.5, 0.0).r;
        if (d < 1.0 && d >= 0.56) {
            float zNdc = d * 2.0 - 1.0;
            float sceneZ = -(p22 * zNdc + p32) / (p23 * zNdc + p33);
            if (sceneZ < pz && pz - sceneZ < max(24.0, 0.35 * dist)) return 0.0;
        }
        dist *= 1.45;
    }
    return 1.0;
}
#endif

void main() {
    ivec3 gid = ivec3(gl_GlobalInvocationID.xyz);

#if !defined(VV_DIM_OVERWORLD)
    if (gid.x >= VV_VOL_DIM_I.x || gid.y >= VV_VOL_DIM_I.y || gid.z >= VV_VOL_DIM_I.z) {
        return;
    }
    imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
    return;
#else
    if (gl_LocalInvocationIndex == 0u) {
        float brTime = fract(sunAngle - 0.25);
        float sunIllumOrbital  = vvSunIlluminance(brTime);
        float moonIllumOrbital = vvMoonIlluminance(brTime);
        float sunIllum  = sunIllumOrbital  * (1.0 - rainStrength);
        float moonIllum = moonIllumOrbital * (1.0 - rainStrength);
        vec3  sunCol    = vvSunColor(brTime);
        vec3  moonCol   = vvMoonColor(brTime);

        bool useSun = vvDirectionalIsSun(brTime);
        vec3 L = normalize(useSun ? sunPosition : moonPosition);
        sWorldLightDir = normalize(mat3(gbufferModelViewInverse) * L);
        sViewLightDir  = L;
        sLightRad      = useSun ? (sunCol * sunIllum * vvSunDirectionalFade(brTime)) : (moonCol * moonIllum * vvMoonDirectionalFade(brTime));

        vec3 skyTint;
        if (isEyeInWater == 1) {
            skyTint = vec3(0.083125, 0.49386, 0.860588);
        } else {
            skyTint = vvSkyAmbientColor(rainStrength);
        }
        float skyIntensity = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
        sAmbientScatter = (skyTint * skyIntensity) * VV_VOL_INV_4PI;
        sFogCeil        = vvGetBiomeFogCeiling();
        sWaterFogEnd    = vvGetActiveWaterFogEnd();
        sShadowMVP      = shadowProjection * shadowModelView;
        mat3 mvInv3     = mat3(gbufferModelViewInverse);
        sShadowStepX    = sShadowMVP * vec4(mvInv3[0] * (2.0 / VV_VOL_DIM.x * gbufferProjectionInverse[0][0]), 0.0);
        sShadowStepY    = sShadowMVP * vec4(mvInv3[1] * (2.0 / VV_VOL_DIM.y * gbufferProjectionInverse[1][1]), 0.0);
        sLightClipDir   = gbufferProjection * vec4(L, 0.0);
        sAirAlbedoExt   = vvAirAlbedoExt;
        sAirPhaseG      = vvAirPhase.x;
    }
    if (gl_LocalInvocationIndex < 4u) {
        float zIdx = float(gl_WorkGroupID.z * 4u + gl_LocalInvocationIndex);
        sSliceViewZ[gl_LocalInvocationIndex] = vvVolSliceToViewZ((zIdx + 0.5) / VV_VOL_DIM.z);
        sSliceLen[gl_LocalInvocationIndex]   = vvVolSliceToViewZ((zIdx + 1.0) / VV_VOL_DIM.z)
                                             - vvVolSliceToViewZ(zIdx / VV_VOL_DIM.z);
    }
    memoryBarrierShared();
    barrier();

    if (gid.x >= VV_VOL_DIM_I.x || gid.y >= VV_VOL_DIM_I.y || gid.z >= VV_VOL_DIM_I.z) {
        return;
    }

    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    if (isEyeInWater != 1 && eyeSkyLight <= 1e-4) {
        imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
        return;
    }

    vec2 froxelUv = (vec2(gid.xy) + vec2(0.5)) / VV_VOL_DIM.xy;
    float viewZ = sSliceViewZ[gl_LocalInvocationID.z];

    // Reconstruct view-space position along this pixel's ray at exact linear depth -viewZ
    vec4 rayClip = gbufferProjectionInverse * vec4(froxelUv * 2.0 - 1.0, 1.0, 1.0);
    vec3 rayView = rayClip.xyz / max(rayClip.w, 1e-5);
    vec3 viewPos = rayView * (viewZ / max(-rayView.z, 1e-5));
    vec3 viewDir = normalize(viewPos);

    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 worldPos  = playerPos + cameraPosition;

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
        sigmaT = sAirAlbedoExt.a * heightFactor * eyeSkyLight * mix(1.0, 2.0, rainStrength);
        sigmaS = sAirAlbedoExt.rgb * sigmaT;
        phaseG = sAirPhaseG;
    }
    if (sigmaT <= 1e-7) {
        imageStore(vvVolInject, gid, vec4(0.0, 0.0, 0.0, 0.0));
        return;
    }

    vec3 directScatter = vec3(0.0);
    if (dot(sLightRad, sLightRad) > 0.0) {
        // Shadow map visibility in 3D space -> crepuscular god rays & mountain shadows. 4 taps spread over the froxel
        // (stratified in x/y/depth) give a 0..1 lit fraction instead of a hard on/off per 16 x 18 px cell, so the
        // trilinear volume lookup turns shadow edges into smooth gradients. The shadow projection is affine:
        // tap = centre + per-axis deltas.
        float shadowVis = 1.0;
        vec4 spC = sShadowMVP * vec4(playerPos, 1.0);
        float edgeDist = max(abs(spC.x), abs(spC.y)) / max(spC.w, 1e-5);
        if (edgeDist < 0.98) {
            float sliceLen = sSliceLen[gl_LocalInvocationID.z];
            vec3 cellZ = mat3(gbufferModelViewInverse) * (viewDir * (sliceLen / max(-viewDir.z, 1e-5)));
            vec4 dX = sShadowStepX * viewZ;
            vec4 dY = sShadowStepY * viewZ;
            vec4 dZ = sShadowMVP * vec4(cellZ, 0.0);
            const vec3 taps[4] = vec3[4](vec3(-0.25, -0.25, -0.375), vec3( 0.25, -0.25,  0.125),
                                         vec3(-0.25,  0.25,  0.375), vec3( 0.25,  0.25, -0.125));
            float lit = 0.0;
            for (int t = 0; t < 4; t++) {
                vec4 sp = spC + dX * taps[t].x + dY * taps[t].y + dZ * taps[t].z;
                sp.xyz /= max(sp.w, 1e-5);
                if (abs(sp.x) >= 1.0 || abs(sp.y) >= 1.0 || sp.z <= -1.0 || sp.z >= 1.0) { lit += 1.0; continue; }
                sp.xy = distortShadowClip(sp.xy);
                sp.z *= 0.5;
                vec3 sCoord = sp.xyz * 0.5 + 0.5;
                float mapDepth = textureLod(shadowtex0, sCoord.xy, 0.0).r;
                lit += (sCoord.z - 0.0012 <= mapDepth) ? 1.0 : 0.0;
            }
            float fade = smoothstep(0.85, 0.98, edgeDist);
            shadowVis = mix(lit * 0.25, 1.0, fade);
        }

        // Casters beyond the map (a mountain more than 128 blocks away in front of the low sun) are missing from it,
        // also for air inside the map: test the depth buffer wherever the map reports light
        // Not under water: the water fog ends well inside the shadow map, so every caster is already in it, and the
        // depth buffer test treats near walls as 24+ blocks thick (rays vanished whenever a wall was on screen)
        if (shadowVis > 0.0 && isEyeInWater != 1) shadowVis = min(shadowVis, vvScreenSpaceLightVis(viewPos));

        // Cloud shadow in the air volume: Bedrock 9x9 PCF (~2.6 blocks), combined via min()
        // (SampleCascadedShadows lines 252, 291)
        if (shadowVis > 0.0) {
            shadowVis = min(shadowVis, sampleBedrockCloudShadow(vvCloudsTex, worldPos, sWorldLightDir, rainStrength, VV_CLOUD_SHADOW_PCF_VOLUME));
        }

        // Forward-scattered direct orbital light (dot(worldDir, sWorldLightDir) == dot(viewDir, sViewLightDir))
        if (shadowVis > 0.0) {
            float cosTheta = dot(viewDir, sViewLightDir);
            float phase = vvHenyeyGreenstein(cosTheta, phaseG);
            directScatter = sLightRad * (shadowVis * phase);
        }
    }

    vec3 inScatter = (directScatter + sAmbientScatter) * sigmaS;
    imageStore(vvVolInject, gid, vec4(inScatter, sigmaT));
#endif
}
