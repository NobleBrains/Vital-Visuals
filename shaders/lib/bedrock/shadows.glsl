#include "/lib/config.glsl"
// Vital Visuals — Bedrock-Matched Shadow Projection & Soft PCF Sampling
//
// Spec:
//   - bedrock_config/renderer/platform_config/pc/shadow_configuration.pc.json
//       resolution = 2048, shadow_range.far = 128.0,
//       normal_offset_strength = 0.065, bias = 0.000275, slope_bias = 0.00003
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DirectionalLightingPass/Fragment_700ec0f779.glsl
//       line 212 (normal offset), line 474 (smoothstep fade over last 8 blocks)

const int   shadowMapResolution = 2048; // [1024 2048]
const float shadowDistance      = 128.0; // [64.0 80.0 128.0]
const float shadowDistanceRenderMul = 1.0;
// Tilt of the sun / moon path (Bedrock lighting/global.json orbital.orbital_offset_degrees, default 0)
const float sunPathRotation = 0.0; // [-40.0 -30.0 -20.0 -10.0 0.0 10.0 20.0 30.0 40.0]

const float VV_SHADOW_BIAS          = 0.000275;
const float VV_SHADOW_SLOPE_BIAS    = 0.00003;
const float VV_SHADOW_NORMAL_OFFSET = 0.065;
const float VV_SHADOW_DISTORT_BIAS  = 0.85;
// NdLFloor — engine constant; RenderDoc water_noon eid 38347/38410: 0.04 (all cascades).
// Bedrock clamps N.L to [NdLFloor, 1] before the slope term tan(acos(N.L)) of the shadow bias
// (DirectionalLightingPass lines 257-258, 325-326, 419-420). Max slope factor ~ 25.
const float VV_SHADOW_NDL_FLOOR     = 0.04;

// Bedrock Pixel-Aligned Shadow Quantization
// Spec: DirectionalLightingPass/Fragment_700ec0f779.glsl lines 92-93 & 179-182
//   RenderDoc biome_lush_caves_noon_uniforms.json:
//     QuantizationParameters                  = (1.0, 1.0, 0.0625, 1.0)
//     QuantizationPrecisionRoundingParameters = (0.05, 0.0, 0.0, 0.0)
const float VV_QUANT_TEXEL_SIZE = 1.0 / float(VV_SHADOW_PIXELS); // 1/16 block texel (Bedrock texel_size 16)
const float VV_QUANT_NORM_ROUND = 0.05;

vec3 quantizeBedrockWorldPos(vec3 worldPos, vec3 rawGeomWorldN) {
#if VV_SHADOW_STYLE == 1
    return worldPos;   // soft_shadows: QuantizationParameters = 0, the real position (line 184)
#endif
    vec3 nRounded = round(rawGeomWorldN * (1.0 / VV_QUANT_NORM_ROUND));
    vec3 geomN = (dot(nRounded, nRounded) > 0.5) ? normalize(nRounded) : rawGeomWorldN;
    vec3 texelShift = (vec3(0.5) - fract(worldPos * float(VV_SHADOW_PIXELS))) * VV_QUANT_TEXEL_SIZE;
    return worldPos + (texelShift - geomN * dot(texelShift, geomN));
}

// Gentle radial distortion concentrates texel density near the camera (cascade-like crispness)
vec2 distortShadowClip(vec2 clipXY) {
    float len = length(clipXY);
    float factor = (1.0 - VV_SHADOW_DISTORT_BIAS) + len * VV_SHADOW_DISTORT_BIAS;
    return clipXY / factor;
}

#ifdef VV_SHADOW_SAMPLE
uniform sampler2D shadowtex0;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

// Returns the shadow visibility; `transmittance` receives Bedrock's subsurface transmittance
// (DirectionalLightingPass lines 266, 296: 1 - smoothstep(0, 1, (receiverDepth - occluderDepth) * falloff),
// falloff = SSS.z * length(CascadesShadowInvProj * (0,0,1,0)) -> 0.5 per block of occluder thickness).
float vvShadowSample(vec3 playerPos, vec3 worldNormal, vec3 worldLightDir, float viewDepth,
                     bool wantSss, out float transmittance) {
    transmittance = 1.0;
    // Fade to 1.0 over [range - min(range * 0.1, 8), range] of view depth (line 474)
    float fadeStart = max(0.0, shadowDistance - min(shadowDistance * 0.1, 8.0));
    float distFade = smoothstep(fadeStart, shadowDistance, viewDepth);
    if (distFade >= 1.0) {
        return 1.0;
    }

    float rawNdL = dot(worldNormal, worldLightDir);
    float NdL = clamp(rawNdL, 0.0, 1.0);
    // Normal offset (line 212): Bedrock uses DirectionalLightSourceShadowDirection, which points away
    // from the light, so lit faces always get the full 0.065-block offset.
    float NdShadowDir = max(-rawNdL, 0.0);
    vec3 offsetPos = playerPos + worldNormal * (VV_SHADOW_NORMAL_OFFSET * clamp(1.0 - NdShadowDir, 0.0, 1.0));

    vec4 shadowView = shadowModelView * vec4(offsetPos, 1.0);
    vec4 shadowClip = shadowProjection * shadowView;
    shadowClip.xyz /= shadowClip.w;

    float len = length(shadowClip.xy);
    float distortFactor = (1.0 - VV_SHADOW_DISTORT_BIAS) + len * VV_SHADOW_DISTORT_BIAS;
    shadowClip.xy /= distortFactor;
    // Scale Z to avoid near/far clipping while preserving depth precision
    shadowClip.z *= 0.5;

    vec3 shadowCoord = shadowClip.xyz * 0.5 + 0.5;
    if (any(lessThan(shadowCoord.xy, vec2(0.001))) || any(greaterThan(shadowCoord.xy, vec2(0.999)))) {
        return 1.0;
    }

    // Iris adaptation: one distorted map instead of 4 cascades, so the depth bias is in our map's units
    // (Bedrock cascade bias y + z * tan(acos(clamp(N.L, NdLFloor, 1))), line 258).
    float NdLBias = clamp(NdL, VV_SHADOW_NDL_FLOOR, 1.0);
    float slope = sqrt(1.0 - NdLBias * NdLBias) / NdLBias;
    // Scaled to our map: the Bedrock values are in units of a cascade's depth range, ours spans the whole shadow
    // volume, so the same numbers are several times thicker in blocks. The former max(bias, 0.0008) x 1 let the sun
    // through ~0.1 block of wall at a low sun: a lit strip at the foot of every wall facing away from it (cave at
    // t=12000). x 0.15 closes it; no acne in shadow_evening / calib2_t12 / mushroom_sunset / badlands_dusk.
    float bias = (max(VV_SHADOW_BIAS, 0.0008) + VV_SHADOW_SLOPE_BIAS * slope) * distortFactor * 0.15;
    float cmpZ = shadowCoord.z - bias;

#if VV_SHADOW_STYLE == 1
    // soft_shadows: N x N bilinear PCF (DirectionalLightingPass lines 285-299, step() per gather + bilinear weights).
    float filterBlocks = clamp(0.16 + max(viewDepth - 10.0, 0.0) * 0.0098, 0.16, 1.0);
    float uvPerBlock = 1.0 / (2.0 * shadowDistance * distortFactor);
    vec2 stepUv = vec2(filterBlocks * uvPerBlock * 0.25);
    ivec2 pcfSize = textureSize(shadowtex0, 0);
    vec2 pcfSizeF = vec2(pcfSize);
    ivec2 pcfMax = pcfSize - 2;
    vec2 stepTp = stepUv * pcfSizeF;
    vec2 baseTp = shadowCoord.xy * pcfSizeF - 0.5 - 1.5 * stepTp;
    float blocksPerUnit = 4.0 / max(abs(shadowProjection[2][2]), 1e-6);
    // The filter reaches neighbours a little further from the light on slopes: bias by the filter radius x slope
    float pcfCmpZ = cmpZ - min(slope, 10.0) * filterBlocks * 0.5 / max(blocksPerUnit, 1.0);
#if __VERSION__ >= 400
    vec2 invPcfSize = 1.0 / pcfSizeF;
#endif
    float shadow = 0.0;
    for (int j = 0; j < 4; j++) {
        for (int i = 0; i < 4; i++) {
            vec2 tp = clamp(baseTp + vec2(float(i), float(j)) * stepTp, vec2(0.0), vec2(pcfMax));
            ivec2 t0 = ivec2(floor(tp));
            vec2 tf = tp - vec2(t0);
#if __VERSION__ >= 400
            vec4 g = textureGather(shadowtex0, (vec2(t0) + 1.0) * invPcfSize, 0);
#else
            vec4 g = vec4(texelFetch(shadowtex0, t0 + ivec2(0, 1), 0).r, texelFetch(shadowtex0, t0 + ivec2(1, 1), 0).r,
                          texelFetch(shadowtex0, t0 + ivec2(1, 0), 0).r, texelFetch(shadowtex0, t0, 0).r);
#endif
            vec4 lit = step(vec4(pcfCmpZ), g);
            shadow += mix(mix(lit.w, lit.z, tf.x), mix(lit.x, lit.y, tf.x), tf.y);
        }
    }
    shadow *= 1.0 / 16.0;
#else
    // Bedrock DirectionalLightingPass line 381-383 (QuantizationParameters.x != 0.0):
    // Crisp 1-tap depth compare on quantized 1/16-block texel (pixel-aligned shadows)
    float shadow = float(texture(shadowtex0, shadowCoord.xy).r >= cmpZ);
#endif
    if (!wantSss) {
        return mix(shadow, 1.0, distFade);
    }

    // Subsurface transmittance: bilinear-weighted over the 2x2 gather (lines 264-266)
#if VV_SHADOW_STYLE != 1
    ivec2 pcfSize = textureSize(shadowtex0, 0);
    vec2 pcfSizeF = vec2(pcfSize);
    ivec2 pcfMax = pcfSize - 2;
    float blocksPerUnit = 4.0 / max(abs(shadowProjection[2][2]), 1e-6);
#if __VERSION__ >= 400
    vec2 invPcfSize = 1.0 / pcfSizeF;
#endif
#endif
    vec2 texPos = clamp(shadowCoord.xy * pcfSizeF - 0.5, vec2(0.0), vec2(pcfMax));
    ivec2 i0 = ivec2(floor(texPos));
    vec2 f = texPos - vec2(i0);
#if __VERSION__ >= 400
    vec4 occ = textureGather(shadowtex0, (vec2(i0) + 1.0) * invPcfSize, 0);
#else
    vec4 occ = vec4(texelFetch(shadowtex0, i0 + ivec2(0, 1), 0).r,   // gather .x
                    texelFetch(shadowtex0, i0 + ivec2(1, 1), 0).r,   // gather .y
                    texelFetch(shadowtex0, i0 + ivec2(1, 0), 0).r,   // gather .z
                    texelFetch(shadowtex0, i0,               0).r);  // gather .w
#endif
    // shadowCoord.z = ndc * 0.25 + 0.5 -> 1 coord unit = 4 ndc units = 4 / |P22| blocks
    vec4 t = vec4(1.0) - smoothstep(vec4(0.0), vec4(1.0), (vec4(shadowCoord.z) - occ) * (0.5 * blocksPerUnit));
    // Faded out with the shadow over the last blocks of the shadow range (no pop at shadowDistance)
    transmittance = mix(mix(mix(t.w, t.z, f.x), mix(t.x, t.y, f.x), f.y), 1.0, distFade);

    return mix(shadow, 1.0, distFade);
}

// Shadow + subsurface transmittance (the 2x2 transmittance taps only when subsurface > 0)
float sampleBedrockShadowSss(vec3 playerPos, vec3 worldNormal, vec3 worldLightDir, float viewDepth,
                             float subsurface, out float transmittance) {
    return vvShadowSample(playerPos, worldNormal, worldLightDir, viewDepth, subsurface > 0.0, transmittance);
}

float sampleBedrockShadow(vec3 playerPos, vec3 worldNormal, vec3 worldLightDir, float viewDist) {
    float transmittance;
    return vvShadowSample(playerPos, worldNormal, worldLightDir, viewDist, false, transmittance);
}

// Bedrock Cloud Shadows
// Spec: DirectionalLightingPass/Fragment_700ec0f779.glsl lines 402-470,
//       VolumetricsShadows/SampleCascadedShadows/Compute_8a0c7c4307.glsl lines 236-293
// RenderDoc water_noon (tools/rd_dump_uniforms.py, eids 38347/38410):
//   EmissiveMultiplierAndDesaturationAndCloudPCFAndContribution.zw = (16, 0.4)
//   QuantizationParameters.x = 1 (surfaces) / 0 (volumetrics), VolumeShadowSettings.x = 1
//   ShadowFilterOffset = 1/2048, map 2048, CloudShadowProj ortho scale 0.0033305 -> 600.5 blocks wide
// Surfaces: pixel quantization forces a single depth tap -> hard cloud edges (0.29-block texels).
// Volumetrics: clamp(16 * 1, 1, 9) = 9x9 PCF at 1-texel spacing -> ~2.6-block wide penumbra.
// Result: visibility < 1 -> max(visibility, 1 - contribution).
// Iris compromise: no cloud depth map; the vanilla clouds texture (12-block cells, binary alpha)
// is projected along the light ray onto the middle of the cloud layer, at the drift measured from the vanilla
// clouds (lib/bedrock/cloud_track.glsl). The elevation/rain fades below are ours.
#include "/lib/bedrock/cloud_track.glsl"
const float VV_CLOUD_SHADOW_CONTRIB    = 0.40;
const float VV_CLOUD_CELL              = VV_CLOUD_CELL_SIZE;   // blocks per clouds.png texel
const float VV_CLOUD_SHADOW_TEXEL      = (2.0 / 0.0033305) / 2048.0;     // 0.293 blocks
const float VV_CLOUD_SHADOW_PCF_VOLUME = 9.0 * VV_CLOUD_SHADOW_TEXEL;    // 2.64 blocks

// Box-filtered cloud coverage over a filterBlocks-wide square (exact for width < 1 cell; 0 = point tap)
ivec2 vvWrapCloudCell(ivec2 c, ivec2 size) {
    ivec2 mask = size - 1;
    if ((size.x & mask.x) == 0 && (size.y & mask.y) == 0) {
        return c & mask;
    }
    return ((c % size) + size) % size;
}

float bedrockCloudCoverage(sampler2D cloudsTex, vec2 cellPos, float filterBlocks) {
    ivec2 size = textureSize(cloudsTex, 0);
    float w = filterBlocks * (1.0 / VV_CLOUD_CELL);
    if (w <= 0.0) {
        ivec2 c = ivec2(floor(cellPos));
        return texelFetch(cloudsTex, vvWrapCloudCell(c, size), 0).a;
    }
    vec2 lo = cellPos - 0.5 * w;
    vec2 i0 = floor(lo);
    vec2 f  = clamp((i0 + 1.0 - lo) / w, 0.0, 1.0); // share of the box inside the first cell
    ivec2 c0 = vvWrapCloudCell(ivec2(i0), size);
    // ~61% of froxel taps fall inside a single cloud cell: 1 fetch instead of 4
    if (f.x >= 1.0 && f.y >= 1.0) {
        return texelFetch(cloudsTex, c0, 0).a;
    }
    ivec2 c1 = vvWrapCloudCell(c0 + 1, size);
    float a00 = texelFetch(cloudsTex, c0, 0).a;
    float a10 = texelFetch(cloudsTex, ivec2(c1.x, c0.y), 0).a;
    float a01 = texelFetch(cloudsTex, ivec2(c0.x, c1.y), 0).a;
    float a11 = texelFetch(cloudsTex, c1, 0).a;
    return mix(mix(a11, a01, f.x), mix(a10, a00, f.x), f.y);
}

float sampleBedrockCloudShadow(
    sampler2D cloudsTex,
    vec3 worldPos,
    vec3 worldLightDir,
    float rainStrength,
    float filterBlocks
) {
    float cloudY = vvCloudState.y + 0.5 * VV_CLOUD_THICKNESS;
    // No shadow until the drift is locked to the vanilla clouds (they have to be on screen once)
    if (vvCloudState.w < 1.5 || worldPos.y >= cloudY || worldLightDir.y <= 0.05 || rainStrength >= 0.99) {
        return 1.0;
    }
    float elevFade = smoothstep(0.05, 0.22, worldLightDir.y);
    float t = (cloudY - worldPos.y) / max(worldLightDir.y, 0.08);
    vec2 hitXZ = worldPos.xz + worldLightDir.xz * min(t, 1200.0);
    vec2 cellPos = (hitXZ + vec2(vvCloudState.x, VV_CLOUD_Z_OFFSET)) / VV_CLOUD_CELL;

    float coverage = bedrockCloudCoverage(cloudsTex, cellPos, filterBlocks);
    float cloudFactor = clamp(coverage, 0.0, 1.0) * elevFade * (1.0 - rainStrength);
    return 1.0 - VV_CLOUD_SHADOW_CONTRIB * cloudFactor;
}
#endif
