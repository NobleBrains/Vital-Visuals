// Vital Visuals — emission without a PBR resource pack (standalone shaderpack)
//
// Bedrock Vibrant Visuals ships per-texel MERS emission for its blocks; Java's vanilla textures have none, so without
// the optional VV-MERS-labPBR pack glowstone, lanterns or torches would not glow (and not bloom). Iris fills the
// specular atlas with 0 where no pack provides data (the VV pack has no all-zero texel), so a sample of exactly 0
// means "no data" and this fallback takes over - per sprite, so a pack that lacks some blocks is completed too.
//
// Emission level: the block's Bedrock mean emission k from block.properties (tools/gen/gen_voxy_materials.py, the
// same IDs as the Voxy LODs, albedo-weighted). Emission shape: Bedrock's emissive texels are the brightest of their
// texture (flame 1.0 vs torch stick 0.43, lantern 0.95 vs 0.38, sea lantern 0.87 vs 0.52), so a mask on the texel
// brightness relative to the face's brightest texel picks them, scaled so the face's mean equals k again.

#ifndef VV_EMISSIVE_FALLBACK_GLSL
#define VV_EMISSIVE_FALLBACK_GLSL

// Vertex stage: (emission scale, mask low, mask high); x = 0 for non-emissive blocks
vec3 vvEmissiveFallbackSetup(sampler2D atlas, float entityId, vec2 uv, vec2 midUv) {
    if (entityId < 19999.5 || entityId > 36383.5) return vec3(0.0);
    uint i = uint(entityId + 0.5) - 20000u;
    float e = float(i >> 8u) / 63.0;
    float k = e * e;
    if (k <= 0.0) return vec3(0.0);

    // 6 x 6 samples over this quad's texture region: brightest texel, then the mask's albedo-weighted coverage
    vec2 halfSize = abs(uv - midUv);
    float bmax = 0.0;
    vec4 s[36];
    for (int n = 0; n < 36; n++) {
        vec2 o = (vec2(float(n % 6), float(n / 6)) + 0.5) / 3.0 - 1.0;
        s[n] = textureLod(atlas, midUv + halfSize * o, 0.0);
        if (s[n].a > 0.1) bmax = max(bmax, max(s[n].r, max(s[n].g, s[n].b)));
    }
    float lo = bmax * 0.72;
    float hi = bmax * 0.95;
    float wSum = 0.0, mSum = 0.0;
    for (int n = 0; n < 36; n++) {
        if (s[n].a <= 0.1) continue;
        float lum = dot(pow(s[n].rgb, vec3(2.2)), vec3(0.2126, 0.7152, 0.0722));
        wSum += lum;
        mSum += lum * smoothstep(lo, hi, max(s[n].r, max(s[n].g, s[n].b)));
    }
    float coverage = (wSum > 1e-5) ? mSum / wSum : 1.0;
    return vec3(k / max(coverage, 0.05), lo, hi);
}

// Fragment stage: replaces the emission only where the specular atlas has no data
float vvEmissiveFallback(float packEmissive, vec4 specSample, vec3 texRgb, vec3 emit) {
    if (emit.x <= 0.0 || any(notEqual(specSample, vec4(0.0)))) return packEmissive;
    float bright = max(texRgb.r, max(texRgb.g, texRgb.b));
    return min(emit.x * smoothstep(emit.y, emit.z, bright), 1.0);
}

#endif
