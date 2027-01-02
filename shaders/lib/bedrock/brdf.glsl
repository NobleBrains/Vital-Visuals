// Vital Visuals — 1:1 Port of Bedrock Cook-Torrance GGX BRDF + Subsurface Wrap
//
// Spec:
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DirectionalLightingPass/Fragment_700ec0f779.glsl
//     lines 168 (F0), 484-501 (GGX NDF, Smith-Schlick G, Schlick Fresnel, Lambert diffuse + SSS wrap)

const float VV_PI     = 3.14159265359;
const float VV_INV_PI = 0.31830988618;
// SubsurfaceScatteringContributionAndDiffuseWrapValueAndFalloffScale.y — engine constant, not in any
// bedrock_config JSON; RenderDoc water_noon eid 38410 (tools/rd_dump_uniforms.py): (1.0, 0.307, 1.0, 0.0)
const float VV_SSS_DIFFUSE_WRAP = 0.307;

struct BedrockBrdfResult {
    vec3 diffuse;
    vec3 specular;
};

BedrockBrdfResult evaluateBedrockDirectBrdfSss(
    vec3 N,
    vec3 V,
    vec3 L,
    vec3 albedoLin,
    float metalness,
    float roughness,
    float subsurface,
    float shadow,
    float sssTransmittance,
    vec3 lightRadiance
) {
    BedrockBrdfResult outBrdf;
    outBrdf.diffuse = vec3(0.0);
    outBrdf.specular = vec3(0.0);

    float rawNdL = dot(N, L);
    float NdL = max(rawNdL, 0.0);
    float NdV = max(dot(N, V), 0.0);

    if (NdL <= 0.0 && subsurface <= 0.0) {
        return outBrdf;
    }

    const float invWrapDenom = 1.0 / ((1.0 + VV_SSS_DIFFUSE_WRAP) * (1.0 + VV_SSS_DIFFUSE_WRAP));

    // Fully shadowed fast path: skip F0, H, Fresnel, GGX D/G entirely
    if (shadow <= 0.0) {
        if (subsurface > 0.0 && sssTransmittance > 0.0) {
            float wrappedBack = max((-rawNdL + VV_SSS_DIFFUSE_WRAP) * invWrapDenom, 0.0);
            outBrdf.diffuse = ((1.0 - metalness) * VV_INV_PI * subsurface * wrappedBack * sssTransmittance) * lightRadiance;
        }
        return outBrdf;
    }

    vec3 F0 = mix(vec3(0.04), albedoLin, metalness);
    vec3 HSum = L + V;
    vec3 H = HSum * inversesqrt(max(dot(HSum, HSum), 1e-12));   // V == -L (looking along the light) gave NaN
    float VdH = max(dot(V, H), 0.0);

    // Schlick Fresnel (lines 495-497)
    float omVdH = clamp(1.0 - VdH, 0.0, 1.0);
    float omVdH2 = omVdH * omVdH;
    vec3 F = F0 + (vec3(1.0) - F0) * (omVdH2 * omVdH2 * omVdH);

    // Diffuse + Subsurface Scattering wrap (lines 498-499)
    vec3 kD = (vec3(1.0) - F) * (1.0 - metalness) * VV_INV_PI;
    float wrappedFront = max((rawNdL + VV_SSS_DIFFUSE_WRAP) * invWrapDenom, 0.0);
    float wrappedBack  = max((-rawNdL + VV_SSS_DIFFUSE_WRAP) * invWrapDenom, 0.0);

    vec3 frontDiff = kD * mix(NdL, wrappedFront, subsurface) * shadow;
    // Back-scatter is weighted by the thickness-based transmittance (line 498: * _6155), not by the
    // shadow term: it is neither distance-faded nor cloud-shadowed in Bedrock.
    vec3 backDiff  = vec3(1.0 - metalness) * VV_INV_PI * (subsurface * wrappedBack) * sssTransmittance;
    outBrdf.diffuse = (frontDiff + backDiff) * lightRadiance;

    // Specular (line 500): only evaluate GGX D/G on front-facing lit pixels
    if (NdL > 0.0) {
        float NdH = max(dot(N, H), 0.0);
        // Roughness floor 0.05 (line 489)
        float r = max(roughness, 0.05);
        float alpha = r * r;
        float alpha2 = alpha * alpha;

        // GGX Normal Distribution (lines 491-493, 500)
        float denom = (alpha2 - 1.0) * NdH * NdH + 1.0;
        float D = alpha2 / max(denom * denom * VV_PI, 1e-12);

        // Schlick-GGX Geometry (lines 494, 500)
        float k = alpha * 0.5;
        float Gv = NdV / (NdV * (1.0 - k) + k + 1e-4);
        float Gl = NdL / (NdL * (1.0 - k) + k + 1e-4);

        vec3 spec = (F * D * Gv * Gl) / (4.0 * NdL * NdV + 1e-4);
        outBrdf.specular = spec * NdL * shadow * lightRadiance;
    }

    return outBrdf;
}

// Callers without a transmittance estimate (water, clouds): back-scatter follows the shadow term.
BedrockBrdfResult evaluateBedrockDirectBrdf(
    vec3 N, vec3 V, vec3 L, vec3 albedoLin, float metalness, float roughness, float subsurface,
    float shadow, vec3 lightRadiance
) {
    return evaluateBedrockDirectBrdfSss(N, V, L, albedoLin, metalness, roughness, subsurface,
                                        shadow, shadow, lightRadiance);
}
