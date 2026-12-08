// Vital Visuals — Bedrock Sky-Ambient Light Curve
//
// Spec:
//   - bedrock_shaders/DeferredMixedResolutionLightingPrepass/DiscreteIndirectCombinedLightingPass/Fragment_46030cc690.glsl
//   - bedrock_shaders/DeferredWater/WaterSurface/Fragment_30cb1a9bb8.glsl (line 579)
//   - bedrock_shaders/WeatherForwardPBR/*/Fragment_*.glsl (line 131)
//       SkyAmbientLightColorIntensity.xyz * mix(sky^5, sky^3, CameraLightIntensity.y) * SkyAmbient.w
//   - RenderDoc water_noon eid 38431 (tools/rd_dump_uniforms.py): CameraLightIntensity = (0, 0.9375, 0, 0)
//
// CameraLightIntensity.y = 0.9375 = 15/16 with the camera at sky light 15. Interpreted as the camera's
// sky light level / 16, i.e. eyeBrightness.y (level * 16, 0..240) / 256. Verified only for the
// camera-in-full-sky case (water_noon); a camera-in-cave capture is needed to confirm the mapping.
// Declares `uniform ivec2 eyeBrightnessSmooth;` itself — including programs must not redeclare it.

#ifndef VV_AMBIENT_GLSL
#define VV_AMBIENT_GLSL

uniform ivec2 eyeBrightnessSmooth;

#define VV_CAMERA_SKY_LIGHT clamp(float(eyeBrightnessSmooth.y) / 256.0, 0.0, 1.0)

float bedrockSkyAmbientCurve(float skyLight, float cameraSkyLight) {
    float sky2 = skyLight * skyLight;
    float sky3 = sky2 * skyLight;
    return mix(sky3 * sky2, sky3, cameraSkyLight);
}

#endif
