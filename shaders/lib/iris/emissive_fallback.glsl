// Vital Visuals — material and emission without a PBR resource pack (standalone shaderpack)
//
// Bedrock Vibrant Visuals ships per-texel MERS data for its blocks; Java's vanilla textures have none, so without
// the optional VV-MERS-labPBR pack glowstone, lanterns or torches would not glow (and not bloom) and every block
// would be fully rough. Iris fills the specular atlas with 0 where no pack provides data (the VV pack has no
// all-zero texel), so a sample of exactly 0 means "no data" and this fallback takes over - per sprite, so a pack
// that lacks some blocks is completed too.
//
// Material: the block's Bedrock mean roughness / metalness / subsurface from block.properties
// (tools/gen/gen_voxy_materials.py, the same IDs and decoding as the Voxy LODs).
// Emission (IDs 40000+): Bedrock's emissive texels are the brightest of their texture (flame 1.0 vs torch stick
// 0.43, lantern 0.95 vs 0.38, sea lantern 0.87 vs 0.52), so a mask on the texel brightness with the generated
// per-block thresholds, scaled so the block's albedo-weighted mean equals the Bedrock value again.

#ifndef VV_EMISSIVE_FALLBACK_GLSL
#define VV_EMISSIVE_FALLBACK_GLSL

#include "/lib/voxy/material.glsl"

BedrockMers vvMaterialFallback(BedrockMers pack, vec4 specSample, vec3 texRgb, float blockId) {
    if (any(notEqual(specSample, vec4(0.0))) || blockId < 19999.5) return pack;
    uint id = uint(blockId + 0.5);
    BedrockMers m = vvVoxyMaterial(id);
    if (id >= 40000u && id < 40000u + uint(VV_EMITTER_COUNT)) {
        if (id == 40004u || id == 40005u || (id >= 40058u && id <= 40065u)) {
            // Unified sculk family (40004/40005 calibrated sensor, 40058..40065 sculk/catalyst/sensor/shrieker/vein):
            // isolate cyan/teal glow texels (excludes bone rims and amethyst) with a wide ramp above the dark teal
            // base (0.255) so interpolated Vanilla textures fade smoothly and all sculk blocks match in brightness.
            float cyan = min(texRgb.g, texRgb.b) - texRgb.r;
            float mask = smoothstep(0.28, 0.72, cyan);
            bool sculkActive = (id == 40004u || id == 40060u || id == 40061u || id == 40064u);
            m.emissive = (sculkActive ? 0.014 : 0.0064) * mask;
        } else {
            vec4 e = VV_EMITTER_A[int(id - 40000u)];
            float bright = max(texRgb.r, max(texRgb.g, texRgb.b));
            m.emissive = min(e.y * smoothstep(e.z, e.w, bright), 1.0);
        }
    }
    return m;
}

#endif
