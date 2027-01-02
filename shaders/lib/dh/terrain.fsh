// Vital Visuals — Distant Horizons LOD terrain into the opaque G-buffer (same layout as lib/iris/gbuffer_opaque.fsh)
//
// The deferred pass then lights DH terrain exactly like near terrain (lib/lod/lod_depth.glsl: dhDepthTex1 where
// the vanilla depth is empty). Albedo: lib/dh/albedo.glsl; Java face shading like oldLighting; MERS per DH material
// class (lib/dh/material.glsl).
// Inside the vanilla render distance vanilla chunks win: DH fragments closer than far - 16 are discarded (no
// z-fighting / double geometry at the border, vanilla depth does not know DH).
#include "/lib/iris/settings.glsl"
#include "/lib/iris/mers.glsl"
#include "/lib/dh/material.glsl"
#include "/lib/dh/albedo.glsl"

uniform mat4 gbufferModelView;
uniform float far;

in vec4 vColor;
in vec2 vLmCoord;
in vec3 vViewPos;
in vec3 vWorldN;
flat in int vMaterial;

/* RENDERTARGETS: 0,1,2,3,4,13 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outGeomNormal;

void main() {
    if (length(vViewPos) < far - 16.0) {
        discard;
    }
    vec3 worldN = normalize(vWorldN);
    vec3 a = abs(worldN);
    // Legacy face shading baked into the albedo like Iris oldLighting=true (up 1.0, down 0.5, N/S 0.8, E/W 0.6)
    float shade = (a.y > a.x && a.y > a.z) ? (worldN.y > 0.0 ? 1.0 : 0.5) : (a.z > a.x ? 0.8 : 0.6);

    vec3 base = vvDhAlbedo(vColor);
    vec3 albedoSrgb = base * shade;
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    BedrockMers m = vvDhMaterial(vMaterial);

    vec3 viewN = normalize(mat3(gbufferModelView) * worldN);
    float simpleLight = max(0.08, max(lm.x, lm.y));
    outScene = vec4(albedoLin * simpleLight, 1.0);
    outAlbedo = vec4(albedoSrgb, 1.0);
    outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
    outMers = vec4(m.metalness, sqrt(m.emissive), m.roughness, m.subsurface);
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
    outGeomNormal = vec4(worldN * 0.5 + 0.5, 1.0);
}
