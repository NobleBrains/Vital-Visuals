// Vital Visuals — Bedrock Deferred Lighting Pass
//
// Spec:
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DirectionalLightingPass/Fragment_700ec0f779.glsl
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DiscreteIndirectCombinedLightingPass/Fragment_46030cc690.glsl
//   - bedrock_shaders/DeferredMixedResolutionSurfaceRadiance/SurfaceRadianceUpscalePass/Fragment_92c71cb2ed.glsl
//   - bedrock_config/lighting/{global,nether_lighting,end_lighting}.json
//   - bedrock_config/renderer/deferred_renderer.json

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/ibl.glsl"
#include "/lib/bedrock/fog.glsl"
#include "/lib/bedrock/ambient.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
uniform vec3 fogColor;   // before water.glsl (vvWaterDimAmbient)
#if defined(VV_DIM_OVERWORLD)
#include "/lib/bedrock/volumetrics.glsl"
#include "/lib/bedrock/water.glsl"
#define VV_SHADOW_SAMPLE
#include "/lib/bedrock/shadows.glsl"
#endif

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex13;
uniform sampler2D depthtex0;
#if defined(VV_DIM_OVERWORLD)
uniform sampler2D vvCloudsTex;
uniform sampler2D vvCausticsTex;
uniform sampler3D vvVolScatterSampler;
uniform int isEyeInWater;
#endif

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
#define VV_COLORED_LIGHT_SAMPLE
#include "/lib/bedrock/colored_light.glsl"
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform float frameTimeCounter;
#include "/lib/lod/lod_depth.glsl"

in vec2 vTexCoord;
flat in vec4 vTimeEye;
flat in vec4 vWorldSunUse;
flat in vec4 vWorldMoonInt;
#if defined(VV_DIM_OVERWORLD)
flat in vec3 vDirectLightDir;
flat in vec3 vWorldLightDir;
flat in vec3 vDirectLightRad;
flat in vec3 vSkyTint;
flat in vec4 vSkySun;
flat in vec4 vSkyMoon;
flat in vec4 vSkyZenith;
flat in vec4 vSkyHorizon;
flat in vec4 vSkyStops;
flat in vec4 vUpSkyMie;
flat in vec4 vUwFogGlare;
#endif

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;

vec3 reconstructViewPos(vec2 uv, float depth) {
    vec4 clip = vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 view = gbufferProjectionInverse * clip;
    return view.xyz / view.w;
}

void main() {
    float depth = texture(depthtex0, vTexCoord).r;

    float brTime           = vTimeEye.x;
    float sunIllumOrbital  = vTimeEye.y;
    float moonIllumOrbital = vTimeEye.z;
    float eyeSkyLight      = vTimeEye.w;

#if defined(VV_DIM_OVERWORLD)
    BedrockSkyParams skyP;
    skyP.sunCol      = vSkySun.rgb;
    skyP.sunIll      = vSkySun.a;
    skyP.moonCol     = vSkyMoon.rgb;
    skyP.moonIll     = vSkyMoon.a;
    skyP.zenith      = vSkyZenith.rgb;
    skyP.rayleighStr = vSkyZenith.a;
    skyP.horizon     = vSkyHorizon.rgb;
    skyP.sunMieStr   = vSkyHorizon.a;
    skyP.fogMin      = vSkyStops.x;
    skyP.fogStart    = vSkyStops.y;
    skyP.fogMieStart = vSkyStops.z;
    skyP.fogMax      = vSkyStops.w;
    skyP.moonMieStr  = vUpSkyMie.a;
    skyP.glareShape  = vUwFogGlare.a;
#endif

    vec3 viewPos = reconstructViewPos(vTexCoord, depth);
#if VV_DEBUG_VIEW == 14 && defined(VV_DIM_END)
    // Debug: vanilla fog distances as bars, full width = 1024 blocks (top half red = fogStart, bottom green = fogEnd;
    // a negative fogStart shows as a blue top half)
    { float v = vTexCoord.y > 0.5 ? fogStart : fogEnd;
      bool on = vTexCoord.x * 1024.0 < abs(v);
      outScene = vec4(vTexCoord.y > 0.5 && fogStart >= 0.0 && on ? 4.0 : 0.0, vTexCoord.y <= 0.5 && on ? 4.0 : 0.0,
                      vTexCoord.y > 0.5 && fogStart < 0.0 && on ? 4.0 : 0.0, 1.0); return; }
#endif
#if VV_DEBUG_VIEW == 13
    // Debug: material (colortex3) red = metalness, green = sqrt(emissive) (stored as is), blue = smoothness; sky black
    { vec4 mm = texture(colortex3, vTexCoord); vec3 lp;
      bool geo = depth < 0.999999 || vvLodViewPos(vTexCoord, depth, lp);
      outScene = geo ? vec4(vec3(mm.r, mm.g, 1.0 - mm.b) * 4.0, 1.0) : vec4(0.0, 0.0, 0.0, 1.0); return; }
#endif
#if VV_DEBUG_VIEW == 11 && defined(VV_LOD)
    // Debug: red = vanilla geometry, green = Voxy LOD behind empty vanilla depth, black = sky
    { float vd = texture(VV_LOD_OPAQUE_DEPTH, vTexCoord).r;
      outScene = vec4(depth < 0.999999 ? 4.0 : 0.0, (depth >= 0.999999 && vd < 0.999999) ? 4.0 : 0.0, 0.0, 1.0); return; }
#endif
    // Voxy LOD terrain behind empty vanilla depth is lit like near terrain
    vec3 lodViewPos;
    if (vvLodViewPos(vTexCoord, depth, lodViewPos)) {
        viewPos = lodViewPos;
        depth = 0.5;
    }
    float viewDist = length(viewPos);
    vec3 viewDir = viewPos / max(viewDist, 1e-6);
    vec3 worldDir = mat3(gbufferModelViewInverse) * viewDir;
    vec3 worldSunDir  = vWorldSunUse.xyz;
    vec3 worldMoonDir = vWorldMoonInt.xyz;

    // Sky pixels (depth >= 1.0): exact Bedrock Rayleigh + Mie scattering + Sun/Moon/Stars
    if (depth >= 0.999999) {
#if VV_DEBUG_VIEW == 5
        outScene = vec4(0.0, 0.0, 0.0, 1.0);
        return;
#endif
#if defined(VV_DIM_OVERWORLD)
        vec3 skyCol;
        if (isEyeInWater == 1) {
            // Exact Bedrock underwater sky (RenderDoc underwater_up_t6000: AtmosphericScattering = [0.5, 0, 0, 0],
            // SkyZenithColor = [0.0, 0.2, 0.2] -> 20x dimmer deep-blue sky, zero harsh mountain-vs-sky edge!)
            float cosSun = dot(worldDir, worldSunDir);
            float rayPhase = sunIllumOrbital * (0.75 * (cosSun * cosSun + 1.0)) + moonIllumOrbital * 0.75;
            skyCol = vec3(0.0, 0.2, 0.2) * (0.5 * VV_INV_4PI * rayPhase);
        } else {
            // Per-biome sky comes from the biome atmospherics/lighting curves (no extra scaling in Bedrock)
            skyCol = evaluateBedrockSkyFast(worldDir, worldSunDir, worldMoonDir, skyP);
        }
        float horizonMask = smoothstep(-0.08, -0.01, worldDir.y);
        vec3 celestial = max(texture(colortex0, vTexCoord).rgb, vec3(0.0)) * horizonMask;
        vec4 vol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, VV_VOL_FAR);
        // Bedrock draws SunMoonForwardPBR softly veiled through dense mist (pale_garden_water_noclouds)
        skyCol = skyCol * vol.a + vol.rgb + celestial * mix(vol.a, 1.0, 0.004);
        outScene = vec4(skyCol, 1.0);
#elif defined(VV_DIM_NETHER)
        vec3 netherFogCol = pow(max(fogColor, vec3(0.0)), vec3(2.2)) * VV_NETHER_AMBIENT;
        outScene = vec4(netherFogCol, 1.0);
#elif defined(VV_DIM_END)
        vec3 endSkyTex = max(texture(colortex0, vTexCoord).rgb, vec3(0.0));
        // Boss fog (dragon fight): vanilla then skips the End sky texture and draws the overworld sky setup instead
        // (clear colour above, dark void disc below the horizon -> hard edge). Use the mean starfield radiance,
        // the colour the boss fog fades terrain to (lib/bedrock/fog.glsl).
        if (fogStart >= 0.0 && fogEnd < 0.95 * far) endSkyTex = VV_END_SKY_MEAN;
        outScene = vec4(VV_FOG_END_COLOR + endSkyTex, 1.0);
#else
        outScene = texture(colortex0, vTexCoord);
#endif
        return;
    }

    vec4 lmData = texture(colortex4, vTexCoord);
    // Forward-shaded geometry (particles/translucent where colortex4.a < 0.5, opaque name tag text with
    // colortex4.b = 0.25, gbuffers_entities_translucent): keep as-is
    if (lmData.a < 0.5 || abs(lmData.b - 0.25) < 0.1) {
        outScene = texture(colortex0, vTexCoord);
        return;
    }

    vec4 albedoData = texture(colortex1, vTexCoord);
    vec3 albedoLin = pow(max(albedoData.rgb, vec3(0.0)), vec3(2.2));
    float blockLight = lmData.r;
    float skyLight   = lmData.g;

    vec3 totalRadiance;
    float uwAmbientMissing = 0.0;   // sky ambient per unit (albedo x skyTint) up to full sky light, see GAP-01 below

    // Beacon beam core (gbuffers_beaconbeam, colortex4.b = 0.0): uniform Vanilla radiance (no sun/shadow),
    // still receives distance fog, underwater fog, and 3D volumetrics below.
    if (lmData.b < 0.1) {
#if VV_DEBUG_VIEW == 5
        outScene = vec4(0.0, 0.0, 0.0, 1.0);
        return;
#endif
        // Exposure-normalized Vanilla radiance: cancels avgLum in final.fsh (contrast pivot & exposure)
        // so the beam stays equally bright up close (when the emissive beacon block pulls auto-exposure down),
        // from afar, day and night, and across dimensions.
        float beamRad = 14.0 * getBedrockAvgLuminance();
        totalRadiance = albedoLin * beamRad;
    } else {
    vec3 N = normalize(texture(colortex2, vTexCoord).rgb * 2.0 - 1.0);
    vec4 mers = texture(colortex3, vTexCoord);
    float metalness  = mers.r;
    // colortex3.g stores sqrt(emissive): with VV_EMISSIVE_MULT = 201 a linear 8-bit step (1/255) was 0.79 x albedo,
    // so small emissions (sculk fallback 0.0064 = 0..2 steps) flipped on and off with every animation frame.
    float emissive   = mers.g * mers.g;
    float roughness  = max(mers.b, 0.05);
    float subsurface = mers.a;

    vec3 V = -viewDir;

    // 1. Direct orbital lighting (Overworld only; Nether/End have no directional sun/moon)
    vec3 directDiff = vec3(0.0);
    vec3 directSpec = vec3(0.0);
    vec3 worldNormal = mat3(gbufferModelViewInverse) * N;

#if defined(VV_DIM_OVERWORLD) || VV_COLORED_LIGHT == 1
    vec3 playerPosRaw = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
#endif

#if defined(VV_DIM_OVERWORLD)
    // Bedrock DirectionalLightSkyLightHeuristic: dry caves (skyLight == 0) receive zero direct sunlight;
    // when underwater (isEyeInWater == 1) OR looking down at a deep ocean floor below sea level (y < 63,
    // where Java's GAP-01 attenuates skyLight to 0 even in open sunlit water), rely on real shadowtex0!
    float worldY = cameraPosition.y + playerPosRaw.y;
    bool openDeepSeafloor = (worldY < 62.9) && (viewDist < shadowDistance - 8.0);
    float rawNdL = dot(N, vDirectLightDir);
    bool hasDirectContrib = (rawNdL > 0.0 || subsurface > 0.0) && (dot(vDirectLightRad, vDirectLightRad) > 0.0);
#if VV_DEBUG_VIEW == 15
    hasDirectContrib = true;
#endif
    if ((skyLight > 1e-4 || isEyeInWater == 1 || openDeepSeafloor) && hasDirectContrib) {
        // Active orbital light: sun above the horizon, else moon (Bedrock DirectionalLightSource)
        bool useSun = (vWorldSunUse.w > 0.5);
        vec3 L = vDirectLightDir;
        vec3 lightRad = vDirectLightRad;

        // Real Iris shadow map with Bedrock pixel-aligned 1/16-block quantization
        // (DirectionalLightingPass/Fragment_700ec0f779.glsl lines 92-93, 179-182, 381-383)
        vec3 playerPos = playerPosRaw;
        vec3 worldLightDir = vWorldLightDir;
        bool isHand = abs(lmData.b - 0.75) < 0.1;
        // colortex13 is only needed for sharp-shadow quantization (non-hand) or underwater caustics
        vec3 geomWorldN = worldNormal;
        if ((VV_SHADOW_STYLE == 0 && !isHand) || (isEyeInWater == 1 && useSun)) {
            vec4 geomData = texture(colortex13, vTexCoord);
            if (geomData.a > 0.5) geomWorldN = normalize(geomData.rgb * 2.0 - 1.0);
        }
        vec3 quantPlayerPos = isHand
            ? (worldLightDir * 0.5)
            : (quantizeBedrockWorldPos(cameraPosition + playerPos, geomWorldN) - cameraPosition);
        float sssTransmittance;
        float shadow = sampleBedrockShadowSss(quantPlayerPos, isHand ? worldLightDir : worldNormal, worldLightDir,
                                              isHand ? 0.5 : -viewPos.z, subsurface, sssTransmittance);
#if VV_DEBUG_VIEW == 15
        { float cs = sampleBedrockCloudShadow(vvCloudsTex, cameraPosition + quantPlayerPos, worldLightDir, 0.0, 0.0);
          outScene = vec4(albedoLin * (cs < 0.999 ? 0.15 : 1.0) * (vvCloudState.w < 1.5 ? vec3(1.0, 0.3, 0.3) : vec3(1.0)) * 4.0, 1.0);
          return; }
#endif
        // Bedrock: cloud tap at the same quantized position, combined via min() and faded with shadow range
        if (shadow > 0.0 && -viewPos.z < shadowDistance) {
            float cloudShadow = sampleBedrockCloudShadow(vvCloudsTex, cameraPosition + quantPlayerPos, worldLightDir, rainStrength, 0.0);
            cloudShadow = mix(cloudShadow, 1.0, smoothstep(max(0.0, shadowDistance - min(shadowDistance * 0.1, 8.0)), shadowDistance, -viewPos.z));
            shadow = min(shadow, cloudShadow);
        }

        BedrockBrdfResult brdf = evaluateBedrockDirectBrdfSss(
            N, V, L, albedoLin, metalness, roughness, subsurface, shadow, sssTransmittance, lightRad
        );
        directDiff = brdf.diffuse;
        directSpec = brdf.specular;

        // Exact Bedrock CausticsMultiplierPass (Fragment_10f5aa68ff.glsl line 63):
        // Multiplicative caustics on direct underwater sunlight (never additive cyan glow!)
        if (isEyeInWater == 1 && useSun) {
            float causticsMult = evaluateBedrockCaustics(vvCausticsTex, cameraPosition + playerPos, geomWorldN, frameTimeCounter, 1.0);
            float upMask = clamp(geomWorldN.y, 0.0, 1.0);
            directDiff *= mix(1.0, causticsMult, upMask);
            directSpec *= mix(1.0, causticsMult, upMask);
        }
    }
#endif

#if VV_DEBUG_VIEW == 5
    // Bedrock DirectionalLightingPass rt0 outputs raw direct diffuse irradiance (without albedo)
    outScene = vec4(max(directDiff, vec3(0.0)), 1.0);
    return;
#endif

    // 2. Indirect diffuse ambient (DiscreteIndirectCombinedLightingPass, line 48)
#if VV_COLORED_LIGHT == 1
    if (blockLight > 0.0) {
        VV_SET_BLOCK_TINT(cameraPosition + playerPosRaw, worldNormal);
    }
#endif
    vec3 blockAmbient = bedrockBlockAmbient(blockLight);

    vec3 skyAmbient = vec3(0.0);
    float ambientFloor = VV_OVERWORLD_AMBIENT;

#if defined(VV_DIM_OVERWORLD)
    // Bedrock SkyAmbientLightColorIntensity: exact [0.083, 0.494, 0.861] underwater (RenderDoc underwater_t9000),
    // peak-normalized zenith sky tint in air
    vec3 skyTint = vSkyTint;
    float skyIntensity = vWorldMoonInt.w;
    // Bedrock mix(sky^5, sky^3, CameraLightIntensity.y) ambient curve (DiscreteIndirectCombinedLightingPass line 48)
    float effSkyLight = (isEyeInWater == 1) ? max(skyLight, 0.88) : skyLight;
    float skyCurve = bedrockSkyAmbientCurve(effSkyLight, VV_CAMERA_SKY_LIGHT);
    skyAmbient = skyTint * (skyIntensity * skyCurve);
    // GAP-01: Bedrock does not dim sky light through water; Java removes one level per water block.
    if (isEyeInWater != 1) {
        uwAmbientMissing = (1.0 - metalness) * skyIntensity * max(1.0 - skyCurve, 0.0);
    }
    ambientFloor = VV_OVERWORLD_AMBIENT;
#elif defined(VV_DIM_NETHER)
    ambientFloor = VV_NETHER_AMBIENT;
#elif defined(VV_DIM_END)
    ambientFloor = VV_END_AMBIENT;
#endif

    // No AO term here (DiscreteIndirectCombinedLightingPass line 48): Bedrock's vertex AO is part of the
    // albedo (RenderChunkPrepass), see lib/iris/gbuffer_opaque.fsh.
    vec3 indirectDiff = (1.0 - metalness) * max(blockAmbient + skyAmbient, vec3(ambientFloor));

    // 3. Indirect specular IBL (Overworld SkyProbe, fades out below skyLight 12/15)
    vec3 indirectSpec = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
    indirectSpec = evaluateBedrockSkyIblFast(
        worldDir, worldNormal, worldSunDir, worldMoonDir,
        albedoLin, metalness, roughness, skyLight,
        skyP, vUpSkyMie.xyz
    ); // DeferredIndirectSpecular has no AO input either
#endif

    // 4. Emissive (SurfaceRadianceUpscalePass, line 156: desaturation=0.0, multiplier=1.0)
    totalRadiance = albedoLin * (directDiff + indirectDiff + emissive * VV_EMISSIVE_MULT)
                  + directSpec + indirectSpec;
    }

    // 5. Bedrock Distance Fog FIRST, then 3D Froxel VolumeScattering SECOND
    // (Exact order from SurfaceRadianceUpscalePass/Fragment_92c71cb2ed.glsl line 267:
    //  vol.rgb + mix(surfaceRad, distFogCol, distFogFactor) * vol.a)
#if defined(VV_DIM_OVERWORLD)
    float distFogFactor = 0.0;
    if (isEyeInWater == 1) {
        // Exact Bedrock underwater transition_fog (default_fog_setting.json -> water.transition_fog:
        // pulls fog close on dive-in and smoothly adapts out over 5s -> 30s to full fog_end)
        totalRadiance = mix(totalRadiance, vUwFogGlare.xyz, vvUnderwaterFogFactor(viewDist));
    } else {
        totalRadiance = applyBedrockDistanceFogFast(
            totalRadiance, viewDist, VV_FOG_FAR,
            worldDir, worldSunDir, worldMoonDir,
            rainStrength, skyLight, eyeSkyLight, skyP, distFogFactor
        );
    }
    float volSkyVis = (isEyeInWater == 1) ? 1.0 : clamp(max(eyeSkyLight, skyLight), 0.0, 1.0);
    vec4 vol = vec4(0.0, 0.0, 0.0, 1.0);
    if (volSkyVis > 0.0) {
        vol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -viewPos.z);
        totalRadiance = mix(totalRadiance, totalRadiance * vol.a + vol.rgb, volSkyVis);
    }
    // colortex0.a for composite1.fsh: 2 = lit here (particles / forward geometry drawn later end up at alpha <= 1),
    // < 0 = lit here and -alpha is the sky ambient missing under water (GAP-01)
    float outAlpha = 2.0;
    if (uwAmbientMissing > 1e-6) {
        // Distance fog and volumetrics are affine in the surface radiance: their slope is (1 - distFogFactor) * volAtt
        float att = (1.0 - distFogFactor) * mix(1.0, vol.a, volSkyVis);
        outAlpha = min(-uwAmbientMissing * max(att, 0.0), -1e-6);   // < 0: composite1.fsh reads max(-alpha, 0)
    }
#else
    totalRadiance = applyBedrockDistanceFog(
        totalRadiance, viewDist, VV_FOG_FAR,
        worldDir, worldSunDir, worldMoonDir,
        brTime, rainStrength, thunderStrength,
        skyLight, eyeSkyLight, fogColor
    );
#endif

#if defined(VV_DIM_OVERWORLD)
    outScene = vec4(max(totalRadiance, vec3(0.0)), outAlpha);
#else
    outScene = vec4(max(totalRadiance, vec3(0.0)), 1.0);
#endif
}
