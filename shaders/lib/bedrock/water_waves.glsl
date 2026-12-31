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
    vec2 texSize = vec2(textureSize(waterTex, 0));
    vec2 texelPos = uv * texSize;
    vec2 invTexSize = 1.0 / texSize;

    // Locate current texel inside its 16x16 sprite cell to prevent atlas-border bleeding
    vec2 baseTexel = floor(texelPos);
    vec2 inSprite = mod(baseTexel, 16.0);
    vec2 fracPos = fract(texelPos);

    float sx = (fracPos.x < 0.5) ? -1.0 : 1.0;
    float sy = (fracPos.y < 0.5) ? -1.0 : 1.0;
    if (inSprite.x <= 0.5)  sx =  1.0;
    if (inSprite.x >= 14.5) sx = -1.0;
    if (inSprite.y <= 0.5)  sy =  1.0;
    if (inSprite.y >= 14.5) sy = -1.0;

    vec2 cellCenter = (baseTexel + 0.5) * invTexSize;
    float hC = dot(textureLod(waterTex, cellCenter, 0.0).rgb, vec3(0.299, 0.587, 0.114));
    float hX = dot(textureLod(waterTex, cellCenter + vec2(sx * invTexSize.x, 0.0), 0.0).rgb, vec3(0.299, 0.587, 0.114));
    float hY = dot(textureLod(waterTex, cellCenter + vec2(0.0, sy * invTexSize.y), 0.0).rgb, vec3(0.299, 0.587, 0.114));

    float dx = (hC - hX) * sx;
    float dy = (hC - hY) * sy;

    // Smooth distance fade matches Bedrock's mip-based micro-ripple attenuation;
    // gentle slope scale (0.35) keeps center sun sparkle crisp without false edge-grid glints
    float distFade = (1.0 - smoothstep(12.0, 48.0, viewDist)) * 0.35 * (float(VV_WATER_RIPPLES) / 100.0);
    vec3 tangentN = normalize(vec3(dx * distFade, dy * distFade, 1.0));

    return normalize(tbnView * tangentN);
}
