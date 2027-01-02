// Vital Visuals — coloured block light (option VV_COLORED_LIGHT, off by default)
//
// Bedrock: every PC preset of platform_configuration.pc.json sets "block_lights": "off", so Vibrant Visuals lights
// all blocks with the one warm block-light curve (bedrockBlockAmbient). This option keeps that curve (brightness,
// reach and occlusion stay the vanilla light map) and only changes its hue near coloured light sources.
//
// 1. shadow.vsh: every terrain vertex writes its block into vvVoxel (128 x 64 x 128 blocks around the camera):
//    emitters (at_midBlock.w > 0) their colour, taken from the bright texels of their own texture (so resource
//    packs and modded blocks work), solid-layer blocks an occluder flag.
// 2. shadowcomp.csh: flood fill, one block per frame, ping-pong vvLightA / vvLightB, shifted with the camera.
// 3. Lighting: bedrockBlockAmbient() x vvBlockTintCur, the flood colour relative to a torch flame.

#ifndef VV_COLORED_LIGHT_GLSL
#define VV_COLORED_LIGHT_GLSL

#include "/lib/config.glsl"

const ivec3 VV_LIGHT_VOL   = ivec3(128, 64, 128);
const float VV_LIGHT_DECAY = 0.70;                   // per step of the neighbour average: each light dominates its own surroundings
// Torch flame colour (linear, bright-texel weighted like shadow.vsh) = Bedrock's block light colour: tint 1
const vec3  VV_LIGHT_REF   = vec3(1.0, 0.74, 0.33);

ivec3 vvLightVolOrigin(vec3 camPos) {
    return ivec3(floor(camPos)) - VV_LIGHT_VOL / 2;
}

bool vvInLightVol(ivec3 p) {
    return all(greaterThanEqual(p, ivec3(0))) && all(lessThan(p, VV_LIGHT_VOL));
}

#if VV_COLORED_LIGHT == 1 && defined(VV_COLORED_LIGHT_SAMPLE) && defined(VV_DIM_OVERWORLD)
uniform sampler3D vvLightASampler;
uniform sampler3D vvLightBSampler;
uniform int frameCounter;

// Hue multiplier for the block light at a surface (world position, world normal); vec3(1) = Bedrock colour
vec3 vvBlockLightTint(vec3 worldPos, vec3 worldNormal) {
    vec3 uv = (worldPos + worldNormal * 0.5 - vec3(vvLightVolOrigin(cameraPosition))) / vec3(VV_LIGHT_VOL);
    if (any(lessThan(uv, vec3(0.0))) || any(greaterThan(uv, vec3(1.0)))) return vec3(1.0);
    vec3 f;
    if (frameCounter % 2 == 0) f = texture(vvLightBSampler, uv).rgb;   // shadowcomp wrote B this frame
    else                       f = texture(vvLightASampler, uv).rgb;
    float peak = max(f.r, max(f.g, f.b));
    if (peak < 1e-4) return vec3(1.0);
    // Hue relative to a torch flame: Bedrock's warm block light x ratio = the light source's colour
    vec3 ratio = (f / peak) / VV_LIGHT_REF;
    ratio = min(ratio / max(dot(ratio, vec3(0.2126, 0.7152, 0.0722)), 1e-4), vec3(4.0));  // keep the brightness
    // Warm lights (glowstone, lamps, fire, lanterns: deviation < 0.4) keep exactly the Bedrock colour, clearly
    // coloured ones (soul fire, redstone, amethyst, sea lantern, lava) get their own
    float dev = max(abs(ratio.r - 1.0), max(abs(ratio.g - 1.0), abs(ratio.b - 1.0)));
    float w = smoothstep(1e-4, 2e-3, peak) * smoothstep(0.4, 0.8, dev) * float(VV_COLORED_LIGHT_STRENGTH) / 100.0;
    return mix(vec3(1.0), ratio, w);
}
#define VV_SET_BLOCK_TINT(worldPos, worldNormal) vvBlockTintCur = vvBlockLightTint(worldPos, worldNormal)
#else
#define VV_SET_BLOCK_TINT(worldPos, worldNormal)
#endif

#endif
