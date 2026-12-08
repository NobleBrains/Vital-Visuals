#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"
#include "/lib/bedrock/cloud_track.glsl"

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;

out vec2 vTexCoord;
out vec4 vColor;
out vec3 vNormal;
out vec3 vViewPos;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;
    vNormal = normalize(gl_NormalMatrix * gl_Normal);
    vViewPos = viewPos.xyz;

    // Cloud drift phase for the cloud shadows: every vertex lies on a cell edge (lib/bedrock/cloud_track.glsl)
    vec3 worldN = mat3(gbufferModelViewInverse) * vNormal;
    // One writer per 256 vertices: thousands of stores to one address serialize (cost ~1 ms)
    if (worldN.y < -0.5 && (gl_VertexID & 255) < 4) {
        vec3 worldPos = cameraPosition + (gbufferModelViewInverse * viewPos).xyz;
        float phase = mod(-worldPos.x, VV_CLOUD_CELL_SIZE);
        if (phase > VV_CLOUD_CELL_SIZE - 0.02) phase -= VV_CLOUD_CELL_SIZE;   // same representation for every vertex
        vvCloudMeasure = vec4(phase, worldPos.y, 1.0, 0.0);
    }
}
