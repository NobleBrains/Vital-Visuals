// Vital Visuals — Bedrock Forward PBR Transparent shading (RenderChunkForwardPBRTransparent)
// Shared by gbuffers_water.fsh (ice, stained glass, slime, honey, portals) and the Voxy LOD translucent pass
// (lib/voxy/translucent.glsl), so near and LOD glass match exactly.
//
// Needs (declared by the caller, or injected by Voxy via voxy.json "uniforms"): gbufferModelViewInverse,
// sunPosition, moonPosition, sunAngle, rainStrength, thunderStrength, eyeBrightnessSmooth, fogColor.
// shadowVis: directional shadow (vanilla: pixel-aligned shadow map; LODs lie beyond the shadow distance: 1).

#ifndef VV_FORWARD_TRANSLUCENT_GLSL
#define VV_FORWARD_TRANSLUCENT_GLSL

vec3 shadeBedrockForwardTranslucent(vec3 albedoLin, BedrockMers m, vec3 N, vec3 viewPos, vec2 lm,
                                    float shadowVis, float fogFar) {
    float roughness = max(m.roughness, 0.05);

    vec3 viewDir = normalize(viewPos);
    vec3 V = -viewDir;
    vec3 worldDir = normalize((gbufferModelViewInverse * vec4(viewDir, 0.0)).xyz);
    vec3 worldNormal = normalize(mat3(gbufferModelViewInverse) * N);
    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));

    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    float sunIllum  = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllum = moonIllumOrbital * (1.0 - rainStrength);
    vec3 sunCol  = vvSunColor(brTime);
    vec3 moonCol = vvMoonColor(brTime);

    float blockLight = lm.x;
    float skyLight   = lm.y;

    // 1. Direct orbital light (Overworld only)
    vec3 directDiff = vec3(0.0);
    vec3 directSpec = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
    if (skyLight > 1e-4) {
        bool useSun = vvDirectionalIsSun(brTime);
        vec3 L = normalize(useSun ? sunPosition : moonPosition);
        vec3 lightRad = useSun ? (sunCol * sunIllum * vvSunDirectionalFade(brTime)) : (moonCol * moonIllum * vvMoonDirectionalFade(brTime));
        BedrockBrdfResult brdf = evaluateBedrockDirectBrdf(
            N, V, L, albedoLin, m.metalness, roughness, m.subsurface, shadowVis, lightRad
        );
        directDiff = brdf.diffuse;
        directSpec = brdf.specular;
    }
#endif
    // 2. Indirect diffuse, RenderChunkForwardPBR/ForwardPBRTransparent line 1468 (same as the deferred
    //    DiscreteIndirectCombinedLightingPass): block + sky * mix(sky^5, sky^3, CameraLightIntensity.y), no 1/pi
    vec3 blockAmbient = bedrockBlockAmbient(blockLight);

    vec3 skyAmbient = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
#if defined(VV_HAS_UNDERWATER_MEDIA)
    vec3 skyTint = (isEyeInWater == 1) ? vec3(0.083125, 0.49386, 0.860588) : vvSkyAmbientColor(rainStrength);
#else
    vec3 skyTint = vvSkyAmbientColor(rainStrength);
#endif
    float skyIntensity = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
    float sky2 = skyLight * skyLight;
    float sky3 = sky2 * skyLight;
    float camSky = clamp(float(eyeBrightnessSmooth.y) / 256.0, 0.0, 1.0);   // VV_CAMERA_SKY_LIGHT (ambient.glsl)
    skyAmbient = skyTint * (skyIntensity * mix(sky3 * sky2, sky3, camSky));
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#elif defined(VV_DIM_NETHER)
    vec3 dimAmbient = vec3(VV_NETHER_AMBIENT);
#elif defined(VV_DIM_END)
    vec3 dimAmbient = vec3(VV_END_AMBIENT);
#else
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#endif

    vec3 totalAmbient = max(blockAmbient + skyAmbient, dimAmbient);
    vec3 indirectDiff = albedoLin * (1.0 - m.metalness) * totalAmbient;

    // 3. SkyProbe IBL specular reflection (gives ice & stained glass crisp sky sheen above water; none underwater)
    vec3 indirectSpec = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
#if defined(VV_HAS_UNDERWATER_MEDIA)
    if (isEyeInWater != 1)
#endif
    {
        indirectSpec = evaluateBedrockSkyIbl(
            worldDir, worldNormal, worldSunDir, worldMoonDir,
            albedoLin, m.metalness, roughness, skyLight,
            brTime, rainStrength, thunderStrength
        );
    }
#endif

    // 4. Emissive
    vec3 emissiveTerm = albedoLin * (m.emissive * VV_EMISSIVE_MULT);

    // Specular reflection stays visible on translucent ice/glass even at moderate alpha
    vec3 bodyLit = albedoLin * directDiff + indirectDiff + emissiveTerm;
    vec3 specLit = directSpec + indirectSpec;
    vec3 color = bodyLit + specLit;

    // 5. Distance fog (underwater transition fog when camera is submerged, else air distance fog)
#if defined(VV_DIM_OVERWORLD) && defined(VV_HAS_UNDERWATER_MEDIA)
    if (isEyeInWater == 1) {
        color = mix(color, vvUnderwaterFogRadiance(brTime), vvUnderwaterFogFactor(length(viewPos)));
    } else
#endif
    {
        float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
        color = applyBedrockDistanceFog(
            color, length(viewPos), fogFar,
            worldDir, worldSunDir, worldMoonDir,
            brTime, rainStrength, thunderStrength,
            skyLight, eyeSkyLight, fogColor
        );
    }

    return max(color, vec3(0.0));
}

#endif
