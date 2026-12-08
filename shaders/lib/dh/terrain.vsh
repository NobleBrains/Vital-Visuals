// Vital Visuals — Distant Horizons LOD terrain (vertex). Iris feeds DH vertices through the compatibility inputs:
// gl_Vertex (camera-relative), gl_Color (DH block colour), gl_Normal (face normal, world axes),
// gl_MultiTexCoord1 (lightmap, vanilla encoding), dhMaterialId (DH material class).
#include "/lib/iris/taa_jitter.glsl"

out vec4 vColor;
out vec2 vLmCoord;
out vec3 vViewPos;
out vec3 vWorldN;
flat out int vMaterial;

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vColor = gl_Color;
    vLmCoord = gl_MultiTexCoord1.xy;
    vViewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    vWorldN = normalize(gl_Normal);
    vMaterial = dhMaterialId;
}
