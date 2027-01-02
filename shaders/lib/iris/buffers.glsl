// Vital Visuals — Iris Buffer Format Declarations
// colortex13 (RGBA8): world-space geometric (vertex) normal * 0.5 + 0.5, A = 1.0 where written.
//   Written by opaque G-buffer programs; read by deferred (shadow quantization) and composite (caustics).
// colortex3 (RGBA8): MERS for deferred (G = sqrt(emissive) for 8-bit precision at small values); after it, at vanilla water pixels the water distance (lib/bedrock/water_dist.glsl).
// colortex5/6 (R11G11B10F, bloom pyramid in composite10+): before that, translucents in front of the nearest vanilla
//   water (gbuffers_water): colortex5 premultiplied colour, colortex6.r coverage; read by composite1.fsh.
// colortex7/8 (R11G11B10F, bloom pyramid in composite10+): before that, the half-resolution water SSR of composite.fsh
//   (colortex7 colour x mask, colortex8.r mask), read by composite1.fsh.
// colortex14 (RGBA16F): until composite22 the overlay of rain/snow and particles, premultiplied, laid over the
//   finished scene by composite1.fsh. From
//   composite22 on: HDR final colour after Local Exposure + Bloom, TAA input (or final.fsh input without TAA).
// colortex15 (RGBA16F): persistent TAA history / resolved HDR (composite23), read by final.fsh. A = history valid.
// Iris/OptiFine reads `const int colortexNFormat = ...;` from shader source (not shaders.properties).

/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA8;
const int colortex2Format = RGB10_A2;
const int colortex3Format = RGBA8;
const int colortex4Format = RGBA8;
const int colortex5Format = R11F_G11F_B10F;
const int colortex6Format = R11F_G11F_B10F;
const int colortex7Format = R11F_G11F_B10F;
const int colortex8Format = R11F_G11F_B10F;
const int colortex9Format = R11F_G11F_B10F;
const int colortex10Format = R11F_G11F_B10F;
const int colortex11Format = R11F_G11F_B10F;
const int colortex12Format = R11F_G11F_B10F;
const int colortex13Format = RGBA8;
const int colortex14Format = RGBA16F;
const int colortex15Format = RGBA16F;
const bool colortex15Clear = false;
const vec4 colortex15ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
// colortex0 is cleared to black instead of Iris' default (the vanilla fog colour). Vanilla's sky disc is a fan of
// 8 triangles with edges every 45 degrees; pixels on those edges can stay uncovered, kept the fog colour and
// deferred added it to the sky as "celestial" light (1 px vertical line when looking N/NE/E/... at night).
const vec4 colortex0ClearColor = vec4(0.0, 0.0, 0.0, 1.0);
const vec4 colortex13ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
// colortex14 also carries rain/snow (gbuffers_weather -> composite) before composite22 reuses it
const vec4 colortex14ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const vec4 colortex5ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const vec4 colortex6ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex1Clear = false;
const bool colortex2Clear = false;
const bool colortex3Clear = false;
const bool colortex7Clear = false;
const bool colortex8Clear = false;
const bool colortex9Clear = false;
const bool colortex10Clear = false;
const bool colortex11Clear = false;
const bool colortex12Clear = false;
const bool shadowtex0Nearest = true;
*/
