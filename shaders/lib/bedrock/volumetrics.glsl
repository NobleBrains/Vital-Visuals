// Vital Visuals — 1:1 Port of Bedrock 3D Froxel VolumeScattering
//
// Spec:
//   - bedrock_shaders/PopulateVolume/Populate/Compute_0e55361420.glsl
//   - bedrock_shaders/VolumeScattering/Scattering/Compute_b283e77cb3.glsl
//   - bedrock_config/fogs/beach_fog_setting.json & cold_taiga_fog_setting.json:
//       per-biome air medium -> lib/data/bedrock_biome_volumetrics.glsl, zero_density_height = 320.0
//   - RenderDoc calib2_t00_uniforms.json: VolumeNearFar = [0.025, 250.0]

#include "/lib/config.glsl"

// Grid size: VV_VOL_RES (lib/config.glsl); keep workGroups in deferred.csh / deferred_a.csh and the image sizes in
// shaders.properties in sync
#if VV_VOL_RES == 1
const ivec3 VV_VOL_DIM_I    = ivec3(256, 144, 64);
const vec3  VV_VOL_DIM      = vec3(256.0, 144.0, 64.0);
#else
const ivec3 VV_VOL_DIM_I    = ivec3(128, 72, 64);
const vec3  VV_VOL_DIM      = vec3(128.0, 72.0, 64.0);
#endif
const float VV_VOL_NEAR     = 0.025;
const float VV_VOL_FAR      = 250.0;
const float VV_VOL_EXP_K    = 4.0;
const float VV_VOL_EXP_M1   = 53.598150033144236;   // exp(4.0) - 1.0
const float VV_VOL_EXP_INV  = 0.01865736022591591;  // 1.0 / (exp(4.0) - 1.0)

// Air extinction / albedo / phase g are per biome: lib/data/bedrock_biome_volumetrics.glsl (generated),
// smoothed in prepare.csh (lib/bedrock/biome_medium.glsl)
const float VV_VOL_INV_4PI     = 0.07957747154594767;

float vvVolSliceToViewZ(float sliceNorm) {
    float t = (exp(VV_VOL_EXP_K * sliceNorm) - 1.0) * VV_VOL_EXP_INV;
    return mix(VV_VOL_NEAR, VV_VOL_FAR, t);
}

float vvVolViewZToSlice(float viewZ) {
    float t = clamp((viewZ - VV_VOL_NEAR) / (VV_VOL_FAR - VV_VOL_NEAR), 0.0, 1.0);
    return log2(1.0 + t * VV_VOL_EXP_M1) * (0.69314718056 / VV_VOL_EXP_K);
}

float vvHenyeyGreenstein(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    float invS = inversesqrt(denom);
    return (VV_VOL_INV_4PI * (1.0 - g2)) * (invS * invS * invS);
}

// Sample integrated 3D froxel scattering (rgb = in-scatter radiance, a = transmittance)
// viewDepth: planar view depth (-viewPos.z), the depth deferred.csh injects the froxel slices at
vec4 sampleBedrockVolumetrics(sampler3D volScatterTex, vec2 uv, float viewDepth) {
    float sliceU = vvVolViewZToSlice(viewDepth);
    // Clamp sliceU to center of first..last texel to avoid border wrap
    float halfZ = 0.5 / VV_VOL_DIM.z;
    sliceU = clamp(sliceU, halfZ, 1.0 - halfZ);
    // Cubic B-spline across the froxel x/y grid (4 trilinear fetches, Sigg & Hadwiger): trilinear alone leaves the
    // cell grid visible as kinks / diamonds in ray edges; depth stays linear
    vec2 pos = uv * VV_VOL_DIM.xy - 0.5;
    vec2 i = floor(pos);
    vec2 f = pos - i;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 g0 = w0 + w1, g1 = w2 + w3;
    vec2 minUv = 0.5 / VV_VOL_DIM.xy;
    vec2 maxUv = 1.0 - minUv;
    vec2 h0 = clamp((i - 0.5 + w1 / g0) / VV_VOL_DIM.xy, minUv, maxUv);   // texel centre of i is (i + 0.5)
    vec2 h1 = clamp((i + 1.5 + w3 / g1) / VV_VOL_DIM.xy, minUv, maxUv);
    return g0.y * (g0.x * textureLod(volScatterTex, vec3(h0.x, h0.y, sliceU), 0.0) + g1.x * textureLod(volScatterTex, vec3(h1.x, h0.y, sliceU), 0.0))
         + g1.y * (g0.x * textureLod(volScatterTex, vec3(h0.x, h1.y, sliceU), 0.0) + g1.x * textureLod(volScatterTex, vec3(h1.x, h1.y, sliceU), 0.0));
}
