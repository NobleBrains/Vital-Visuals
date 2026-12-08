// Vital Visuals — Distant Horizons LOD translucents (drawn after the deferred pass, like gbuffers_water)
//
// DH water writes exactly what gbuffers_water.fsh writes for vanilla water (colortex0 untouched, colortex2 flat
// view normal, colortex4 water flag 0.5), so composite1.fsh shades vanilla and DH water with the same Bedrock
// DeferredWater code; composite finds DH water through dhDepthTex0 < dhDepthTex1 (lib/lod/lod_depth.glsl).
// Other DH translucents (glass, ice): Bedrock Forward PBR Transparent (lib/bedrock/forward_translucent.glsl).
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
#include "/lib/dh/material.glsl"
#include "/lib/dh/albedo.glsl"

uniform mat4 gbufferModelView;
uniform sampler2D depthtex0;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform ivec2 eyeBrightnessSmooth;
uniform vec3 fogColor;
#include "/lib/lod/lod_depth.glsl"
#include "/lib/bedrock/forward_translucent.glsl"

in vec4 vColor;
in vec2 vLmCoord;
in vec3 vViewPos;
in vec3 vWorldN;
flat in int vMaterial;

/* RENDERTARGETS: 0,2,4 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outLightmap;

void main() {
    // DH translucents are not depth-tested against vanilla geometry: behind any vanilla surface they would show
    // through walls (and DH water would overwrite that pixel's G-buffer)
    if (length(vViewPos) < far - 16.0 || texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r < 1.0) {
        discard;
    }
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vec3 viewN = normalize(mat3(gbufferModelView) * normalize(vWorldN));

    if (vMaterial == DH_BLOCK_WATER) {
        outScene = vec4(0.0);
        outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
        outLightmap = vec4(lm.x, lm.y, 0.5, 1.0);
        return;
    }

    vec4 c = vec4(vvDhAlbedo(vColor), vColor.a);
    vec3 albedoLin = pow(max(c.rgb, vec3(0.0)), vec3(2.2));
    vec3 color = shadeBedrockForwardTranslucent(albedoLin, vvDhMaterial(vMaterial), viewN, vViewPos, lm, 1.0, VV_FOG_FAR);
    outScene = vec4(color, c.a);
    outNormal = vec4(viewN * 0.5 + 0.5, 1.0);
    outLightmap = vec4(lm.x, lm.y, 0.0, 1.0);
}
