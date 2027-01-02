// Vital Visuals — position of the vanilla clouds, measured from their geometry (persistent SSBO 4)
//
// Vanilla 26.3 CloudRenderer.prepare: texel column = floor((x + O) / 12), row = floor((z + 3.96) / 12), with the
// drift O = (gameTime % (width * 400) + partialTick) * 0.03 blocks. Iris has no gameTime uniform (frameTimeCounter
// is real time since launch), so the cloud shadows measure O from the clouds themselves:
//   - gbuffers_clouds.vsh: every cloud vertex lies on a cell edge (x + O = 12 n), its x gives O mod 12 (the phase);
//     bottom faces give the cloud base height
//   - gbuffers_clouds.fsh: a sparse grid of cloud fragments votes for the whole-cell part K of O (O = phase + 12 K):
//     for each of the 256 candidates it counts the fragments whose cell is empty in clouds.png
//   - prepare_a.csh: follows the phase from frame to frame, locks K to the candidate without misses
//   - shadows.glsl: projects the clouds texture with O

#ifndef VV_CLOUD_TRACK_GLSL
#define VV_CLOUD_TRACK_GLSL

const float VV_CLOUD_CELL_SIZE  = 12.0;
const float VV_CLOUD_Z_OFFSET   = 3.96;
const float VV_CLOUD_BLOCKS_PER_TICK = 0.03;
const float VV_CLOUD_DEFAULT_BOTTOM  = 192.33;   // overworld cloud_height
const float VV_CLOUD_THICKNESS  = 4.0;

#ifdef VV_CLOUD_TRACK_WRITE
#define VV_CLOUD_TRACK_QUAL coherent
#else
#define VV_CLOUD_TRACK_QUAL readonly
#endif
layout(std430, binding = 4) VV_CLOUD_TRACK_QUAL buffer VitalCloudTrack {
    vec4 vvCloudState;     // x = drift O in blocks [0, period), y = cloud base Y, z = period, w = 0 unknown / 1 phase known / 2 locked
    vec4 vvCloudMeasure;   // x = phase (O mod 12) from the vertices, y = base Y, z = 1 if written since the last resolve
    vec4 vvCloudColor;     // rgb = vanilla vertex colour of the cloud bottom faces (darkens at night / in rain), a = 1 once written
    uint vvCloudVotes;     // sampled cloud fragments of the last frame
    uint vvCloudMiss[256]; // per candidate K: sampled fragments whose cell would be empty
};

#endif
