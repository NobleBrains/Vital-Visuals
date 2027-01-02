// Vital Visuals — labPBR 1.3 / VV-MERS-labPBR Decoding
//
// Spec:
//   - Legacy_Shaders/Vibrant_Visuals/tools/convert_vv_textures.py (VV-MERS-labPBR packing)
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DirectionalLightingPass (roughness floor 0.05)

struct BedrockMers {
    float metalness;
    float emissive;
    float roughness;
    float subsurface;
};

BedrockMers decodeLabPbrMers(vec4 spec) {
    BedrockMers m;
    // R: perceptual smoothness = 1 - roughness
    m.roughness = clamp(1.0 - spec.r, 0.05, 1.0);

    // Metalness & Subsurface:
    //   - Standard labPBR: G >= 230/255 => metalness = 1.0
    //   - VV-MERS-labPBR: B in [1..64]/255 => continuous metalness = B * 255 / 64
    //                     B in [65..255]/255 => subsurface = (B * 255 - 65) / 190
    float b255 = spec.b * 255.0;
    if (spec.g >= (229.5 / 255.0)) {
        m.metalness = 1.0;
    } else if (b255 >= 0.5 && b255 <= 64.5) {
        m.metalness = clamp(b255 / 64.0, 0.0, 1.0);
    } else {
        m.metalness = 0.0;
    }

    m.subsurface = (b255 > 64.5) ? clamp((b255 - 65.0) / 190.0, 0.0, 1.0) : 0.0;

    // A: labPBR 1.3 emission 0..254 (255 = none, 0 = none)
    m.emissive = (spec.a > (0.5 / 255.0) && spec.a < (254.5 / 255.0))
        ? clamp(spec.a * (255.0 / 254.0), 0.0, 1.0)
        : 0.0;

    return m;
}

vec3 decodeLabPbrNormal(vec4 normSample, mat3 tbn, vec3 geomNormal) {
    // Missing normal map or flat default (0.5, 0.5, 1.0)
    if (dot(normSample.rgb, normSample.rgb) < 1e-4) {
        return normalize(geomNormal);
    }
    vec2 xy = normSample.xy * 2.0 - 1.0;
    float xy2 = dot(xy, xy);
    if (xy2 < 1e-4) {
        return normalize(geomNormal);
    }
    float z = sqrt(max(1.0 - xy2, 0.0));
    return normalize(tbn * vec3(xy, max(z, 1e-4)));
}
