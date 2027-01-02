// Vital Visuals — Bedrock SkyProbe Indirect Specular IBL
//
// Spec:
//   - bedrock_shaders/DeferredIndirectSpecular/DoIndirectSpecularShading/Fragment_fd58f903d0.glsl
//   - bedrock_shaders/SkyProbeDeferredShading/DoDeferredShading/Fragment_c64caf5c4e.glsl
//   - bedrock_config/renderer/deferred_renderer.json
//       ibl_indirect_contribution_multiplier = 0.5
//       start_ibl_fade_light_level = 15 (1.0), end_ibl_fade_light_level = 12 (0.8)

// Ground radiance under the horizon relative to the zenith sky (sunlit grass vs zenith sky at noon in the Bedrock
// references: (73 / 188)^2.2 = 0.12; shaded ground and darker blocks pull the average below that)
#define VV_IBL_GROUND_RATIO 0.1

// Karis / Unreal split-sum environment BRDF approximation (matches s_BrdfLUT)
vec3 envBrdfApprox(vec3 F0, float roughness, float NdV) {
    const vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022);
    const vec4 c1 = vec4( 1.0,  0.0425,  1.04, -0.04);
    vec4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NdV)) * r.x + r.y;
    vec2 AB = vec2(-1.04, 1.04) * a004 + r.zw;
    return max(F0 * AB.x + vec3(AB.y), vec3(0.0));
}

vec3 evaluateBedrockSkyIblFast(
    vec3 worldViewDir,
    vec3 worldNormal,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    vec3 albedoLin,
    float metalness,
    float roughness,
    float skyLight,
    BedrockSkyParams skyP,
    vec3 upSky
) {
    // Bedrock sky-light fade: 0 at light level <= 12, 1 at light level 15 (keeps caves/indoors clean)
    if (skyLight <= VV_IBL_FADE_END) {
        return vec3(0.0);
    }
    float skyFade = smoothstep(VV_IBL_FADE_END, VV_IBL_FADE_START, skyLight);
    if (skyFade <= 1e-4) {
        return vec3(0.0);
    }

    vec3 R = reflect(worldViewDir, worldNormal);
    float a = roughness * roughness;

    // Lower hemisphere = ground, not sky. Skip both sky evaluations when the lobe points fully downward.
    float below = clamp(0.5 - R.y / max(2.0 * a, 1e-3), 0.0, 1.0);
    vec3 groundRad = upSky * VV_IBL_GROUND_RATIO;
    vec3 envRadiance;
    if (below >= 1.0) {
        envRadiance = groundRad;
    } else {
        float rxz2 = R.x * R.x + R.z * R.z;
        vec3 skyPart;
        if (a >= 0.999) {
            vec3 Rhoriz = vec3(R.x, 0.15, R.z) * inversesqrt(rxz2 + 0.0225);
            skyPart = mix(upSky, evaluateBedrockSkyFast(Rhoriz, worldSunDir, worldMoonDir, skyP), 0.5);
        } else if (a <= 0.001) {
            vec3 Rsky = (R.y >= 0.1) ? R : vec3(R.x, 0.1, R.z) * inversesqrt(rxz2 + 0.01);
            skyPart = evaluateBedrockSkyFast(Rsky, worldSunDir, worldMoonDir, skyP);
        } else {
            vec3 Rsky = (R.y >= 0.1) ? R : vec3(R.x, 0.1, R.z) * inversesqrt(rxz2 + 0.01);
            vec3 Rhoriz = vec3(R.x, 0.15, R.z) * inversesqrt(rxz2 + 0.0225);
            vec3 sharpSky = evaluateBedrockSkyFast(Rsky, worldSunDir, worldMoonDir, skyP);
            vec3 horizSky = evaluateBedrockSkyFast(Rhoriz, worldSunDir, worldMoonDir, skyP);
            skyPart = mix(sharpSky, mix(upSky, horizSky, 0.5), a);
        }
        envRadiance = mix(skyPart, groundRad, below);
    }

    vec3 F0 = mix(vec3(0.04), albedoLin, metalness);
    float NdV = clamp(dot(worldNormal, -worldViewDir), 0.0, 1.0);
    vec3 brdf = envBrdfApprox(F0, roughness, NdV);

    return envRadiance * brdf * (VV_IBL_INDIRECT_MULT * skyFade);
}

vec3 evaluateBedrockSkyIbl(
    vec3 worldViewDir,
    vec3 worldNormal,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    vec3 albedoLin,
    float metalness,
    float roughness,
    float skyLight,
    float brTime,
    float rainStrength,
    float thunderStrength
) {
    if (skyLight <= VV_IBL_FADE_END) {
        return vec3(0.0);
    }
    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    vec3 upSky = evaluateBedrockSkyFast(vec3(0.0, 1.0, 0.0), worldSunDir, worldMoonDir, skyP);
    return evaluateBedrockSkyIblFast(
        worldViewDir, worldNormal, worldSunDir, worldMoonDir,
        albedoLin, metalness, roughness, skyLight, skyP, upSky
    );
}
