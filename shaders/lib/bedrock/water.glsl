#include "/lib/config.glsl"
// Vital Visuals — 1:1 Port of Bedrock WaterExtinction & DeferredWater Surface Shading
//
// Spec:
//   - bedrock_shaders/WaterExtinction/WaterExtinction/Fragment_a6e9eab1c2.glsl (line 119)
//   - bedrock_shaders/DeferredWater/WaterSurface/Fragment_30cb1a9bb8.glsl
//   - RenderDoc biome_warm_ocean_noon_biomeinfo.json:
//       waterExtinctionCoefficients = (0.309041, 0.061069, 0.041147)
//       waterAlbedoExtinction       = (0.022877, 0.254416, 0.927091, 0.112349)

#include "/lib/bedrock/ambient.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

const vec3  VV_WATER_EXTINCTION  = vec3(0.309041, 0.061069, 0.041147);
const vec3  VV_WATER_ALBEDO      = vec3(0.022877, 0.254416, 0.927091);
const float VV_WATER_SCAT_ALBEDO = 0.112349; // waterAlbedoExtinction.w from RenderDoc
const float VV_WATER_F0          = 0.02;     // IOR = 1.333 -> ((1.333-1)/(1.333+1))^2 = 0.0204

// default_fog_setting.json -> water: fog_start=0, fog_end=60.0, fog_color=#44AFF5 (linearized)
const float VV_UNDERWATER_FOG_START = 0.0;
const float VV_UNDERWATER_FOG_END   = 60.0;
const vec3  VV_UNDERWATER_FOG_COLOR = vec3(0.056128, 0.428690, 0.913099);

vec3 vvGetWaterFogColor() {
    return (vvAirPhase.w > 0.5) ? max(vvWaterFogColEnd.rgb, vec3(0.0)) : VV_UNDERWATER_FOG_COLOR;
}

float vvGetWaterFogEnd() {
    return (vvAirPhase.w > 0.5) ? max(vvWaterFogColEnd.a, 1.0) : VV_UNDERWATER_FOG_END;
}

// Per-biome subtle water scatter albedo (tints default_water toward swamp/warm_ocean/cold_ocean fog color)
vec3 vvGetWaterScatterAlbedo() {
    vec3 fogCol = vvGetWaterFogColor();
    float fogLuma = max(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
    float defLuma = dot(VV_UNDERWATER_FOG_COLOR, vec3(0.2126, 0.7152, 0.0722));
    vec3 relTint = clamp((fogCol / max(VV_UNDERWATER_FOG_COLOR, vec3(0.04))) * clamp(fogLuma / defLuma, 0.35, 1.25), vec3(0.25), vec3(1.6));
    return mix(VV_WATER_ALBEDO, clamp(VV_WATER_ALBEDO * relTint, vec3(0.005), vec3(1.0)), 0.55);
}

// water.json -> caustics: scale=0.5, power=1.0, frame_length=0.09
// textures/caustics.png: 32x2048 = 64 frames of 32x32 (at scale=0.5 -> exactly 16x16 texels/block!)
// Options (lib/config.glsl): tile size in blocks (Bedrock 2) and speed in % (Bedrock 100)
const float VV_CAUSTICS_SCALE        = 1.0 / float(VV_CAUSTICS_SIZE);
const float VV_CAUSTICS_FRAME_LENGTH = 0.09 * 100.0 / float(VV_CAUSTICS_SPEED);
const float VV_CAUSTICS_POWER        = 1.0;

// Spec: CausticsMultiplierPass/Fragment_10f5aa68ff.glsl line 63:
//   caustics = pow((tex * 2.0) * clamp(worldNormal.y, 0.0, 1.0), power) * (power + 1.0)
float evaluateBedrockCaustics(
    sampler2D causticsTex,
    vec3 worldPos,
    vec3 worldNormal,
    float time,
    float sunFade
) {
    float upMask = clamp(worldNormal.y, 0.0, 1.0);
    if (upMask <= 1e-4 || sunFade <= 1e-4) {
        return 0.0;
    }
    int frame = int(mod(floor(time / VV_CAUSTICS_FRAME_LENGTH), 64.0));
    vec2 uvTile = fract(worldPos.xz * VV_CAUSTICS_SCALE);
    // Crisp 16x16 texel-aligned sampling (32x32 frame at scale 0.5 -> exact 16x16 pixels/block)
    ivec2 texel = clamp(ivec2(floor(uvTile * 32.0)), ivec2(0), ivec2(31));
    float cTex = texelFetch(causticsTex, ivec2(texel.x, frame * 32 + texel.y), 0).r;

    // Exact Bedrock formula (line 63): pow((cTex * 2.0) * upMask, power) * (power + 1.0)
    float mult = pow((cTex * 2.0) * upMask, VV_CAUSTICS_POWER) * (VV_CAUSTICS_POWER + 1.0);
    return mult * sunFade;
}

// Underwater distance fog (camera in water), shared by deferred opaque pixels and the water underside in composite
// so both meet without a seam. Colour = Bedrock SkyAmbientLightColorIntensity underwater (RenderDoc underwater_t9000).
vec3 vvUnderwaterFogRadiance(float brTime) {
    float skyIntensity = vvSkyAmbientIntensity(vvSunIlluminance(brTime), vvMoonIlluminance(brTime));
    return vec3(0.083125, 0.49386, 0.860588) * (skyIntensity * 0.12 * VV_INV_4PI + VV_OVERWORLD_AMBIENT);
}

// water.transition_fog (default_fog_setting.json): fog pulled close on dive-in, out to fog_end over 5 s -> 30 s
float vvUnderwaterFogFactor(float dist) {
    float f = clamp(dist / max(vvGetActiveWaterFogEnd(), 0.25), 0.0, 1.0);
    return f * f * (3.0 - 2.0 * f);
}

// Underside of the water surface seen from below (DeferredWater/WaterSurface/Fragment_30cb1a9bb8.glsl, eid 12489 of
// uw_up_dusk_t12500, CameraIsUnderwater = 1):
//   lines 472-490: cosT^2 = 1 - 1.7689 (1 - cosI^2) (IOR 1.33), total internal reflection -> T = 0,
//                  else T = 0.98 - 0.98 (1 - cosT)^5;  F = 1 - T is the output alpha (scene behind kept by T)
//   line 577/603:  rgb = vol.rgb F + mix(specIBL + directSpec, fog.rgb F, fog.a) vol.a
// specIBL is faded out by IBLSkyFadeParameters at full sky light and the sun cannot light the downward side, so the
// totally reflecting part is only distance fog + volume scattering (the green glow towards the low sun).
vec3 shadeBedrockWaterUnderside(
    vec3 sceneBehind,
    float waterDist,
    vec3 worldViewDir,
    vec3 worldNormal,
    vec4 vol,
    float brTime
) {
    float cosI = abs(dot(worldNormal, worldViewDir));
    float sin2T = 1.7689 * (1.0 - cosI * cosI);
    float T = 0.0;
    if (sin2T < 1.0) {
        float m = 1.0 - sqrt(1.0 - sin2T);
        float m2 = m * m;
        T = 0.98 - 0.98 * (m2 * m2 * m);
    }
    float F = 1.0 - T;
    vec3 surface = vol.rgb + vvUnderwaterFogRadiance(brTime) * (vvUnderwaterFogFactor(waterDist) * vol.a);
    return sceneBehind * T + surface * F;
}

vec3 shadeBedrockWaterSurface(
    vec3 opaqueRadiance,
    float waterDist,
    float opaqueDist,
    vec3 waterViewPos,
    vec3 waterViewNormal,
    vec3 worldViewDir,
    vec3 worldNormal,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    float waterSkyLight,
    float waterBlockLight,
    float brTime,
    float rainStrength,
    float thunderStrength,
    vec3 ssrColor,
    float ssrConfidence,
    float waterShadow
) {
    float thickness = max(opaqueDist - waterDist, 0.0);

    // 1. Spectral absorption transmittance (WaterExtinction line 119: [0.309, 0.061, 0.041])
    vec3 transmittance = exp(-VV_WATER_EXTINCTION * thickness);

    // 2. Water volume single-scattering (matches underwater 3D Froxel PopulateVolume seamlessly:
    //    WaterAlbedoExtinction = [0.022877, 0.254416, 0.927091, 0.112349], phase 1/(4*pi))
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    float sunIllumDirect   = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllumDirect  = moonIllumOrbital * (1.0 - rainStrength);
    vec3 sunCol  = vvSunColor(brTime);
    vec3 moonCol = vvMoonColor(brTime);

    vec3 skyTint = vec3(0.083125, 0.49386, 0.860588);
    float skyIntensity = VV_SKY_INDIRECT_MULT * (sunIllumOrbital + moonIllumOrbital);
    float sky2 = waterSkyLight * waterSkyLight;
    float sky5 = sky2 * sky2 * waterSkyLight;

    vec3 blockAmbient = bedrockBlockAmbient(waterBlockLight);
    // Bedrock PopulateVolume scales water volume sky ambient linearly (not sky^5), so shaded cave-mouth water
    // stays rich deep ocean blue instead of dropping abruptly to pitch black while sealed caves (sky=0) stay dark
    float volSkyLinear = mix(0.25, 1.0, waterSkyLight) * smoothstep(0.0, 0.12, waterSkyLight);
    vec3 skyAmbient   = skyTint * (skyIntensity * volSkyLinear);

    // Forward-scattered direct sunlight (exact Bedrock Henyey-Greenstein g = 0.6!) + isotropic sky ambient (1/(4*pi))
    float sunUp  = max(worldSunDir.y, 0.0);
    float moonUp = max(worldMoonDir.y, 0.0);
    float hgG = 0.6;
    float hgG2 = hgG * hgG;
    float sunDenom  = max(1.0 + hgG2 - 2.0 * hgG * dot(worldViewDir, worldSunDir), 1e-4);
    float moonDenom = max(1.0 + hgG2 - 2.0 * hgG * dot(worldViewDir, worldMoonDir), 1e-4);
    float sunPhase  = (VV_INV_4PI * (1.0 - hgG2)) / (sunDenom  * sqrt(sunDenom));
    float moonPhase = (VV_INV_4PI * (1.0 - hgG2)) / (moonDenom * sqrt(moonDenom));
    vec3 directVolumeLight = (sunCol * sunIllumDirect * sunUp * sunPhase + moonCol * moonIllumDirect * moonUp * moonPhase) * sky5;
    vec3 ambientVolumeLight = max(blockAmbient + skyAmbient, vec3(VV_OVERWORLD_AMBIENT)) * VV_INV_4PI;
    vec3 scatterLight = directVolumeLight + ambientVolumeLight;

    float volTrans = exp(-VV_WATER_SCAT_ALBEDO * thickness);
    vec3 inScatter = VV_WATER_ALBEDO * (1.0 - volTrans) * scatterLight;
    vec3 refracted = opaqueRadiance * transmittance + inScatter;

    // 3. Fresnel reflection (F0 = 0.02, Schlick)
    float NdV = clamp(dot(worldNormal, -worldViewDir), 0.0, 1.0);
    float om = 1.0 - NdV;
    float om2 = om * om;
    float fresnel = VV_WATER_F0 + (1.0 - VV_WATER_F0) * (om2 * om2 * om);

    // Sky reflection fallback (fades out below skyLight 12/15 so cave water never reflects bright sky)
    float skyFade = smoothstep(VV_IBL_FADE_END, VV_IBL_FADE_START, waterSkyLight);
    vec3 R = reflect(worldViewDir, worldNormal);
    R.y = max(R.y, 0.05);
    vec3 skyRefl = evaluateBedrockSky(normalize(R), worldSunDir, worldMoonDir, brTime, rainStrength, thunderStrength)
                 * skyFade;

    // Blend SSR (terrain/trees/icebergs) over sky reflection
    vec3 reflection = mix(skyRefl, ssrColor, clamp(ssrConfidence, 0.0, 1.0));

    // 4. Direct sun/moon GGX specular sparkle on water waves
    vec3 directSpec = vec3(0.0);
    if (waterSkyLight > 1e-4) {
        bool useSun = vvDirectionalIsSun(brTime);
        vec3 L_world = useSun ? worldSunDir : worldMoonDir;
        vec3 lightRad = useSun ? (sunCol * sunIllumDirect) : (moonCol * moonIllumDirect * vvMoonDirectionalFade(brTime));
        float NdL = max(dot(worldNormal, L_world), 0.0);
        if (NdL > 0.0) {
            BedrockBrdfResult specBrdf = evaluateBedrockDirectBrdf(
                worldNormal, -worldViewDir, L_world,
                vec3(0.02), 0.0, 0.06, 0.0, waterShadow, lightRad
            );
            directSpec = specBrdf.specular;
        }
    }

    return mix(refracted, reflection, fresnel) + directSpec;
}
