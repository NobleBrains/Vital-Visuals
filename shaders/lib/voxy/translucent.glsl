// Vital Visuals — Voxy LOD translucents (drawn after the deferred pass, voxy.json deferedTranslucentRendering)
//
// LOD water writes exactly what gbuffers_water.fsh writes for vanilla water, so composite1.fsh shades both with the
// same Bedrock DeferredWater code (no seam at the LOD border):
//   colortex0: untouched (alpha 0), colortex2: view-space normal, colortex4: (block, sky, 0.5 = water flag, 1)
// The wave normal of vanilla water fades to flat beyond 48 blocks, so LOD water (always farther) uses the flat face.
// composite1.fsh finds LOD water through vxDepthTexTrans (lib/voxy/lod_depth.glsl).
// Other LOD translucents (glass, ice, slime, honey): the same Bedrock Forward PBR Transparent shading as
// gbuffers_water.fsh (lib/bedrock/forward_translucent.glsl) with the per-block labPBR material (lib/voxy/material.glsl);
// uniforms come from voxy.json, the biome SSBO via voxy.json "ssbos". LODs lie beyond the shadow distance: no shadow.

#define VOXY_PATCH
#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/iris/mers.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/ibl.glsl"
#include "/lib/bedrock/fog.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
#include "/lib/bedrock/forward_translucent.glsl"
#include "/lib/voxy/material.glsl"

layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outLightmap;

void voxy_emitFragment(VoxyFragmentParameters parameters) {
    vec2 lm = clamp((parameters.lightMap - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    uint axis = parameters.face >> 1u;
    float sgn = float(parameters.face & 1u) * 2.0 - 1.0;
    vec3 worldN = vec3(axis == 2u ? sgn : 0.0, axis == 0u ? sgn : 0.0, axis == 1u ? sgn : 0.0);
    vec3 viewN = normalize(mat3(vxModelView) * worldN);

    if (parameters.customId == 10008u) {   // block.properties: water
        outScene = vec4(0.0);
        outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
        outLightmap = vec4(lm.x, lm.y, 0.5, 1.0);
        return;
    }

    vec4 c = parameters.sampledColour * parameters.tinting;
    vec3 albedoLin = pow(max(c.rgb, vec3(0.0)), vec3(2.2));
    vec4 ndc = vec4(vec3(gl_FragCoord.xy / vec2(viewWidth, viewHeight), gl_FragCoord.z) * 2.0 - 1.0, 1.0);
    vec4 vp = vxProjInv * ndc;
    vec3 viewPos = vp.xyz / vp.w;
    float fogFar = max(far, float(vxRenderDistance) * 16.0);

    vec3 color = shadeBedrockForwardTranslucent(albedoLin, vvVoxyMaterial(parameters.customId), viewN, viewPos, lm,
                                                1.0, fogFar);
    outScene = vec4(color, c.a);
    outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
    outLightmap = vec4(lm.x, lm.y, 0.0, 1.0);   // like gbuffers_water.fsh: no water flag behind glass
}
