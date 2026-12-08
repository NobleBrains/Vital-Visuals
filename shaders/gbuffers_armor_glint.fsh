#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Enchantment glint, Bedrock ActorGlintPrepass/GeometryPrepass:
//   albedo += (GlintColor * glintTex * TileLightColor)^2   (G-buffer albedo, lit afterwards like the surface)
// The glint is drawn with the entities, before deferred, so it goes into the albedo target (colortex1, sRGB like
// Bedrock's albedo). blend.gbuffers_armor_glint = SRC_COLOR ONE ZERO ONE gives exactly dst + c^2, alpha unchanged.
// (Additive radiance in colortex0 was overwritten by the deferred lighting: the glint never showed.)

uniform sampler2D gtexture;

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 1 */
layout(location = 0) out vec4 outAlbedo;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    outAlbedo = vec4(tex.rgb * vColor.rgb, 0.0);
}
