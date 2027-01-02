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
uniform vec3 fogColor;   // before water.glsl (vvWaterDimAmbient)
uniform vec3 cameraPosition;   // before cloud_reflect.glsl
#include "/lib/bedrock/water.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
#include "/lib/bedrock/water_dist.glsl"
#if defined(VV_DIM_OVERWORLD)
#include "/lib/bedrock/volumetrics.glsl"
#define VV_SHADOW_SAMPLE
#include "/lib/bedrock/shadows.glsl"
#include "/lib/bedrock/cloud_reflect.glsl"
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
uniform int isEyeInWater;

in vec2 vTexCoord;

#if defined(VV_SSR_PASS)
uniform float viewWidth;
uniform float viewHeight;
/* RENDERTARGETS: 7,8 */
layout(location = 0) out vec4 outSsrColor;
layout(location = 1) out vec4 outSsrMask;
vec4 outScene;   // the shading path's writes go nowhere in this pass
vec4 vvSampleHalfResSsr(vec2 uv, float waterDist) { return vec4(0.0); }   // unreachable in SSR pass
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;
uniform sampler2D colortex7;
uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

flat in vec4 vWaterTimeEye;
flat in vec4 vWaterSun;
flat in vec4 vWaterMoon;
flat in vec4 vWaterSunCol;
flat in vec4 vWaterMoonCol;
flat in vec4 vWaterSkyAmb;
flat in vec3 vDimAmbient;
#if defined(VV_DIM_OVERWORLD)
flat in vec4 vSkySun;
flat in vec4 vSkyMoon;
flat in vec4 vSkyZenith;
flat in vec4 vSkyHorizon;
flat in vec4 vSkyStops;
flat in vec4 vSkyMisc;
flat in vec3 vUwFogRad;
#endif

// Half-resolution reflections (composite.fsh) in the lower-left quarter: colortex7 = colour x mask, colortex8 =
// (mask, water distance). Bilinear weights times a water-distance similarity, so a full-resolution pixel only takes
// reflections traced from the same surface (plain bilinear put a bright sky-reflection line along shorelines).
vec4 vvSampleHalfResSsr(vec2 uv, float waterDist) {
    vec2 res = vec2(viewWidth, viewHeight);
    vec2 halfRes = max(floor(res * 0.5), vec2(1.0));
    ivec2 maxTexel = ivec2(halfRes) - 1;
    vec2 p = uv * halfRes - 0.5;
    vec2 fp = floor(p);
    ivec2 i0 = ivec2(fp);
    vec2 f = p - fp;
    float invTol = 1.0 / (0.12 * waterDist + 1.0);
    vec3 col = vec3(0.0), colV = vec3(0.0);
    float mask = 0.0, maskV = 0.0, wSum = 0.0, validSum = 0.0;
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2(k & 1, k >> 1);
        ivec2 q = clamp(i0 + o, ivec2(0), maxTexel);
        vec2 md = texelFetch(colortex8, q, 0).rg;
        if (md.g <= 0.0) continue;   // never blend land texels (mask 0) into shoreline water pixels
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = clamp(1.0 - abs(md.g - waterDist) * invTol, 0.0, 1.0);
        float wbd = wb * wd;
        validSum += wb;
        wSum += wbd;
        if (md.r > 1e-6) {
            vec3 c = texelFetch(colortex7, q, 0).rgb;
            colV += c * wb; maskV += md.r * wb;
            col += c * wbd; mask += md.r * wbd;
        }
    }
    if (wSum > 1e-3) {
        col /= wSum; mask /= wSum;
    } else if (validSum > 1e-3) {
        col = colV / validSum; mask = maskV / validSum;
    } else {
        // Grazing shoreline pixel whose 2x2 half-res neighbours all fell on land: check 1 half-res texel below (water side)
        ivec2 q = clamp(i0 + ivec2(0, -1), ivec2(0), maxTexel);
        vec2 md = texelFetch(colortex8, q, 0).rg;
        if (md.g > 0.0 && md.r > 1e-6) {
            col = texelFetch(colortex7, q, 0).rgb;
            mask = md.r;
        }
    }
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
#if defined(VV_SSR_PASS)
    // SSR is never read when the camera is underwater
    if (isEyeInWater == 1) {
        return;
    }
    ivec2 fullRes = ivec2(viewWidth, viewHeight);
    vec2 invRes = 1.0 / vec2(fullRes);
    ivec2 basePix = ivec2(gl_FragCoord.xy) * 2;
    bool foundWater = false;
    vec3 waterViewPos = vec3(0.0);
    vec3 waterViewN = vec3(0.0, 1.0, 0.0);
    for (int k = 0; k < 4; k++) {
        ivec2 sub = clamp(basePix + ivec2(k & 1, k >> 1), ivec2(0), fullRes - 1);
        vec2 subUv = (vec2(sub) + 0.5) * invRes;
        float d0 = texelFetch(depthtex0, sub, 0).r;
        float d1 = texelFetch(depthtex1, sub, 0).r;
        vec4 lm = texelFetch(colortex4, sub, 0);
        vec3 lodWPos;
        bool wIsLod = vvLodTransViewPos(subUv, d0, lodWPos);
#ifdef VV_LOD
        if (!wIsLod && d1 >= 0.999999 && texelFetch(colortex6, sub, 0).r > 0.002) {
            wIsLod = vvLodTransViewPos(subUv, d1, lodWPos);
        }
#endif
        if ((d0 < d1 || wIsLod) && abs(lm.b - 0.5) < 0.1) {
            if (wIsLod) {
                waterViewPos = lodWPos;
            } else {
                vec3 rDir = normalize(reconstructViewPos(subUv, d0));
                waterViewPos = rDir * vvDecodeWaterDist(texelFetch(colortex3, sub, 0).rg);
            }
            waterViewN = normalize(texelFetch(colortex2, sub, 0).rgb * 2.0 - 1.0);
            foundWater = true;
            break;
        }
    }
    if (!foundWater) {
        return;
    }
    float waterDist   = length(waterViewPos);
    vec3 viewDir      = waterViewPos / max(waterDist, 1e-6);
    vec4 ssrHalf      = traceBedrockWaterSSR(waterViewPos, viewDir, waterViewN, gbufferProjection,
                                             near, VV_FOG_FAR, vec2(viewWidth, viewHeight), colortex0, depthtex1, colortex4);
    outSsrColor = vec4(ssrHalf.rgb * ssrHalf.a, 1.0);
    outSsrMask  = vec4(ssrHalf.a, waterDist, 0.0, 1.0);
    return;
#else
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
#ifdef VV_LOD
    if (!waterIsLod && depth1 >= 0.999999 && texture(colortex6, vTexCoord).r > 0.002) {
        waterIsLod = vvLodTransViewPos(vTexCoord, depth1, lodWaterViewPos);
    }
#endif
    vec2 waterUv = vTexCoord;   // where the water G-buffer data (colortex2/4) is read
    if (!waterIsLod && opaqueIsLod) {
        vec3 fillPos; vec2 fillUv;
        if (vvLodWaterCrackFill(vTexCoord, fillPos, fillUv) && fillPos.z > lodOpaqueViewPos.z) {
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
    if (isWaterSurface && vvFrontCover >= 0.998) {
        vvFrontCover = 1.0;
        outScene = vec4(vvFrontColor, 1.0);
        return;
    }
    // Fast early-out for non-water pixels above water (avoids per-pixel matrix/sun/moon work on land & sky)
    if (isEyeInWater != 1 && !isWaterSurface) {
        outScene = scene;
        return;
    }

    float brTime      = vWaterTimeEye.x;
    float eyeSkyLight = vWaterTimeEye.y;
    bool useSun       = (vWaterTimeEye.z > 0.5);
    float skyIntensity = vWaterTimeEye.w;
    vec3 worldSunDir  = vWaterSun.xyz;
    vec3 worldMoonDir = vWaterMoon.xyz;

    // Camera is underwater (isEyeInWater == 1)
    if (isEyeInWater == 1) {
        if (isWaterSurface) {
            // Looking up at the underside of the water surface
            vec3 waterViewPos = waterIsLod ? lodWaterViewPos : vvVanillaWaterViewPos(vTexCoord, depth0);
            float waterDist   = length(waterViewPos);
            vec3 viewDir      = waterViewPos / max(waterDist, 1e-6);
            vec3 worldDir     = mat3(gbufferModelViewInverse) * viewDir;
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

    vec3 waterViewPos  = waterIsLod ? lodWaterViewPos : vvVanillaWaterViewPos(vTexCoord, depth0);
    vec3 opaqueViewPos = opaqueIsLod ? lodOpaqueViewPos : reconstructViewPos(vTexCoord, depth1);
    float waterDist  = length(waterViewPos);
    float opaqueDist = opaqueIsSky ? VV_FOG_FAR : length(opaqueViewPos);

    vec3 viewDir = waterViewPos / max(waterDist, 1e-6);
    vec3 worldDir = mat3(gbufferModelViewInverse) * viewDir;
    vec3 waterViewN = normalize(texture(colortex2, waterUv).rgb * 2.0 - 1.0);
    vec3 worldN = normalize(mat3(gbufferModelViewInverse) * waterViewN);

    vec3 waterPlayerPos = (gbufferModelViewInverse * vec4(waterViewPos, 1.0)).xyz;
    // Apply exact Bedrock multiplicative CausticsMultiplierPass to sunlit seafloor viewed from above water
    vec3 seafloorRad = scene.rgb;
    if (!opaqueIsSky) {
        vec3 opaquePlayerPos = (gbufferModelViewInverse * vec4(opaqueViewPos, 1.0)).xyz;
        vec3 opaqueWorldPos  = cameraPosition + opaquePlayerPos;
        vec3 waterWorldPosC  = cameraPosition + waterPlayerPos;
        // Only nearly-flat horizontal water surfaces (oceans/lakes/rivers, worldN.y > 0.85) project caustics
        // onto blocks below them (prevents false caustics through sloped flowing streams & waterfalls)
        float waterTopMask = smoothstep(0.85, 0.95, worldN.y);
        float belowWater   = step(opaqueWorldPos.y, waterWorldPosC.y + 0.05);
        // GAP-01: Bedrock sky ambient on surfaces under water (deferred_lighting.glsl stores the part missing up to
        // full sky light, already attenuated by distance fog / volumetrics, as -alpha; forward pixels have alpha >= 0).
        vec3 floorAlbedo = vec3(0.0);
        bool hasFloorAlbedo = false;
        if (belowWater > 0.5 && scene.a < 0.0) {
            floorAlbedo = pow(max(texture(colortex1, vTexCoord).rgb, vec3(0.0)), vec3(2.2));
            hasFloorAlbedo = true;
            float surfaceSky = bedrockSkyAmbientCurve(clamp(lmData.g, 0.0, 1.0), VV_CAMERA_SKY_LIGHT);
            seafloorRad += floorAlbedo * vWaterSkyAmb.rgb * (max(-scene.a, 0.0) * surfaceSky);
        }
#if defined(VV_DIM_OVERWORLD)
        // Bedrock CausticsMultiplierPass (CausticsParameters.x = 1 also with the camera above water, kelp_dusk_t12500)
        float shadowRangeFade = 1.0 - smoothstep(shadowDistance - 24.0, shadowDistance - 8.0, opaqueDist);
        bool deferredLit = (scene.a > 1.5 || scene.a < 0.0);   // not particles / forward geometry
        if (deferredLit && waterTopMask * belowWater * shadowRangeFade > 1e-4 && useSun && vWaterSun.w > 0.0) {
            // Seafloor geometric face normal from the opaque G-buffer (colortex13; water does not write it)
            vec4 geomData = texture(colortex13, vTexCoord);
            vec3 geomWorldN = (geomData.a > 0.5) ? normalize(geomData.rgb * 2.0 - 1.0) : vec3(0.0, 1.0, 0.0);
            float NdL = max(dot(geomWorldN, worldSunDir), 0.0);
            float upMask = clamp(geomWorldN.y, 0.0, 1.0);
            if (NdL * upMask > 1e-4) {
                vec3 quantPos = quantizeBedrockWorldPos(opaqueWorldPos, geomWorldN) - cameraPosition;
                float viewDepth = -opaqueViewPos.z;
                float shadowVis = sampleBedrockShadow(quantPos, geomWorldN, worldSunDir, viewDepth);
                if (shadowVis > 1e-4) {
                    float cloudVis = sampleBedrockCloudShadow(vvCloudsTex, cameraPosition + quantPos, worldSunDir,
                                                              rainStrength, 0.0);
                    cloudVis = mix(cloudVis, 1.0, smoothstep(max(0.0, shadowDistance - min(shadowDistance * 0.1, 8.0)),
                                                             shadowDistance, viewDepth));
                    shadowVis = min(shadowVis, cloudVis);
                    if (shadowVis > 1e-4) {
                        if (!hasFloorAlbedo) {
                            floorAlbedo = pow(max(texture(colortex1, vTexCoord).rgb, vec3(0.0)), vec3(2.2));
                        }
                        float causticsMult = evaluateBedrockCaustics(vvCausticsTex, opaqueWorldPos, geomWorldN, frameTimeCounter, 1.0);
                        vec3 direct = vWaterSunCol.rgb * (vWaterSun.w * vWaterSunCol.a)
                                    * (0.96 * VV_INV_PI * NdL * shadowVis);
                        // Overworld distance fog slope is directly (1 - fogFactor) without evaluating sky fog twice
                        float fogS = mix(VV_FOG_AIR_START, VV_FOG_WEATHER_START, rainStrength) * VV_FOG_FAR;
                        float fogE = mix(VV_FOG_AIR_END,   VV_FOG_WEATHER_END,   rainStrength) * VV_FOG_FAR;
                        float distFogFactor = clamp((opaqueDist - fogS) / max(fogE - fogS, 1.0), 0.0, 1.0);
                        float volVis = clamp(max(eyeSkyLight, lmData.g), 0.0, 1.0);
                        float volA = (volVis > 1e-4)
                            ? mix(1.0, sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -opaqueViewPos.z).a, volVis)
                            : 1.0;
                        float att = (1.0 - distFogFactor) * volA;
                        seafloorRad = max(seafloorRad + floorAlbedo * direct * ((causticsMult - 1.0) * upMask * waterTopMask * shadowRangeFade * att), vec3(0.0));
                    }
                }
            }
        }
#endif
    }

#if VV_SSR_ENABLED == 1
    vec4 ssr = vvSampleHalfResSsr(vTexCoord, waterDist);
#else
    vec4 ssr = vec4(0.0);
#endif

    vec3 activeLightDir = useSun ? worldSunDir : worldMoonDir;
    vec3 directLightRad = useSun ? (vWaterSunCol.rgb * (vWaterSun.w * vWaterSunCol.a))
                                 : (vWaterMoonCol.rgb * (vWaterMoon.w * vWaterMoonCol.a));
    float waterShadow = 1.0;
#if defined(VV_DIM_OVERWORLD)
    if (lmData.g > 1e-4 && dot(worldN, activeLightDir) > 0.0 && dot(directLightRad, directLightRad) > 0.0) {
        waterShadow = sampleBedrockShadow(waterPlayerPos, vec3(0.0, 1.0, 0.0), activeLightDir, waterDist);
    }
#endif

    BedrockSkyParams skyP;
#if defined(VV_DIM_OVERWORLD)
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
    skyP.moonMieStr  = vSkyMisc.x;
    skyP.glareShape  = vSkyMisc.y;
#endif

    // Cloud reflection where SSR misses (same reflected direction as the sky fallback in water.glsl)
    vec4 cloudRefl = vec4(0.0);
    vec3 boltRefl = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
    if (lightningBoltPosition.w > 0.5 && lmData.g > 0.5 && ssr.a < 0.9999) {
        float boltSkyFade = smoothstep(VV_IBL_FADE_END, VV_IBL_FADE_START, lmData.g) * (1.0 - ssr.a);
        if (boltSkyFade > 1e-4) {
            boltRefl = vvBoltReflection(waterPlayerPos, reflect(worldDir, worldN)) * boltSkyFade;
        }
    }
#endif
#if defined(VV_DIM_OVERWORLD) && VV_CLOUD_REFLECTIONS == 1
    if (ssr.a < 0.9999 && lmData.g > 0.5) {
        vec3 Rc = reflect(worldDir, worldN);
        if (Rc.y < 0.05) Rc = normalize(vec3(Rc.x, 0.05, Rc.z));
        cloudRefl = vvCloudReflection(vvCloudsTex, cameraPosition + waterPlayerPos, Rc, activeLightDir,
                                      directLightRad, vvSkyAmbientColor(rainStrength) * skyIntensity);
    }
#endif

    VV_SET_BLOCK_TINT(cameraPosition + waterPlayerPos, worldN);
    vec3 waterColor = shadeBedrockWaterSurfaceFast(
        seafloorRad,
        waterDist,
        opaqueDist,
        worldDir,
        worldN,
        worldSunDir,
        worldMoonDir,
        lmData.g,
        lmData.r,
        vWaterSunCol.rgb,
        vWaterMoonCol.rgb,
        vWaterSun.w,
        vWaterMoon.w,
        skyIntensity,
        useSun,
        directLightRad,
        vDimAmbient,
        skyP,
        ssr.rgb,
        ssr.a,
        waterShadow,
        cloudRefl,
        vec3(0.0)
    );

    // Apply Bedrock Distance Fog FIRST, then 3D Froxel VolumeScattering SECOND (exact Bedrock order)
#if defined(VV_DIM_OVERWORLD)
    float unusedWaterFog;
    waterColor = applyBedrockDistanceFogFast(
        waterColor, waterDist, VV_FOG_FAR,
        worldDir, worldSunDir, worldMoonDir,
        rainStrength, lmData.g, eyeSkyLight, skyP, unusedWaterFog
    );
    float waterVolVis = clamp(max(eyeSkyLight, lmData.g), 0.0, 1.0);
    if (waterVolVis > 1e-4) {
        vec4 waterVol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, -waterViewPos.z);
        waterColor = mix(waterColor, waterColor * waterVol.a + waterVol.rgb, waterVolVis);
    }
    // Lightning reflection after fog / volumetrics: the bolt itself is not fogged either (gbuffers_lightning.fsh)
    if (boltRefl.r > 0.0) {
        float om = 1.0 - clamp(dot(worldN, -worldDir), 0.0, 1.0);
        float om2 = om * om;
        waterColor += boltRefl * (VV_WATER_F0 + (1.0 - VV_WATER_F0) * (om2 * om2 * om));
    }
#else
    waterColor = applyBedrockDistanceFog(
        waterColor, waterDist, VV_FOG_FAR,
        worldDir, worldSunDir, worldMoonDir,
        brTime, rainStrength, thunderStrength,
        lmData.g, eyeSkyLight, fogColor
    );
#endif

    outScene = vec4(max(waterColor, vec3(0.0)), 1.0);
#endif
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
