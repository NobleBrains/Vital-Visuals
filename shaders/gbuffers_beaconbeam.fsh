#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Beacon Beam fragment shader
//   Inner core (alpha >= 0.99): replaces terrain G-buffer with colortex4.b = 0.0 so deferred_lighting.glsl gives
//     it uniform, shadow-free Vanilla radiance while still applying fog, volumetrics, and water refraction/SSR.
//   Outer glow shell (alpha < 0.99): leaves the terrain/core G-buffer untouched (alpha = 0) and writes a fogged
//     Vanilla-like halo into overlay colortex14 (composited in composite1.fsh).

#include "/lib/iris/settings.glsl"

uniform sampler2D gtexture;
#if defined(VV_DIM_OVERWORLD)
uniform int isEyeInWater;
#endif

in vec2 vTexCoord;
in vec4 vColor;
in vec3 vViewPos;
flat in float vBeamRad;
flat in vec2 vFogRange;
#if defined(VV_DIM_OVERWORLD)
flat in float vUwFogEnd;
#endif

/* RENDERTARGETS: 1,2,3,4,13,14 */
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outMers;
layout(location = 3) out vec4 outLightmap;
layout(location = 4) out vec4 outGeomNormal;
layout(location = 5) out vec4 outOverlay;

void main() {
#if VV_DEBUG_VIEW == 5
    discard;
#endif
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < 1.0 / 255.0) {
        discard;
    }

    vec3 albedoSrgb = tex.rgb * vColor.rgb;
    if (alpha >= 0.99) {
        outAlbedo = vec4(albedoSrgb, 1.0);
        outNormal = vec4(0.5, 0.5, 1.0, 1.0);
        outMers = vec4(0.0, 0.0, 1.0, 0.0);
        // colortex4.b = 0.0 (a = 1.0) guarantees overwriting terrain behind the beam and flags deferred_lighting.glsl
        outLightmap = vec4(1.0, 1.0, 0.0, 1.0);
        // worldN.y = 0 avoids projecting underwater seafloor caustics onto the beam behind water (water_composite.glsl)
        outGeomNormal = vec4(0.5, 0.5, 1.0, 1.0);
        outOverlay = vec4(0.0);
        return;
    }

    // Outer translucent glow shell -> overlay colortex14 (keep terrain/core G-buffer intact)
    outAlbedo = outNormal = outMers = outLightmap = outGeomNormal = vec4(0.0);

    float viewDist = length(vViewPos);
    float fogF = clamp((viewDist - vFogRange.x) / max(vFogRange.y - vFogRange.x, 1.0), 0.0, 1.0);
#if defined(VV_DIM_OVERWORLD)
    if (isEyeInWater == 1) {
        float f = clamp(viewDist / vUwFogEnd, 0.0, 1.0);
        fogF = max(fogF, f * f * (3.0 - 2.0 * f));
    }
#endif
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    outOverlay = vec4(albedoLin * (vBeamRad * 0.75), alpha * (1.0 - fogF));
}
