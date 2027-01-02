// Vital Visuals — LOD depth for Voxy and Distant Horizons (VV_FOG_FAR needs `uniform float far;`, declared by lib/bedrock/fog.glsl or the program)
//
// Both LOD mods keep their terrain out of the vanilla depth buffers. Where the vanilla depth is empty (1.0), the LOD
// depth (standard 0..1, the LOD mod's own projection) tells whether LOD terrain is there:
//   Voxy (VOXY, voxy.json excludeLodsFromVanillaDepth): vxDepthTexOpaque / vxDepthTexTrans, vxProj / vxProjInv
//   Distant Horizons (DISTANT_HORIZONS, Iris):          dhDepthTex1 (opaque) / dhDepthTex0 (with water),
//                                                        dhProjection / dhProjectionInverse
// VV_LOD is defined when one of them is active (Voxy wins if both are).

#ifndef VV_LOD_DEPTH_GLSL
#define VV_LOD_DEPTH_GLSL

#if defined(VOXY)
#define VV_LOD
uniform sampler2D vxDepthTexOpaque;
uniform sampler2D vxDepthTexTrans;
uniform mat4 vxProj;
uniform mat4 vxProjInv;
uniform int vxRenderDistance;
#define VV_LOD_OPAQUE_DEPTH vxDepthTexOpaque
#define VV_LOD_TRANS_DEPTH  vxDepthTexTrans
#define VV_LOD_PROJ         vxProj
#define VV_LOD_PROJ_INV     vxProjInv
// Bedrock's render-distance fog (0.92..1.0 x far) moves to the end of the LOD distance
#define VV_FOG_FAR max(far, float(vxRenderDistance) * 16.0)
#elif defined(DISTANT_HORIZONS)
#define VV_LOD
uniform sampler2D dhDepthTex0;
uniform sampler2D dhDepthTex1;
uniform mat4 dhProjection;
uniform mat4 dhProjectionInverse;
uniform int dhRenderDistance;   // blocks
#define VV_LOD_OPAQUE_DEPTH dhDepthTex1
#define VV_LOD_TRANS_DEPTH  dhDepthTex0
#define VV_LOD_PROJ         dhProjection
#define VV_LOD_PROJ_INV     dhProjectionInverse
#define VV_FOG_FAR max(far, float(dhRenderDistance))
#else
#define VV_FOG_FAR far
#endif

// True (and the view position of the LOD translucent surface) where an LOD translucent lies in front of the LOD
// opaque depth and the vanilla depth is empty. Water vs. glass is decided by the colortex4 water flag.
bool vvLodTransViewPos(vec2 uv, float vanillaDepth, out vec3 viewPos) {
    viewPos = vec3(0.0);
#ifdef VV_LOD
    if (vanillaDepth >= 0.999999) {
        float dt = texture(VV_LOD_TRANS_DEPTH, uv).r;
        if (dt < 0.999999 && dt < texture(VV_LOD_OPAQUE_DEPTH, uv).r) {
            vec4 v = VV_LOD_PROJ_INV * vec4(vec3(uv, dt) * 2.0 - 1.0, 1.0);
            viewPos = v.xyz / v.w;
            return true;
        }
    }
#endif
    return false;
}

// Voxy's LOD water mesh has thin cracks between LOD nodes (1-2 px dashed lines showing the river bed). A pixel with
// LOD water within 2 px above AND below it is treated as water: returns the nearer water texel (uv for its G-buffer
// data) and its view position.
bool vvLodWaterCrackFill(vec2 uv, out vec3 viewPos, out vec2 srcUv) {
    viewPos = vec3(0.0);
    srcUv = uv;
#if defined(VOXY)
    vec2 px = 1.0 / vec2(textureSize(VV_LOD_TRANS_DEPTH, 0));
    vec2 up = vec2(-1.0), dn = vec2(-1.0);
    for (int i = 1; i <= 2; i++) {
        vec2 u = uv + vec2(0.0, px.y * float(i));
        vec2 d = uv - vec2(0.0, px.y * float(i));
        vec3 tmp;
        if (up.x < 0.0 && vvLodTransViewPos(u, 1.0, tmp)) up = u;
        if (dn.x < 0.0 && vvLodTransViewPos(d, 1.0, tmp)) dn = d;
    }
    if (up.x >= 0.0 && dn.x >= 0.0) {
        srcUv = up;
        return vvLodTransViewPos(up, 1.0, viewPos);
    }
#endif
    return false;
}

// True (and the view position) where the pixel is LOD terrain behind empty vanilla depth
bool vvLodViewPos(vec2 uv, float vanillaDepth, out vec3 viewPos) {
    viewPos = vec3(0.0);
#ifdef VV_LOD
    if (vanillaDepth >= 0.999999) {
        float d = texture(VV_LOD_OPAQUE_DEPTH, uv).r;
        if (d < 0.999999) {
            vec4 v = VV_LOD_PROJ_INV * vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
            viewPos = v.xyz / v.w;
            return true;
        }
    }
#endif
    return false;
}

#endif
