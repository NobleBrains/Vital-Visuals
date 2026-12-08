#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Bedrock ParticleForwardPBR Lighting (Smoke, Sparks, Splashes)

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec3 fogColor;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;

uniform int renderStage;

// Particles are drawn after the water (Iris particle ordering AFTER: the pack has deferred programs). Blended into
// colortex0 they were re-shaded as seafloor wherever they covered water: they go to the overlay colortex14
// (premultiplied, composite1.fsh lays it over the finished scene) and leave colortex0..4 unchanged (alpha 0).
// Other programs falling back to gbuffers_textured keep the former forward path.
/* RENDERTARGETS: 0,1,2,3,4,14 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outOverlay;

void main() {
#if VV_DEBUG_VIEW == 5
    discard;
#endif
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < alphaTestRef) {
        discard;
    }

    vec3 albedoSrgb = tex.rgb * vColor.rgb;
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    float blockLight = lm.x;
    float skyLight   = lm.y;

    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    float sunIllum  = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllum = moonIllumOrbital * (1.0 - rainStrength);

    vec3 blockAmbient = bedrockBlockAmbient(blockLight);
    vec3 skyAmbient = vec3(0.0);
    vec3 directParticle = vec3(0.0);

#if defined(VV_DIM_OVERWORLD)
    vec3 skyTint = vvSkyAmbientColor(rainStrength);
    float skyIntensity = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
    float sky2 = skyLight * skyLight;
    float sky5 = sky2 * sky2 * skyLight;
    skyAmbient = skyTint * (skyIntensity * sky5);
    if (skyLight > 1e-4) {
        vec3 sunCol  = vvSunColor(brTime);
        vec3 moonCol = vvMoonColor(brTime);
        directParticle = (sunCol * sunIllum + moonCol * moonIllum) * (0.45 * VV_INV_PI * sky5);
    }
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#elif defined(VV_DIM_NETHER)
    vec3 dimAmbient = pow(max(fogColor, vec3(0.0)), vec3(2.2)) * VV_NETHER_AMBIENT;
#elif defined(VV_DIM_END)
    vec3 dimAmbient = vec3(VV_END_AMBIENT);
#else
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#endif

    vec3 lit = albedoLin * (max(blockAmbient + skyAmbient, dimAmbient) * VV_INV_PI + directParticle);
    outScene = vec4(max(lit, vec3(0.0)), alpha);
    outAlbedo = vec4(albedoSrgb, alpha);
    outNormal = vec4(normalize(vNormal) * 0.5 + 0.5, 0.0);
    outMers = vec4(0.0, 0.0, 1.0, 0.0);
    // A = 0.0 marks forward-shaded geometry so deferred pass preserves lit particles
    outLightmap = vec4(lm.x, lm.y, 1.0, 0.0);
    outOverlay = vec4(0.0);
    if (renderStage == MC_RENDER_STAGE_PARTICLES) {
        outOverlay = outScene;
        outScene = outAlbedo = outNormal = outMers = outLightmap = vec4(0.0);
    }
}
