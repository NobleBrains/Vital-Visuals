// Vital Visuals — 1:1 Port of Bedrock 3D Froxel VolumeScattering
//
// Spec:
//   - bedrock_shaders/PopulateVolume/Populate/Compute_0e55361420.glsl
//   - bedrock_shaders/VolumeScattering/Scattering/Compute_b283e77cb3.glsl
//   - bedrock_config/fogs/beach_fog_setting.json & cold_taiga_fog_setting.json:
//       per-biome air medium -> lib/data/bedrock_biome_volumetrics.glsl, zero_density_height = 320.0
//   - RenderDoc calib2_t00_uniforms.json: VolumeNearFar = [0.025, 250.0]

const ivec3 VV_VOL_DIM_I    = ivec3(128, 72, 64);
const vec3  VV_VOL_DIM      = vec3(128.0, 72.0, 64.0);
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
    return log(1.0 + t * VV_VOL_EXP_M1) / VV_VOL_EXP_K;
}

float vvHenyeyGreenstein(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    return (VV_VOL_INV_4PI * (1.0 - g2)) / (denom * sqrt(denom));
}

// Sample integrated 3D froxel scattering (rgb = in-scatter radiance, a = transmittance)
// viewDepth: planar view depth (-viewPos.z), the depth deferred.csh injects the froxel slices at
vec4 sampleBedrockVolumetrics(sampler3D volScatterTex, vec2 uv, float viewDepth) {
    float sliceU = vvVolViewZToSlice(viewDepth);
    // Clamp sliceU to center of first..last texel to avoid border wrap
    float halfZ = 0.5 / VV_VOL_DIM.z;
    sliceU = clamp(sliceU, halfZ, 1.0 - halfZ);
    return texture(volScatterTex, vec3(uv, sliceU));
}
