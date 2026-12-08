#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — 1:1 Port of Bedrock SunMoonForwardPBR
//
// Spec:
//   - bedrock_shaders/SunMoonForwardPBR/ForwardPBRTransparent/Fragment_04ca511baa.glsl
//       line 34 (pow(tex, 2.2) under optimize_gamma_correction),
//       line 77 (SunMoonColor * texLin * intensity),
//       line 141 (SunMoonEmissiveMultiplier)
//   - bedrock_config/lighting/global.json (SunColor, MoonColor, Illuminance)

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/biome_medium.glsl"

uniform sampler2D gtexture;
uniform int renderStage;
uniform float sunAngle;
uniform float rainStrength;
uniform vec3 sunPosition;
uniform vec3 moonPosition;

in vec2 vTexCoord;
in vec4 vColor;
in vec3 vViewPos;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;

void main() {
#if VV_DEBUG_VIEW == 5 || VV_DEBUG_VIEW == 6
    discard;
#endif
    float brTime = fract(sunAngle - 0.25);
    float weatherFade = 1.0 - rainStrength;

    vec3 viewDir = normalize(vViewPos);
    bool isSun = (renderStage == MC_RENDER_STAGE_SUN) ||
                 (dot(viewDir, normalize(sunPosition)) > dot(viewDir, normalize(moonPosition)));

    // Sun size: shrunk on the geometry in gbuffers_skytextured.vsh (atlas UVs)
    vec4 tex = texture(gtexture, vTexCoord);
    vec3 texLin = pow(max(tex.rgb * vColor.rgb, vec3(0.0)), vec3(2.2));
    if (max(texLin.r, max(texLin.g, texLin.b)) < 1e-4) {
        discard;
    }

#if defined(VV_DIM_END)
    // EndSkyForwardPBR: subtle dark End sky starfield texture over End void fog
    outScene = vec4(texLin * 0.04, tex.a * vColor.a);
    return;
#endif

    vec3 celestialRad;
    if (isSun) {
        // Bedrock SunColor * SunIlluminance * (1 + SunMoonEmissiveMultiplier)
        // Suppress dim pixelated outer halo baked into vanilla sun.png; preserve crisp yellow rim + bright core
        float peak = max(texLin.r, max(texLin.g, texLin.b));
        vec3 sunCore = texLin * smoothstep(0.06, 0.35, peak);
        vec3 sunCol = mix(vvSunColor(brTime), vec3(1.0), 0.15 * smoothstep(0.6, 0.98, peak));
        float sunIllum = max(vvSunIlluminance(brTime), 0.25);
        celestialRad = sunCore * sunCol * (sunIllum * 18.0 * weatherFade);
    } else {
        // Bedrock MoonColor * MoonIlluminance (preserves crisp lunar phases)
        vec3 moonCol = vvMoonColor(brTime);
        float moonIllum = max(vvMoonIlluminance(brTime), 0.12);
        celestialRad = texLin * moonCol * (moonIllum * 1.4 * weatherFade);
    }

    outScene = vec4(celestialRad, tex.a * vColor.a);
}
