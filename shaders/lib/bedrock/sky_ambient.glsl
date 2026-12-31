// Vital Visuals — Bedrock SkyAmbientLightColorIntensity (indirect sky light colour & intensity)
//
// Spec (CPU-side uniform, derived from ~90 RenderDoc uniform dumps, tools/rd_dump_uniforms.py):
//   rgb = biome sky colour (minecraft:sky_color, else HSB(0.62222 - 0.05 f, 0.5 + 0.1 f, 1),
//         f = clamp(T / 3, -1, 1)), normalised to its max channel. CONSTANT over the day:
//         calib2_t00..t23 all (0.4750, 0.6543, 1.0) at sun elevations 0.06..1.0 and at night.
//   w   = 0.25 * (sun illuminance + moon illuminance + ambient.illuminance 0.02)
//         (calib2_t00: 0.25 * (29.0791 + 0.02) = 7.2748; noon 25.005; night 0.25 * 0.42 = 0.105)
// Requires lib/data/bedrock_lighting.glsl and lib/bedrock/biome_medium.glsl to be included first.

#ifndef VV_SKY_AMBIENT_GLSL
#define VV_SKY_AMBIENT_GLSL

vec3 vvSkyAmbientColor(float rainStrength) {
    // Unchanged by weather: rain_noon CloudsForwardPBR dump = (0.4750, 0.6543, 1.0, 25.005), same as clear noon
    // (the grey rain sky colour only replaces SkyZenith/HorizonColor, not the sky ambient).
    return (vvAirPhase.w > 0.5) ? vvBiomeSkyAmbient.rgb : vec3(0.4733, 0.6559, 1.0);
}

float vvSkyAmbientIntensity(float sunIlluminance, float moonIlluminance) {
    return VV_SKY_INDIRECT_MULT * (sunIlluminance + moonIlluminance + VV_OVERWORLD_AMBIENT);
}

// Bedrock block light (indirect), RenderChunkPrepass/GeometryPrepassAlphaTest/Fragment_1bfaff435f.glsl
// lines 324-328 (vertex light colour absent -> colour from the block light level b = lightmapUV.x) and
// DiscreteIndirectCombinedLightingPass line 48: lightColor * BlockBaseAmbientLightColorIntensity.w.
// BlockBaseAmbientLightColorIntensity = (1, 1, 1, 5.625) in every dump (Overworld/Nether, day/night).
const float VV_BLOCK_AMBIENT_INTENSITY = 5.625;

#if !defined(VOXY_PATCH)
uniform float nightVision;           // 0..1, flickers out in the last seconds of the effect
uniform float darknessLightFactor;   // warden darkness pulse, 0..0.45
// Neutral indirect floor under night vision: lifts unlit caves to a readable level after auto exposure
const float VV_NIGHT_VISION_AMBIENT = 1.0;
#endif

// Coloured block light hue at the current surface (lib/bedrock/colored_light.glsl); vec3(1) = Bedrock colour
vec3 vvBlockTintCur = vec3(1.0);

vec3 bedrockBlockAmbient(float blockLight) {
    float c = blockLight * blockLight;
    vec3 col = clamp(vec3(c,
                          c * ((c * 0.6 + 0.4) * 0.6 + 0.4),
                          c * (c * c * 0.6 + 0.4)), 0.0, 1.0);
    col *= VV_BLOCK_AMBIENT_INTENSITY * vvBlockTintCur;
#if !defined(VOXY_PATCH)
    // Java status effects (no Bedrock counterpart in the spec): vanilla brightens its lightmap under night vision
    // and pulses it darker under the warden's darkness. Both act on the indirect light, so the block ambient
    // carries them: night vision as a neutral floor, darkness as a scale (darknessLightFactor peaks at 0.45).
    col = max(col, vec3(nightVision * VV_NIGHT_VISION_AMBIENT));
    col *= clamp(1.0 - 2.0 * darknessLightFactor, 0.0, 1.0);
#endif
    return col;
}

#endif
