#include "/lib/config.glsl"
// Vital Visuals — 1:1 Port of Bedrock Pixel-Aligned Water Surface Normal (Heightmap Gradient)
//
// Spec:
//   - bedrock_config/water/water.json: "waves": {"enabled": false}
//   - bedrock_shaders/WaterPrepass/DoWaterSurfaceBuffer/Fragment_454ededd37.glsl
//       lines 110-159 (heightmap-to-normal texel gradient on the 16x16 water sprite)
//
// Clamps neighbor taps inside the 16x16 sprite tile so it never bleeds across
// Minecraft's block texture atlas boundaries.

vec3 computeBedrockWaterNormalFromTexture(
    sampler2D waterTex,
    vec2 uv,
    mat3 tbnView,
    vec3 geomViewNormal,
    float viewDist
) {
    // Smooth distance fade matches Bedrock's mip-based micro-ripple attenuation;
    // gentle slope scale (0.35) keeps center sun sparkle crisp without false edge-grid glints
    float distFade = (1.0 - smoothstep(12.0, 48.0, viewDist)) * (0.35 * float(VV_WATER_RIPPLES) / 100.0);
    if (distFade <= 1e-5) {
        return geomViewNormal;
    }

    ivec2 texSizeI = textureSize(waterTex, 0);
    vec2 texSize = vec2(texSizeI);
    vec2 texelPos = uv * texSize;

    // Locate current texel inside its 16x16 sprite cell to prevent atlas-border bleeding
    ivec2 baseTexel = clamp(ivec2(floor(texelPos)), ivec2(0), texSizeI - 1);
    ivec2 inSprite = baseTexel & 15;
    vec2 fracPos = texelPos - vec2(baseTexel);

    int sx = (fracPos.x < 0.5) ? -1 : 1;
    int sy = (fracPos.y < 0.5) ? -1 : 1;
    if (inSprite.x <= 0)  sx =  1;
    if (inSprite.x >= 15) sx = -1;
    if (inSprite.y <= 0)  sy =  1;
    if (inSprite.y >= 15) sy = -1;

    ivec2 tapX = clamp(baseTexel + ivec2(sx, 0), ivec2(0), texSizeI - 1);
    ivec2 tapY = clamp(baseTexel + ivec2(0, sy), ivec2(0), texSizeI - 1);
    float hC = dot(texelFetch(waterTex, baseTexel, 0).rgb, vec3(0.299, 0.587, 0.114));
    float hX = dot(texelFetch(waterTex, tapX, 0).rgb, vec3(0.299, 0.587, 0.114));
    float hY = dot(texelFetch(waterTex, tapY, 0).rgb, vec3(0.299, 0.587, 0.114));

    float dx = (hC - hX) * float(sx);
    float dy = (hC - hY) * float(sy);

    return normalize(tbnView[0] * (dx * distFade) + tbnView[1] * (dy * distFade) + tbnView[2]);
}
