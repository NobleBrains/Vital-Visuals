// Vital Visuals — water composite, shared by two passes:
//   composite.fsh  (VV_SSR_PASS, scale 0.5): only the water screen-space reflections, at half resolution, into
//                  colortex7 (premultiplied colour) / colortex8.rg (mask, water distance); free until the bloom chain (composite10+)
//   composite1.fsh: water surface / underside shading with the upsampled reflections, glass and overlay on top
// Half-resolution SSR: 2.15 -> ~0.6 ms in water_noon at 2057x1286.

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/fog.glsl"
#include "/lib/bedrock/ssr.glsl"
#include "/lib/bedrock/water.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
#include "/lib/bedrock/water_dist.glsl"
#if defined(VV_DIM_OVERWORLD)
#include "/lib/bedrock/volumetrics.glsl"
#define VV_SHADOW_SAMPLE
#include "/lib/bedrock/shadows.glsl"
#endif

uniform sampler2D colortex0;
uniform sampler2D colortex14;   // rain/snow + particles, premultiplied (gbuffers_weather / gbuffers_textured)
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;   // vanilla water distance (gbuffers_water, lib/bedrock/water_dist.glsl)
uniform sampler2D colortex5;   // translucents in front of the water: premultiplied colour (gbuffers_water)
uniform sampler2D colortex6;   // ... and their coverage (.r)
uniform sampler2D colortex4;
uniform sampler2D colortex13;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D vvCausticsTex;
uniform sampler2D vvCloudsTex;
#if defined(VV_DIM_OVERWORLD)
uniform sampler3D vvVolScatterSampler;
#endif

uniform mat4 gbufferProjection;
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
uniform float near;
#include "/lib/lod/lod_depth.glsl"
uniform vec3 fogColor;
uniform int isEyeInWater;

in vec2 vTexCoord;

#if defined(VV_SSR_PASS)
/* RENDERTARGETS: 7,8 */
layout(location = 0) out vec4 outSsrColor;
layout(location = 1) out vec4 outSsrMask;
vec4 outScene;   // the shading path's writes go nowhere in this pass
vec4 vvSampleHalfResSsr(vec2 uv, float waterDist) { return vec4(0.0); }   // the shading path after the trace is unreachable here
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;
uniform sampler2D colortex7;
uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

// Half-resolution reflections (composite.fsh) in the lower-left quarter: colortex7 = colour x mask, colortex8 =
// (mask, water distance). Bilinear weights times a water-distance similarity, so a full-resolution pixel only takes
// reflections traced from the same surface (plain bilinear put a bright sky-reflection line along shorelines).
vec4 vvSampleHalfResSsr(vec2 uv, float waterDist) {
    vec2 res = vec2(viewWidth, viewHeight);
    ivec2 maxTexel = ivec2(res * 0.5) - 1;
    vec2 p = uv * 0.5 * res - 0.5;
    ivec2 i0 = ivec2(floor(p));
    vec2 f = p - floor(p);
    float tol = 0.04 * waterDist + 0.5;
    vec3 col = vec3(0.0), colB = vec3(0.0);
    float mask = 0.0, maskB = 0.0, wSum = 0.0;
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2(k & 1, k >> 1);
        ivec2 q = clamp(i0 + o, ivec2(0), maxTexel);
        vec3 c = texelFetch(colortex7, q, 0).rgb;
        vec2 md = texelFetch(colortex8, q, 0).rg;
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = md.g > 0.0 ? clamp(1.0 - abs(md.g - waterDist) / tol, 0.0, 1.0) : 0.0;
        colB += c * wb; maskB += md.r * wb;
        col += c * wb * wd; mask += md.r * wb * wd; wSum += wb * wd;
    }
    if (wSum > 1e-3) { col /= wSum; mask /= wSum; } else { col = colB; mask = maskB; }
    return vec4(mask > 1e-4 ? col / mask : vec3(0.0), clamp(mask, 0.0, 1.0));
}
#endif

vec3 reconstructViewPos(vec2 uv, float d) {
    vec4 clip = vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    vec4 view = gbufferProjectionInverse * clip;
    return view.xyz / view.w;
}

#if !defined(VV_SSR_PASS)
#include "/lib/bedrock/status_fog.glsl"
#endif

float vvFrontCover = 0.0;       // translucents in front of the water pixel (set in vvCompositeMain)
vec3  vvFrontColor = vec3(0.0);

// Vanilla water surface: along the pixel ray at the distance gbuffers_water stored (depthtex0 may belong to glass in
// front of the water, which now lives in the overlay)
vec3 vvVanillaWaterViewPos(vec2 uv, float depth0) {
    vec3 dir = normalize(reconstructViewPos(uv, depth0));
    return dir * vvDecodeWaterDist(texture(colortex3, uv).rg);
}

void vvCompositeMain() {
    vec4 scene = texture(colortex0, vTexCoord);
#if VV_DEBUG_VIEW == 5 || VV_DEBUG_VIEW == 6
    // Pass 1 (Direct Light) and Pass 2 (Deferred Combine + Sky + 3D Volumetrics) must stay untouched by composite water pass
    outScene = scene;
    return;
#endif
    float depth0 = texture(depthtex0, vTexCoord).r;
    float depth1 = texture(depthtex1, vTexCoord).r;
    // Voxy LOD terrain behind the water / behind empty vanilla depth counts as opaque geometry
    vec3 lodOpaqueViewPos;
    bool opaqueIsLod = vvLodViewPos(vTexCoord, depth1, lodOpaqueViewPos);
    bool opaqueIsSky = (depth1 >= 0.999999) && !opaqueIsLod;
    vec4 lmData  = texture(colortex4, vTexCoord);

    // Voxy LOD water: in front of the LOD opaque depth, vanilla depth empty (lib/voxy/translucent.glsl)
    vec3 lodWaterViewPos;
    bool waterIsLod = vvLodTransViewPos(vTexCoord, depth0, lodWaterViewPos);
    vec2 waterUv = vTexCoord;   // where the water G-buffer data (colortex2/4) is read
    if (!waterIsLod && opaqueIsLod) {
        vec3 fillPos; vec2 fillUv;
        if (vvLodWaterCrackFill(vTexCoord, fillPos, fillUv)) {
            vec4 fillLm = texture(colortex4, fillUv);
            if (abs(fillLm.b - 0.5) < 0.1) {
                waterIsLod = true; lodWaterViewPos = fillPos; waterUv = fillUv; lmData = fillLm;
            }
        }
    }
    bool isWaterSurface = (depth0 < depth1 || waterIsLod) && (abs(lmData.b - 0.5) < 0.1);
    if (isWaterSurface) {
        // Glass/ice in front of the water is blended into colortex0 (S' = S * (1 - c) + F, alpha likewise): take it
        // out, shade the water from the seafloor S alone, lay it over again in main()
        vvFrontCover = clamp(texture(colortex6, vTexCoord).r, 0.0, 1.0);
        if (vvFrontCover > 0.002) {
            vvFrontColor = texture(colortex5, vTexCoord).rgb;
            float inv = 1.0 / max(1.0 - vvFrontCover, 0.02);
            scene = vec4(max(scene.rgb - vvFrontColor, vec3(0.0)) * inv, (scene.a - vvFrontCover) * inv);
        }
    }
#if VV_DEBUG_VIEW == 12
    // Debug: red = vanilla water, green = LOD water, blue = LOD opaque, white = LOD translucent without water flag
    outScene = vec4(isWaterSurface && !waterIsLod ? 4.0 : 0.0, isWaterSurface && waterIsLod ? 4.0 : 0.0,
                    opaqueIsLod && !waterIsLod ? 4.0 : 0.0, 1.0);
    if (waterIsLod && !isWaterSurface) outScene = vec4(4.0);
    return;
#endif
    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float brTime = fract(sunAngle - 0.25);

    // Camera is underwater (isEyeInWater == 1)
    if (isEyeInWater == 1) {
        vec3 opaqueViewPos = opaqueIsLod ? lodOpaqueViewPos : reconstructViewPos(vTexCoord, depth1);
        float opaqueDist = opaqueIsSky ? vvGetWaterFogEnd() : length(opaqueViewPos);

        if (isWaterSurface) {
            // Looking up at the underside of the water surface
            vec3 waterViewPos = waterIsLod ? lodWaterViewPos : vvVanillaWaterViewPos(vTexCoord, depth0);
            float waterDist   = length(waterViewPos);
            vec3 viewDir      = normalize(waterViewPos);
            vec3 worldDir     = normalize((gbufferModelViewInverse * vec4(viewDir, 0.0)).xyz);
            vec3 waterViewN   = normalize(texture(colortex2, waterUv).rgb * 2.0 - 1.0);
            vec3 worldN       = normalize(mat3(gbufferModelViewInverse) * waterViewN);

#if defined(VV_DIM_OVERWORLD)
            vec4 vol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -waterViewPos.z);
#else
            vec4 vol = vec4(0.0, 0.0, 0.0, 1.0);
#endif
            vec3 underWaterCol = shadeBedrockWaterUnderside(scene.rgb, waterDist, worldDir, worldN, vol, brTime);
            outScene = vec4(max(underWaterCol, vec3(0.0)), 1.0);
            return;
        }

        // Underwater opaque terrain / kelp already received exact Bedrock multiplicative caustics
        // and shadowed 3D Froxel water VolumeScattering in deferred.csh + deferred_lighting.glsl!
        outScene = scene;
        return;
    }

    if (!isWaterSurface) {
        outScene = scene;
        return;
    }

    vec3 waterViewPos  = waterIsLod ? lodWaterViewPos : vvVanillaWaterViewPos(vTexCoord, depth0);
    vec3 opaqueViewPos = opaqueIsLod ? lodOpaqueViewPos : reconstructViewPos(vTexCoord, depth1);
    float waterDist  = length(waterViewPos);
    float opaqueDist = opaqueIsSky ? VV_FOG_FAR : length(opaqueViewPos);

    vec3 viewDir = normalize(waterViewPos);
    vec3 worldDir = normalize((gbufferModelViewInverse * vec4(viewDir, 0.0)).xyz);
    vec3 waterViewN = normalize(texture(colortex2, waterUv).rgb * 2.0 - 1.0);
    vec3 worldN = normalize(mat3(gbufferModelViewInverse) * waterViewN);

#if defined(VV_SSR_PASS)
    {
        vec4 ssrHalf = traceBedrockWaterSSR(waterViewPos, waterViewN, gbufferProjection, near, VV_FOG_FAR, colortex0, depthtex1);
        outSsrColor = vec4(ssrHalf.rgb * ssrHalf.a, 1.0);
        outSsrMask  = vec4(ssrHalf.a, length(waterViewPos), 0.0, 1.0);
        return;
    }
#endif
    // Apply exact Bedrock multiplicative CausticsMultiplierPass to sunlit seafloor viewed from above water
    vec3 seafloorRad = scene.rgb;
    if (!opaqueIsSky) {
        vec3 opaquePlayerPos = (gbufferModelViewInverse * vec4(opaqueViewPos, 1.0)).xyz;
        vec3 waterPlayerPosC = (gbufferModelViewInverse * vec4(waterViewPos,  1.0)).xyz;
        vec3 opaqueWorldPos  = cameraPosition + opaquePlayerPos;
        vec3 waterWorldPosC  = cameraPosition + waterPlayerPosC;
        // Only nearly-flat horizontal water surfaces (oceans/lakes/rivers, worldN.y > 0.85) project caustics
        // onto blocks below them (prevents false caustics through sloped flowing streams & waterfalls)
        float waterTopMask = smoothstep(0.85, 0.95, worldN.y);
        float belowWater   = step(opaqueWorldPos.y, waterWorldPosC.y + 0.05);
        // GAP-01: Bedrock sky ambient on surfaces under water (deferred_lighting.glsl stores the part missing up to
        // full sky light, already attenuated by distance fog / volumetrics, as -alpha; forward pixels have alpha >= 0).
        // Bedrock carries the sky light of the water surface down unattenuated, so the floor gets the surface's sky
        // light: scaled by the ambient curve of the water pixel's own sky light (open sea 1 -> full, cave lake 0 -> none).
        if (belowWater > 0.5) {
            vec3 floorAlbedo = pow(max(texture(colortex1, vTexCoord).rgb, vec3(0.0)), vec3(2.2));
            float surfaceSky = bedrockSkyAmbientCurve(clamp(lmData.g, 0.0, 1.0), VV_CAMERA_SKY_LIGHT);
            seafloorRad += floorAlbedo * vvSkyAmbientColor(rainStrength) * (max(-scene.a, 0.0) * surfaceSky);
        }
#if defined(VV_DIM_OVERWORLD)
        // Bedrock CausticsMultiplierPass (CausticsParameters.x = 1 also with the camera above water, kelp_dusk_t12500)
        // multiplies only the DIRECT sunlight (deferred_lighting.glsl does this when the camera is under water).
        // deferred cannot know the water here, so composite adds the caustic change of the direct diffuse term:
        //   albedo * direct * (caustics - 1), direct = Bedrock diffuse (1 - F) / pi * NdL * shadow * clouds * sun,
        // attenuated by the same distance fog / volumetrics slope as the floor. Terrain shadow edges therefore stay
        // as soft as under water (the former 0.28 + 0.72 c factor on the whole radiance made them hard).
        float shadowRangeFade = 1.0 - smoothstep(shadowDistance - 24.0, shadowDistance - 8.0, opaqueDist);
        bool deferredLit = (scene.a > 1.5 || scene.a < 0.0);   // not particles / forward geometry
        if (deferredLit && waterTopMask * belowWater * shadowRangeFade > 1e-4 && vvDirectionalIsSun(brTime)) {
            // Seafloor geometric face normal from the opaque G-buffer (colortex13; water does not write it)
            vec4 geomData = texture(colortex13, vTexCoord);
            vec3 geomWorldN = (geomData.a > 0.5) ? normalize(geomData.rgb * 2.0 - 1.0) : vec3(0.0, 1.0, 0.0);
            float NdL = max(dot(geomWorldN, worldSunDir), 0.0);
            float upMask = clamp(geomWorldN.y, 0.0, 1.0);
            if (NdL * upMask > 1e-4) {
                float shadowVis = sampleBedrockShadow(opaquePlayerPos, geomWorldN, worldSunDir, opaqueDist);
                shadowVis = min(shadowVis, sampleBedrockCloudShadow(vvCloudsTex, opaqueWorldPos, worldSunDir,
                                                                    rainStrength, 0.0));
                float causticsMult = evaluateBedrockCaustics(vvCausticsTex, opaqueWorldPos, geomWorldN, frameTimeCounter, 1.0);
                vec3 floorAlbedo = pow(max(texture(colortex1, vTexCoord).rgb, vec3(0.0)), vec3(2.2));
                vec3 direct = vvSunColor(brTime) * (vvSunIlluminance(brTime) * (1.0 - rainStrength))
                            * (0.96 * VV_INV_PI * NdL * shadowVis);
                // Distance fog and volumetrics are affine in the surface radiance: use their slope
                vec3 opaqueWorldDir = normalize(opaquePlayerPos);
                vec3 f0 = applyBedrockDistanceFog(vec3(0.0), opaqueDist, VV_FOG_FAR, opaqueWorldDir, worldSunDir, worldMoonDir,
                                                  brTime, rainStrength, thunderStrength, lmData.g, eyeSkyLight, fogColor);
                vec3 f1 = applyBedrockDistanceFog(vec3(1.0), opaqueDist, VV_FOG_FAR, opaqueWorldDir, worldSunDir, worldMoonDir,
                                                  brTime, rainStrength, thunderStrength, lmData.g, eyeSkyLight, fogColor);
                float volVis = clamp(max(eyeSkyLight, lmData.g), 0.0, 1.0);
                float att = max(dot(f1 - f0, vec3(1.0 / 3.0)), 0.0)
                          * mix(1.0, sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -opaqueViewPos.z).a, volVis);
                seafloorRad += floorAlbedo * direct * ((causticsMult - 1.0) * upMask * waterTopMask * shadowRangeFade * att);
            }
        }
#endif
    }

    vec4 ssr = vvSampleHalfResSsr(vTexCoord, waterDist);

    float waterShadow = 1.0;
#if defined(VV_DIM_OVERWORLD)
    {
        vec3 waterPlayerPos = (gbufferModelViewInverse * vec4(waterViewPos, 1.0)).xyz;
        vec3 activeLightDir = vvDirectionalIsSun(brTime) ? worldSunDir : worldMoonDir;
        waterShadow = sampleBedrockShadow(waterPlayerPos, vec3(0.0, 1.0, 0.0), activeLightDir, waterDist);
    }
#endif

    VV_SET_BLOCK_TINT(cameraPosition + (gbufferModelViewInverse * vec4(waterViewPos, 1.0)).xyz, worldN);
    vec3 waterColor = shadeBedrockWaterSurface(
        seafloorRad,
        waterDist,
        opaqueDist,
        waterViewPos,
        waterViewN,
        worldDir,
        worldN,
        worldSunDir,
        worldMoonDir,
        lmData.g,
        lmData.r,
        brTime,
        rainStrength,
        thunderStrength,
        ssr.rgb,
        ssr.a,
        waterShadow
    );

    // Apply Bedrock Distance Fog FIRST, then 3D Froxel VolumeScattering SECOND (exact Bedrock order)
    waterColor = applyBedrockDistanceFog(
        waterColor, waterDist, VV_FOG_FAR,
        worldDir, worldSunDir, worldMoonDir,
        brTime, rainStrength, thunderStrength,
        lmData.g, eyeSkyLight, fogColor
    );
#if defined(VV_DIM_OVERWORLD)
    float waterVolVis = clamp(max(eyeSkyLight, lmData.g), 0.0, 1.0);
    vec4 waterVol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -waterViewPos.z);
    waterColor = mix(waterColor, waterColor * waterVol.a + waterVol.rgb, waterVolVis);
#endif

    outScene = vec4(max(waterColor, vec3(0.0)), 1.0);
}

#if defined(VV_SSR_PASS)
void main() {
    outSsrColor = vec4(0.0);
    outSsrMask  = vec4(0.0);
    vvCompositeMain();
}
#else
void main() {
    vvCompositeMain();
#if VV_DEBUG_VIEW == 5 || VV_DEBUG_VIEW == 6 || VV_DEBUG_VIEW == 12
    return;
#endif
    // Glass/ice in front of the water over the re-shaded water
    outScene.rgb = outScene.rgb * (1.0 - vvFrontCover) + vvFrontColor;
    // Rain/snow and particles over the finished scene (incl. the re-shaded water)
    vec4 weather = texture(colortex14, vTexCoord);
    outScene.rgb = outScene.rgb * (1.0 - weather.a) + weather.rgb;
    // Java status fog (blindness, darkness, lava, powder snow) over everything, before bloom
    outScene.rgb = vvApplyStatusFog(outScene.rgb, vTexCoord);
}
#endif
