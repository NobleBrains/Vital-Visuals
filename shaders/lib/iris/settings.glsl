// Vital Visuals — Clean-Room Settings & Debug Views

// 0  = Normal render
// 1  = Albedo (sRGB)
// 2  = World/View Normal
// 3  = Lightmap (R=block, G=sky, B=0.5 water flag, else 1)
// 4  = Depth (linearized)
// 5  = Pass 1: Direct Directional Lighting only (matches Bedrock eid 16710)
// 6  = Pass 2: Deferred Combine + Sky + 3D Volumetrics (matches Bedrock eid 16759)
// 7  = Pass 3: Scene + Clouds before Bloom (matches Bedrock eid 18245)
// 8  = Pass 4a: Bloom Level 6 Downsample 1/64 (matches Bedrock eid 18014)
// 9  = Pass 4b: Bloom Additive Upsample 1/2 (matches Bedrock eid 18201)
// 10 = Pass 5: Isolated 3D Froxel Volumetrics In-Scatter
// 11 = LOD mask (deferred): red = vanilla geometry, green = Voxy/DH LOD, black = sky
// 12 = Water mask (composite): red = vanilla water, green = LOD water, blue = LOD opaque
// 13 = Material (deferred): red = metalness, green = sqrt(emissive), blue = smoothness
// 14 = End only: vanilla fog distances as bars (red = fogStart, green = fogEnd, full width = 1024 blocks)
// 15 = cloud shadow term over the albedo (dark = shadow, no range fade); red tint = cloud drift not locked yet
#define VV_DEBUG_VIEW 0 // [0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15]
