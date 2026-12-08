// Vital Visuals — vanilla water surface distance in colortex3 (RGBA8, free after deferred)
// gbuffers_water writes it for water fragments; composite1.fsh reads it to place the water surface even where glass
// in front of the water took over depthtex0. 16 bit in .rg over 0..1024 blocks (1/64 block steps).

#ifndef VV_WATER_DIST_GLSL
#define VV_WATER_DIST_GLSL

const float VV_WATER_DIST_RANGE = 1024.0;

vec2 vvEncodeWaterDist(float dist) {
    float v = floor(clamp(dist / VV_WATER_DIST_RANGE, 0.0, 1.0) * 65535.0 + 0.5);
    float hi = floor(v / 256.0);
    return vec2(hi, v - hi * 256.0) / 255.0;
}

float vvDecodeWaterDist(vec2 enc) {
    vec2 b = floor(enc * 255.0 + 0.5);
    return (b.x * 256.0 + b.y) / 65535.0 * VV_WATER_DIST_RANGE;
}

#endif
