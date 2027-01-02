#include "/lib/config.glsl"
// Vital Visuals — 1:1 Port of Bedrock Rayleigh + Mie Atmospheric Sky Scattering
//
// Spec:
//   - bedrock_shaders/DeferredMixedResolutionSurfaceRadiance/SurfaceRadianceUpscalePass/Fragment_92c71cb2ed.glsl
//     lines 212-221 (Rayleigh phase 3/(16*pi)*(1+cos^2), Henyey-Greenstein Mie g=0.9)
//   - bedrock_config/atmospherics/atmospherics.json
//   - bedrock_config/renderer/atmospheric_weather.json

#include "/lib/bedrock/biome_medium.glsl"

const float VV_INV_4PI = 0.07957747155;

struct BedrockSkyParams {
    vec3  sunCol;
    vec3  moonCol;
    float sunIll;
    float moonIll;
    vec3  zenith;
    vec3  horizon;
    float fogMin;
    float fogStart;
    float fogMieStart;
    float fogMax;
    float rayleighStr;
    float sunMieStr;
    float moonMieStr;
    float glareShape;
};

BedrockSkyParams buildBedrockSkyParams(float brTime, float rainStrength, float thunderStrength) {
    BedrockSkyParams p;
    // Per-biome Bedrock atmospherics/lighting (SSBO from prepare.csh; default curves before the first update)
    p.sunCol   = vvSunColor(brTime);
    p.moonCol  = vvMoonColor(brTime);
    p.sunIll   = vvSunIlluminance(brTime);
    p.moonIll  = vvMoonIlluminance(brTime);

    p.zenith  = vvSkyZenithColor(brTime);
    p.horizon = vvSkyHorizonColor(brTime);

    // Weather overcast blend (atmospheric_weather.json)
    if (rainStrength > 0.0) {
        vec3 weatherCol = mix(VV_RAIN_SKY_COLOR, VV_THUNDER_SKY_COLOR, thunderStrength * VV_THUNDER_SKY_CONTRIB);
        p.zenith  = mix(p.zenith,  weatherCol, rainStrength);
        p.horizon = mix(p.horizon, weatherCol, rainStrength);
    }

    bool biomeSky = vvBiomeSkyValid();
    p.fogMin      = biomeSky ? vvSkyBlendStops.x : bedrockHorizonMin(brTime);
    p.fogStart    = biomeSky ? vvSkyBlendStops.y : bedrockHorizonStart(brTime);
    p.fogMieStart = biomeSky ? vvSkyBlendStops.z : bedrockHorizonMieStart(brTime);
    p.fogMax      = biomeSky ? vvSkyBlendStops.w : bedrockHorizonMax(brTime);

    p.rayleighStr = (biomeSky ? vvSkyZenithRay.w  : bedrockRayleighStrength(brTime)) * (float(VV_SKY_BLUE) / 100.0);
    p.sunMieStr   = (biomeSky ? vvSkyHorizonMie.w : bedrockSunMieStrength(brTime)) * (1.0 - rainStrength);
    p.moonMieStr  = (biomeSky ? vvSkyMisc.x       : bedrockMoonMieStrength(brTime)) * (1.0 - rainStrength);
    p.glareShape  = biomeSky ? vvSkyMisc.y       : bedrockSunGlareShape(brTime);
    return p;
}

vec3 evaluateBedrockSkyFast(
    vec3 worldDir,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    BedrockSkyParams p
) {
    // Horizon blend curves (Fragment_92c71cb2ed.glsl lines 212, 216)
    float mieBlend = 1.0 - smoothstep(p.fogMin - p.fogMax, p.fogMieStart - p.fogMax, worldDir.y);
    float rayBlend = 1.0 - smoothstep(p.fogMin - p.fogMax, p.fogStart, worldDir.y);
    float mieBlend3 = mieBlend * mieBlend * mieBlend;
    float rayBlend3 = rayBlend * rayBlend * rayBlend;

    float cosSun  = dot(worldDir, worldSunDir);
    float cosMoon = dot(worldDir, worldMoonDir);

    // Rayleigh scattering (line 221)
    vec3 rayColor = mix(p.zenith, p.horizon, rayBlend3);
    float rayPhase = p.sunIll * (0.75 * (cosSun * cosSun + 1.0))
                   + p.moonIll * (0.75 * (cosMoon * cosMoon + 1.0));
    vec3 rayleigh = rayColor * (p.rayleighStr * VV_INV_4PI * rayPhase);

    // Mie forward glare, Henyey-Greenstein g = 0.9 (lines 217-221)
    // Skip Mie pow/inversesqrt work entirely when mieBlend <= 0 or the celestial body is inactive/behind
    vec3 mie = vec3(0.0);
    if (mieBlend > 0.0) {
        vec3 mieSum = vec3(0.0);
        if (p.sunMieStr > 1e-5 && p.sunIll > 0.0 && cosSun > 0.0) {
            float sunGlare = clamp(pow(cosSun, p.glareShape), 0.0, 1.0);
            float sunDenom = max(1.81 - sunGlare * 1.8, 1e-4);
            float invS = inversesqrt(sunDenom);
            mieSum += p.sunCol * (p.sunIll * p.sunMieStr * sunGlare * (0.0361 * invS * invS * invS));
        }
        if (p.moonMieStr > 1e-5 && p.moonIll > 0.0 && cosMoon > 0.0) {
            float moonGlare = clamp(pow(cosMoon, p.glareShape), 0.0, 1.0);
            float moonDenom = max(1.81 - moonGlare * 1.8, 1e-4);
            float invM = inversesqrt(moonDenom);
            mieSum += p.moonCol * (p.moonIll * p.moonMieStr * moonGlare * (0.0361 * invM * invM * invM));
        }
        mie = p.horizon * (mieBlend3 * VV_INV_4PI) * mieSum;
    }

    return max(rayleigh + mie, vec3(0.0));
}

vec3 evaluateBedrockSky(
    vec3 worldDir,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    float brTime,
    float rainStrength,
    float thunderStrength
) {
    BedrockSkyParams p = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    return evaluateBedrockSkyFast(worldDir, worldSunDir, worldMoonDir, p);
}
