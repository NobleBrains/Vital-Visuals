// Vital Visuals — 1:1 Port of Bedrock Distance Fog
//
// Spec:
//   - bedrock_shaders/DeferredMixedResolutionSurfaceRadiance/SurfaceRadianceUpscalePass/Fragment_92c71cb2ed.glsl
//     lines 196-247 (distance fog + underground fog mix)
//   - bedrock_config/fogs/{default,hell,the_end}_fog_setting.json

#if !defined(VOXY_PATCH)
// Declared here (before the function bodies that use it): including programs must not redeclare it.
// (Voxy injects far / fogStart / fogEnd itself, voxy.json "uniforms".)
uniform float far;
#if defined(VV_DIM_END)
// Vanilla fog distances (Iris): carry Java's boss fog of the ender dragon fight
uniform float fogStart;
uniform float fogEnd;
#endif
#endif

#if defined(VV_DIM_OVERWORLD)
// Fast Overworld overload taking prebuilt BedrockSkyParams (hoisted to vertex shader)
vec3 applyBedrockDistanceFogFast(
    vec3 sceneRadiance,
    float viewDist,
    float farPlane,
    vec3 worldDir,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    float rainStrength,
    float surfaceSkyLight,
    float eyeSkyLight,
    BedrockSkyParams skyP,
    out float outFogFactor
) {
    float fogStart = mix(VV_FOG_AIR_START, VV_FOG_WEATHER_START, rainStrength) * farPlane;
    float fogEnd   = mix(VV_FOG_AIR_END,   VV_FOG_WEATHER_END,   rainStrength) * farPlane;
    float fogFactor = clamp((viewDist - fogStart) / max(fogEnd - fogStart, 1.0), 0.0, 1.0);
    outFogFactor = fogFactor;
    if (fogFactor <= 0.0) {
        return sceneRadiance;
    }

    float skyVis = clamp(max(eyeSkyLight, surfaceSkyLight), 0.0, 1.0);
    if (skyVis <= 0.0) {
        return sceneRadiance * (1.0 - fogFactor);
    }
    vec3 skyFogCol = evaluateBedrockSkyFast(worldDir, worldSunDir, worldMoonDir, skyP);
    return mix(sceneRadiance, skyFogCol * skyVis, fogFactor);
}
#endif

vec3 applyBedrockDistanceFog(
    vec3 sceneRadiance,
    float viewDist,
    float farPlane,
    vec3 worldDir,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    float brTime,
    float rainStrength,
    float thunderStrength,
    float surfaceSkyLight,
    float eyeSkyLight,
    vec3 vanillaFogColorSrgb,
    out float outFogFactor
) {
#if defined(VV_DIM_OVERWORLD)
    // Render-distance horizon fog (0.92..1.0 * far clear, 0.23..0.70 * far weather)
    float fogStart = mix(VV_FOG_AIR_START, VV_FOG_WEATHER_START, rainStrength) * farPlane;
    float fogEnd   = mix(VV_FOG_AIR_END,   VV_FOG_WEATHER_END,   rainStrength) * farPlane;
    float fogFactor = clamp((viewDist - fogStart) / max(fogEnd - fogStart, 1.0), 0.0, 1.0);
    outFogFactor = fogFactor;
    if (fogFactor <= 0.0) {
        return sceneRadiance;
    }

    float skyVis = clamp(max(eyeSkyLight, surfaceSkyLight), 0.0, 1.0);
    if (skyVis <= 0.0) {
        return sceneRadiance * (1.0 - fogFactor);
    }
    vec3 skyFogCol = evaluateBedrockSky(worldDir, worldSunDir, worldMoonDir, brTime, rainStrength, thunderStrength);
    return mix(sceneRadiance, skyFogCol * skyVis, fogFactor);

#elif defined(VV_DIM_NETHER)
    float fogFactor = clamp((viewDist - VV_FOG_NETHER_START) / max(VV_FOG_NETHER_END - VV_FOG_NETHER_START, 1.0), 0.0, 1.0);
    outFogFactor = fogFactor;
    vec3 netherFogCol = pow(max(vanillaFogColorSrgb, vec3(0.0)), vec3(2.2)) * VV_NETHER_AMBIENT;
    return mix(sceneRadiance, netherFogCol, fogFactor);

#elif defined(VV_DIM_END)
    float endFogStart = VV_FOG_END_START * farPlane;
    float endFogEnd   = VV_FOG_END_END   * farPlane;
    // Java boss fog (ender dragon fight, BossEvent createWorldFog): vanilla pulls its fog end in to about
    // 0.5 x min(render distance, 192) (measured in the End: fogStart 0, fogEnd ~97 next to the dragon, fogEnd >= the
    // render distance otherwise). Bedrock has no boss fog, but the fight should look like vanilla Java (vanilla
    // parity): when the vanilla fog ends well before the render distance, use its distances with the End fog colour.
    // A negative vanilla fogStart means water fog, which the water code handles.
    // The boss fog fades towards the mean End sky radiance (fog colour + end_sky.png starfield, see
    // deferred_lighting sky path), so fogged terrain meets the sky without a dark wall.
    vec3 endFogCol = VV_FOG_END_COLOR;
    // Compared with the vanilla render distance `far`: farPlane is the LOD distance with Voxy / DH, and the vanilla
    // fog ends at `far` there without any boss.
    if (fogStart >= 0.0 && fogEnd < 0.75 * far) {
        endFogStart = min(endFogStart, fogStart);
        endFogEnd   = min(endFogEnd, fogEnd);
        float boss = clamp((0.75 * far - fogEnd) / (0.25 * far), 0.0, 1.0);
        endFogCol += VV_END_SKY_MEAN * boss;
    }
    float fogFactor = clamp((viewDist - endFogStart) / max(endFogEnd - endFogStart, 1.0), 0.0, 1.0);
    outFogFactor = fogFactor;
    return mix(sceneRadiance, endFogCol, fogFactor);

#else
    outFogFactor = 0.0;
    return sceneRadiance;
#endif
}

vec3 applyBedrockDistanceFog(
    vec3 sceneRadiance,
    float viewDist,
    float farPlane,
    vec3 worldDir,
    vec3 worldSunDir,
    vec3 worldMoonDir,
    float brTime,
    float rainStrength,
    float thunderStrength,
    float surfaceSkyLight,
    float eyeSkyLight,
    vec3 vanillaFogColorSrgb
) {
    float unusedFogFactor;
    return applyBedrockDistanceFog(
        sceneRadiance, viewDist, farPlane, worldDir, worldSunDir, worldMoonDir,
        brTime, rainStrength, thunderStrength, surfaceSkyLight, eyeSkyLight,
        vanillaFogColorSrgb, unusedFogFactor
    );
}
