// Vital Visuals — Voxy LOD terrain into the opaque G-buffer (same layout as lib/iris/gbuffer_opaque.fsh)
//
// Voxy (voxy.json opaqueDrawBuffers 0,1,2,3,4,13) calls voxy_emitFragment for every LOD fragment. The deferred
// pass then lights LOD terrain exactly like near terrain (lib/bedrock/deferred_lighting.glsl reads the LOD depth
// from vxDepthTexOpaque where the vanilla depth is empty).
// Voxy has no specular/normal atlas and no vertex AO: the MERS values are per-block averages of the labPBR data
// (lib/voxy/material.glsl), AO = 1.

#define VOXY_PATCH
#include "/lib/iris/mers.glsl"
#include "/lib/voxy/material.glsl"

layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outGeomNormal;

void voxy_emitFragment(VoxyFragmentParameters parameters) {
    // Face index: axis = face >> 1 (0 = Y, 1 = Z, 2 = X), sign = face & 1 (1 = positive)
    uint axis = parameters.face >> 1u;
    float sgn = float(parameters.face & 1u) * 2.0 - 1.0;
    vec3 worldN = vec3(axis == 2u ? sgn : 0.0, axis == 0u ? sgn : 0.0, axis == 1u ? sgn : 0.0);

    // Legacy face shading baked into the albedo like Iris oldLighting=true (up 1.0, down 0.5, N/S 0.8, E/W 0.6)
    float shade = (axis == 0u) ? ((sgn > 0.0) ? 1.0 : 0.5) : ((axis == 1u) ? 0.8 : 0.6);
    vec3 albedoSrgb = parameters.sampledColour.rgb * parameters.tinting.rgb * shade;
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    vec2 lm = clamp((parameters.lightMap - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    BedrockMers m = vvVoxyMaterial(parameters.customId);

    vec3 viewN = normalize(mat3(vxModelView) * worldN);
    float simpleLight = max(0.08, max(lm.x, lm.y));
    outScene = vec4(albedoLin * simpleLight, 1.0);
    outAlbedo = vec4(albedoSrgb, 1.0);
    outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
    outMers = vec4(m.metalness, sqrt(m.emissive), m.roughness, m.subsurface);
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);    // block light, sky light, AO, deferred-lit flag
    outGeomNormal = vec4(worldN * 0.5 + 0.5, 1.0);
}
