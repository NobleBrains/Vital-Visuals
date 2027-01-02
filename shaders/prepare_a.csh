#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — resolves the vanilla cloud drift for the cloud shadows (lib/bedrock/cloud_track.glsl)

layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#define VV_CLOUD_TRACK_WRITE
#include "/lib/bedrock/cloud_track.glsl"

uniform sampler2D vvCloudsTex;
uniform float frameTime;

void main() {
    uint i = gl_LocalInvocationID.x;
    if (i == 0u) {
        vec4 st = vvCloudState;
        float period = float(textureSize(vvCloudsTex, 0).x) * VV_CLOUD_CELL_SIZE;
        if (st.w < 0.5 || isnan(st.x) || isinf(st.x)) st = vec4(0.0, VV_CLOUD_DEFAULT_BOTTOM, period, 0.0);
        if (vvCloudMeasure.z > 0.5) {
            // Follow the measured phase (the clouds move 0.03 blocks per tick, far less than half a cell per frame)
            float phase = vvCloudMeasure.x;
            if (st.w < 0.5) {
                st.x = phase;
            } else {
                float d = phase - mod(st.x, VV_CLOUD_CELL_SIZE);
                d -= VV_CLOUD_CELL_SIZE * floor(d / VV_CLOUD_CELL_SIZE + 0.5);
                st.x += d;
            }
            st.y = vvCloudMeasure.y;
            st.w = max(st.w, 1.0);
            // Whole cells: the candidate without misses, if the others are clearly worse
            uint votes = vvCloudVotes;
            if (votes >= 12u) {
                uint best = 0xffffffffu, second = 0xffffffffu, bestK = 0u;
                uint maxK = uint(min(textureSize(vvCloudsTex, 0).x, 256));
                for (uint k = 0u; k < maxK; k++) {
                    uint m = vvCloudMiss[k];
                    if (m < best) { second = best; best = m; bestK = k; }
                    else if (m < second) second = m;
                }
                if (best * 16u <= votes && second >= best + max(3u, votes / 6u)) {
                    st.x = phase + VV_CLOUD_CELL_SIZE * float(bestK);
                    st.w = 2.0;
                }
            }
        } else if (st.w > 0.5) {
            // Clouds not drawn (off, or another dimension): continue at the tick rate
            st.x += clamp(frameTime, 0.0, 0.5) * 20.0 * VV_CLOUD_BLOCKS_PER_TICK;
        }
        st.x -= period * floor(st.x / period);
        st.z = period;
        vvCloudState = st;
        vvCloudMeasure.z = 0.0;
        vvCloudVotes = 0u;
    }
    memoryBarrierBuffer();
    barrier();
    vvCloudMiss[i] = 0u;
}
