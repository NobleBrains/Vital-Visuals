#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Port of Bedrock CloudsForwardPBR (cloud lighting model)
//
// Spec: bedrock_shaders/CloudsForwardPBR/ForwardPBRTransparent/Fragment_e24bd574f0.glsl (+ Vertex_37691d2ff3)
//   lines 56-58   distance fade (|worldPos| / DistanceControl.x - 0.9), ambient = color * SkyAmbient.rgb * SkyAmbient.w
//   lines 68-325  thickness T: distance along the view ray to the cloud-layer exit (192.33 / 196.33), capped at 16
//   lines 326-551 in-scattering: Henyey-Greenstein(g) * exp(-T_light * sigma) * (1 - smoothstep(0, 16, T / 2)),
//                 T_light from the midpoint of the view segment towards the light
//   lines 553-561 two-sided wrapped diffuse: c/pi * max((+-N.L + w) / (1 + w)^2, 0), back side * (1 - smoothstep(0, 16, T))
//   lines 562-642 IBL specular: F0 0.04, roughness 1 (LUT y = 1 - 1), x CloudLightingUniforms.z
//   lines 687-708 mix into the Bedrock sky colour by the distance fade
// Uniforms (RenderDoc calib2_t00..t23, rain_noon, constant over the day):
//   CloudLightingToggles (1, 1, 1, 0), CloudLightingUniforms (16, g 0.5, IBL 5, sigma 0.0625),
//   SubsurfaceScattering... (1, wrap 0.307, 1, 0), DistanceControl.x 768 (= 3 x 256 blocks render distance;
//   cloud_configuration "cloud_render_distance_scale": 3.0), IBLParameters.z 0.5.
// Iris gaps:
//   - Bedrock's per-cell neighbour flags (a_texcoord4) are not available: the exit is taken through the cloud
//     layer's top/bottom only (= Bedrock's result when the neighbouring cells are filled), capped at 16.
//   - v_color0 = CloudColor x a_color0: Java's vertex colour is the same construction (clouds.vsh: CloudColor
//     x face colours 1.0 / 0.9 / 0.8 / 0.7; overworld cloud_color #ccffffff x day timeline, night #191926 =
//     the classic 0.1 / 0.1 / 0.15). Bedrock's CloudColor / a_color0 values could not be read yet (the captures
//     replay only on the NVIDIA GPU) — UNVERIFIED, but Bedrock's night clouds show the same darkening.
//   - Rain DistanceControl (295 in rain_noon) is not reproduced.

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/ibl.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
#include "/lib/bedrock/cloud_track.glsl"

uniform sampler2D gtexture;
uniform sampler2D vvCloudsTex;
uniform int frameCounter;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;
#include "/lib/lod/lod_depth.glsl"

in vec2 vTexCoord;
in vec4 vColor;
in vec3 vNormal;
in vec3 vViewPos;

/* RENDERTARGETS: 0,4 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outLightmap;

const float VV_CLOUD_BOTTOM      = 192.33;   // Bedrock lines 77/85 (same layer as Java's clouds)
const float VV_CLOUD_TOP         = 196.33;
const float VV_CLOUD_MAX_DIST    = 16.0;     // CloudLightingUniforms.x / tile cap
const float VV_CLOUD_HG_G        = 0.5;      // CloudLightingUniforms.y
const float VV_CLOUD_IBL_MULT    = 5.0;      // CloudLightingUniforms.z
const float VV_CLOUD_SIGMA       = 0.0625;   // CloudLightingUniforms.w
const float VV_CLOUD_WRAP        = 0.307;    // SubsurfaceScatteringContributionAndDiffuseWrapValueAndFalloffScale.y
const float VV_CLOUD_DIST_SCALE  = 3.0;      // DistanceControl.x = 3 x render distance

// Distance from height y along dir to the cloud-layer exit (Bedrock lines 74-91), capped at 16
float vvCloudLayerExit(float y, vec3 dir) {
    if (dir.y > 0.0) return min(VV_CLOUD_MAX_DIST, (VV_CLOUD_TOP - y) / dir.y);
    if (dir.y < 0.0) return min(VV_CLOUD_MAX_DIST, (VV_CLOUD_BOTTOM - y) / dir.y);
    return VV_CLOUD_MAX_DIST;
}

void main() {
    // Cloud shadow drift vote (lib/bedrock/cloud_track.glsl): one fragment per 32x32 pixels, every frame until the
    // position is locked, then every 64th frame
    if (all(equal(ivec2(gl_FragCoord.xy) & 31, ivec2(0))) && (vvCloudState.w < 1.5 || (frameCounter & 63) == 0)) {
        vec3 worldPos = cameraPosition + (gbufferModelViewInverse * vec4(vViewPos, 1.0)).xyz;
        vec3 worldN = normalize(mat3(gbufferModelViewInverse) * vNormal);
        vec3 inside = worldPos - worldN * 0.05;   // a point inside the filled cell this face belongs to
        ivec2 size = textureSize(vvCloudsTex, 0);
        int cx = int(floor((inside.x + vvCloudMeasure.x) / VV_CLOUD_CELL_SIZE));
        int cz = int(floor((inside.z + VV_CLOUD_Z_OFFSET) / VV_CLOUD_CELL_SIZE));
        int row = ((cz % size.y) + size.y) % size.y;
        atomicAdd(vvCloudVotes, 1u);
        for (int k = 0; k < 256; k++) {
            int col = (((cx + k) % size.x) + size.x) % size.x;
            if (texelFetch(vvCloudsTex, ivec2(col, row), 0).a < 0.5) atomicAdd(vvCloudMiss[k], 1u);
        }
    }

#if VV_DEBUG_VIEW == 5 || VV_DEBUG_VIEW == 6
    discard;
#endif
    // Voxy LOD terrain is not in the vanilla depth buffer: hide cloud fragments behind LOD mountains
    {
        vec3 lodPos;
        if (vvLodViewPos(gl_FragCoord.xy / vec2(viewWidth, viewHeight), 1.0, lodPos) && lodPos.z > vViewPos.z) {
            discard;
        }
    }
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < 0.01) {
        discard;
    }

    // v_color0 = clamp(CloudColor * a_color0) — used as linear albedo without pow(2.2) (vertex line 33)
    vec3 cloudCol = clamp(vColor.rgb, 0.0, 1.0);

    vec3 playerPos = mat3(gbufferModelViewInverse) * vViewPos + gbufferModelViewInverse[3].xyz;
    vec3 ray = normalize(playerPos);
    float worldY = playerPos.y + cameraPosition.y;
    vec3 Nw = normalize(mat3(gbufferModelViewInverse) * normalize(vNormal));

    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);

    // DirectionalLightSource: sun above the horizon, else moon; illuminance 0 in rain (rain_noon)
    bool useSun = vvDirectionalIsSun(brTime);
    vec3 Lw = useSun ? worldSunDir : worldMoonDir;
    vec3 lightRad = (useSun ? vvSunColor(brTime) * sunIllumOrbital
                            : vvMoonColor(brTime) * (moonIllumOrbital * vvMoonDirectionalFade(brTime)))
                  * (1.0 - rainStrength);

    // Ambient (line 58): colour * SkyAmbientLightColorIntensity
    vec3 color = cloudCol * vvSkyAmbientColor(rainStrength) * vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);

    // Thickness along the view ray (lines 68-325)
    float T = clamp(vvCloudLayerExit(worldY, ray), 0.0, VV_CLOUD_MAX_DIST);

    // In-scattering (lines 326-551)
    float yMid = worldY + ray.y * T * 0.5;
    float Tl = clamp(vvCloudLayerExit(yMid, Lw), 0.0, VV_CLOUD_MAX_DIST);
    float g = VV_CLOUD_HG_G;
    float d = (1.0 + g * g) + 2.0 * g * dot(Lw, -ray);
    float phase = (0.0795774685 * (1.0 - g * g)) / (d * sqrt(d));
    color += lightRad * phase * exp(-Tl * VV_CLOUD_SIGMA) * (1.0 - smoothstep(0.0, VV_CLOUD_MAX_DIST, T * 0.5));

    // Two-sided wrapped diffuse (lines 553-561)
    float NdL = dot(Nw, Lw);
    float wrapDen = (1.0 + VV_CLOUD_WRAP) * (1.0 + VV_CLOUD_WRAP);
    vec3 cPi = cloudCol * 0.3183098734;
    color += (cPi * max((NdL + VV_CLOUD_WRAP) / wrapDen, 0.0)
            + cPi * max((-NdL + VV_CLOUD_WRAP) / wrapDen, 0.0) * (1.0 - smoothstep(0.0, VV_CLOUD_MAX_DIST, T)))
           * lightRad;

    // IBL specular (lines 562-642): F0 0.04, roughness 1, x IBLParameters.z (0.5) x CloudLightingUniforms.z (5)
    {
        BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
        vec3 R = reflect(ray, Nw);
        R.y = max(R.y, 0.1);
        vec3 upSky = evaluateBedrockSkyFast(vec3(0.0, 1.0, 0.0), worldSunDir, worldMoonDir, skyP);
        vec3 horizSky = evaluateBedrockSkyFast(normalize(vec3(R.x, 0.15, R.z)), worldSunDir, worldMoonDir, skyP);
        vec3 roughSky = mix(upSky, horizSky, 0.5);   // stand-in for the last SkyProbe mip (SkyProbe not audited yet)
        float NdV = clamp(dot(Nw, -ray), 0.0, 1.0);
        color += roughSky * envBrdfApprox(vec3(0.04), 1.0, NdV) * (VV_IBL_INDIRECT_MULT * VV_CLOUD_IBL_MULT);
    }

    // Distance fade into the sky (lines 56, 687-708)
    float fade = clamp(length(playerPos) / (VV_CLOUD_DIST_SCALE * far) - 0.9, 0.0, 1.0);
    if (fade > 0.0) {
        vec3 skyCol = evaluateBedrockSky(ray, worldSunDir, worldMoonDir, brTime, rainStrength, thunderStrength);
        color = mix(color, skyCol, fade);
    }

    // Opaque output kept until CloudColor.w (Bedrock output alpha) is read from a capture
    outScene = vec4(max(color, vec3(0.0)), 1.0);
    // colortex4.a = 0.0 marks forward-shaded pass so deferred.fsh preserves cloud radiance
    outLightmap = vec4(0.0, 1.0, 1.0, 0.0);
}
