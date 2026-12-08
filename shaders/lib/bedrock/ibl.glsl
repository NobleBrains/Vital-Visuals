// Vital Visuals — Bedrock SkyProbe Indirect Specular IBL
//
// Spec:
//   - bedrock_shaders/DeferredIndirectSpecular/DoIndirectSpecularShading/Fragment_fd58f903d0.glsl
//   - bedrock_shaders/SkyProbeDeferredShading/DoDeferredShading/Fragment_c64caf5c4e.glsl
//   - bedrock_config/renderer/deferred_renderer.json
//       ibl_indirect_contribution_multiplier = 0.5
//       start_ibl_fade_light_level = 15 (1.0), end_ibl_fade_light_level = 12 (0.8)

// Karis / Unreal split-sum environment BRDF approximation (matches s_BrdfLUT)
vec3 envBrdfApprox(vec3 F0, float roughness, float NdV) {
    const vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022);
    const vec4 c1 = vec4( 1.0,  0.0425,  1.04, -0.04);
    vec4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NdV)) * r.x + r.y;
    vec2 AB = vec2(-1.04, 1.04) * a004 + r.zw;
    return F0 * AB.x + vec3(AB.y);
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
    // Bedrock sky-light fade: 0 at light level <= 12, 1 at light level 15 (keeps caves/indoors clean)
    float skyFade = smoothstep(VV_IBL_FADE_END, VV_IBL_FADE_START, skyLight);
    if (skyFade <= 1e-4) {
        return vec3(0.0);
    }

    vec3 R = reflect(worldViewDir, worldNormal);
    // SkyProbeDeferredShading horizon clamp: avoid sampling dark lower hemisphere
    R.y = max(R.y, 0.1);
    R = normalize(R);

    // Precompute all 10 time-of-day lookup tables ONCE instead of 3x per pixel
    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);

    vec3 sharpSky = evaluateBedrockSkyFast(R, worldSunDir, worldMoonDir, skyP);
    // Rough surfaces convolve sky reflection toward upper hemisphere average
    vec3 upSky = evaluateBedrockSkyFast(vec3(0.0, 1.0, 0.0), worldSunDir, worldMoonDir, skyP);
    vec3 horizSky = evaluateBedrockSkyFast(normalize(vec3(R.x, 0.15, R.z)), worldSunDir, worldMoonDir, skyP);
    vec3 roughSky = mix(upSky, horizSky, 0.5);

    vec3 envRadiance = mix(sharpSky, roughSky, roughness * roughness);
    vec3 F0 = mix(vec3(0.04), albedoLin, metalness);
    float NdV = clamp(dot(worldNormal, -worldViewDir), 0.0, 1.0);
    vec3 brdf = envBrdfApprox(F0, roughness, NdV);

    return envRadiance * brdf * (VV_IBL_INDIRECT_MULT * skyFade);
}
