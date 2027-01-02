// Vital Visuals — Java status fog (blindness, darkness, eye in lava / powder snow)
//
// Not part of the Bedrock spec: Bedrock's own fog (lib/bedrock/fog.glsl) replaces Java's, which would drop the
// gameplay fogs Java draws with it. Iris hands over vanilla's environmental fog (fogStart / fogEnd / fogColor),
// which already carries these effects; it is applied on top of the finished scene only while one of them is active.
// Requires reconstructViewPos() and the uniforms isEyeInWater / fogColor / depthtex0 of the including program.

#ifndef VV_STATUS_FOG_GLSL
#define VV_STATUS_FOG_GLSL

uniform float blindness;
uniform float darknessFactor;
#if !defined(VV_DIM_END)   // lib/bedrock/fog.glsl declares them in the End
uniform float fogStart;
uniform float fogEnd;
#endif

// Lava and powder snow fog are self-lit in vanilla: a fixed radiance lets auto exposure settle on them
const float VV_STATUS_FOG_RADIANCE = 1.0;

vec3 vvApplyStatusFog(vec3 scene, vec2 uv) {
    float dark = max(blindness, darknessFactor);
    bool inMedium = isEyeInWater >= 2;   // 2 = lava, 3 = powder snow
    if (!inMedium && dark <= 0.0) return scene;

    float depth = texture(depthtex0, uv).r;
    float dist = 1e6;
    if (depth < 1.0) {
        dist = length(reconstructViewPos(uv, depth));
#ifdef VV_LOD
    } else {
        vec3 lodVp;
        if (vvLodViewPos(uv, depth, lodVp)) {
            dist = length(lodVp);
        }
#endif
    }
    float f = clamp((dist - fogStart) / max(fogEnd - fogStart, 1e-3), 0.0, 1.0);
    if (!inMedium) {
        f *= clamp(dark, 0.0, 1.0);
    }

    vec3 col = inMedium ? pow(max(fogColor, vec3(0.0)), vec3(2.2)) * VV_STATUS_FOG_RADIANCE : vec3(0.0);
    col *= 1.0 - dark;
    return mix(scene, col, f);
}

#endif
