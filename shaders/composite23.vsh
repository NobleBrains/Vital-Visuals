#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/bedrock/taa.glsl"

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

out vec2 vTexCoord;
flat out mat4 vReprojectMat;
flat out mat4 vSkyReprojectMat;
flat out mat4 vViewToPrevClip;
flat out vec4 vJitterInvSize;   // (jitterUv.x, jitterUv.y, 1/viewWidth, 1/viewHeight)
flat out vec3 vJitterPxAlpha;   // (jitterPx.x, jitterPx.y, baseAlpha)

void main() {
    gl_Position = ftransform();
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;

    vec2 viewSize = vec2(viewWidth, viewHeight);
    vec2 invSize = 1.0 / viewSize;
    vec2 jitterPx = vvTaaJitterPixels(frameCounter);
    vec2 jitterUv = jitterPx * invSize;
    vec2 d = -jitterPx - round(-jitterPx);
    float baseAlpha = clamp(1.0 - dot(d, d), 0.05, 1.0);

    mat4 camDeltaMat = mat4(
        vec4(1.0, 0.0, 0.0, 0.0),
        vec4(0.0, 1.0, 0.0, 0.0),
        vec4(0.0, 0.0, 1.0, 0.0),
        vec4(cameraPosition - previousCameraPosition, 1.0)
    );
    vReprojectMat = gbufferPreviousProjection * gbufferPreviousModelView * camDeltaMat
                  * gbufferModelViewInverse * gbufferProjectionInverse;
    vSkyReprojectMat = gbufferPreviousProjection
                     * mat4(mat3(gbufferPreviousModelView) * mat3(gbufferModelViewInverse))
                     * gbufferProjectionInverse;
    vViewToPrevClip = gbufferPreviousProjection * gbufferPreviousModelView * camDeltaMat
                    * gbufferModelViewInverse;
    vJitterInvSize = vec4(jitterUv, invSize);
    vJitterPxAlpha = vec3(jitterPx, baseAlpha);
}
