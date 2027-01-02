#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — 1:1 Port of Bedrock VolumeScattering Front-to-Back Raymarch
// Spec: bedrock_shaders/VolumeScattering/Scattering/Compute_b283e77cb3.glsl

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#include "/lib/config.glsl"
#if VV_VOL_RES == 1
const ivec3 workGroups = ivec3(32, 18, 1); // 256 x 144 columns, marching 64 Z slices
#else
const ivec3 workGroups = ivec3(16, 9, 1);  // 128 x 72 columns, marching 64 Z slices
#endif

#include "/lib/bedrock/volumetrics.glsl"

layout(rgba16f) uniform readonly  image3D vvVolInject;
layout(rgba16f) uniform writeonly image3D vvVolScatter;

shared float sStepLen[64];

void main() {
    uint lid = gl_LocalInvocationIndex;
    float tPrev0 = (exp(VV_VOL_EXP_K * ((float(lid) - 0.5) / VV_VOL_DIM.z)) - 1.0) * VV_VOL_EXP_INV;
    float tCur0  = (exp(VV_VOL_EXP_K * ((float(lid) + 0.5) / VV_VOL_DIM.z)) - 1.0) * VV_VOL_EXP_INV;
    // Match exact slice-0 tPrev = (exp(-2.0 / 64.0) - 1.0) * VV_VOL_EXP_INV because VV_VOL_EXP_K == 4.0 and -0.5 * 4 = -2.0
    sStepLen[lid] = max(mix(VV_VOL_NEAR, VV_VOL_FAR, tCur0) - mix(VV_VOL_NEAR, VV_VOL_FAR, tPrev0), 0.0);
    memoryBarrierShared();
    barrier();

    int x = int(gl_GlobalInvocationID.x);
    int y = int(gl_GlobalInvocationID.y);
    if (x >= VV_VOL_DIM_I.x || y >= VV_VOL_DIM_I.y) {
        return;
    }

    vec4 accum = vec4(0.0, 0.0, 0.0, 1.0); // rgb = in-scattered radiance, a = transmittance

    for (int z = 0; z < VV_VOL_DIM_I.z; z++) {
        float stepLen = sStepLen[z];
        vec4 cell = imageLoad(vvVolInject, ivec3(x, y, z));
        float ext = max(cell.w, 0.0);
        if (ext > 1e-6) {
            float trans = exp(-ext * stepLen);
            float integ = (1.0 - trans) / ext;
            accum.rgb += cell.rgb * (accum.a * integ);
            accum.a   *= trans;
        } else if (ext > 0.0) {
            accum.rgb += cell.rgb * (accum.a * stepLen);
        }

        imageStore(vvVolScatter, ivec3(x, y, z), accum);
    }
}
