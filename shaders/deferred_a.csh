#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — 1:1 Port of Bedrock VolumeScattering Front-to-Back Raymarch
// Spec: bedrock_shaders/VolumeScattering/Scattering/Compute_b283e77cb3.glsl

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(16, 9, 1); // 128 x 72 columns, marching 64 Z slices

#include "/lib/bedrock/volumetrics.glsl"

layout(rgba16f) uniform readonly  image3D vvVolInject;
layout(rgba16f) uniform writeonly image3D vvVolScatter;

void main() {
    int x = int(gl_GlobalInvocationID.x);
    int y = int(gl_GlobalInvocationID.y);
    if (x >= VV_VOL_DIM_I.x || y >= VV_VOL_DIM_I.y) {
        return;
    }

    // Exact Bedrock VolumeScattering/Scattering/Compute_b283e77cb3.glsl lines 21-48
    float tPrev = (exp(-2.0 / VV_VOL_DIM.z) - 1.0) * VV_VOL_EXP_INV;
    float zPrev = mix(VV_VOL_NEAR, VV_VOL_FAR, tPrev);
    vec4 accum = vec4(0.0, 0.0, 0.0, 1.0); // rgb = in-scattered radiance, a = transmittance

    for (int z = 0; z < VV_VOL_DIM_I.z; z++) {
        float tCur = (exp(VV_VOL_EXP_K * ((float(z) + 0.5) / VV_VOL_DIM.z)) - 1.0) * VV_VOL_EXP_INV;
        float zCur = mix(VV_VOL_NEAR, VV_VOL_FAR, tCur);
        float stepLen = max(zCur - zPrev, 0.0);

        vec4 cell = imageLoad(vvVolInject, ivec3(x, y, z));
        float ext = max(cell.w, 0.0);
        float trans = exp(-ext * stepLen);
        float integ = (ext > 1e-6) ? ((1.0 - trans) / ext) : stepLen;

        accum.rgb += cell.rgb * (accum.a * integ);
        accum.a   *= trans;

        imageStore(vvVolScatter, ivec3(x, y, z), accum);
        zPrev = zCur;
    }
}
