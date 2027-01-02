// Vital Visuals — 1:1 Port of Bedrock Dual-Filter Bloom
//
// Spec:
//   - bedrock_shaders/Bloom/ThresholdedDownSample/Fragment_ee8428e345.glsl
//   - bedrock_shaders/Bloom/DFDownSample/Fragment_71bca2843b.glsl
//   - bedrock_shaders/Bloom/DFUpSample/Fragment_fe2fe1df32.glsl
//   - bedrock_shaders/Bloom/BloomBlend/Fragment_243421a55e.glsl
//   - bedrock_config/renderer/shared_config/bloom_configuration.shared.json (intensity = 0.02)

const float VV_BLOOM_INTENSITY = 0.02; // bloom_configuration.shared.json
const float VV_BLOOM_THRESHOLD_MULT = 0.0; // Verified via RenderDoc calib2_t00 eid 18201 (no hard cutoff)
const vec3  VV_BLOOM_LUMA = vec3(0.2126, 0.7152, 0.0722);

vec2 bloomSrcSpan(vec2 viewSize, float srcScale) {
    return max(floor(viewSize * srcScale), vec2(1.0)) / viewSize;
}

vec2 bloomMaxUv(vec2 viewSize, float srcScale) {
    return max((max(floor(viewSize * srcScale), vec2(1.0)) - vec2(0.5)) / viewSize, vec2(0.0));
}

vec3 vvSanitizeHdr(vec3 c) {
    return (any(isnan(c)) || any(isinf(c))) ? vec3(0.0) : clamp(c, vec3(0.0), vec3(65000.0));
}

vec3 bloomThresholdedDownsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale, float avgLum) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * bloomSrcSpan(viewSize, srcScale);
    vec2 offset = vec2(3.0) / viewSize;

    vec2 c = min(baseUv, maxUv);
    vec2 p = min(baseUv + offset, maxUv);
    vec2 m = max(baseUv - offset, vec2(0.0));

    vec3 c0 = vvSanitizeHdr(textureLod(srcTex, c, 0.0).rgb);
    vec3 c1 = vvSanitizeHdr(textureLod(srcTex, vec2(p.x, p.y), 0.0).rgb);
    vec3 c2 = vvSanitizeHdr(textureLod(srcTex, vec2(m.x, p.y), 0.0).rgb);
    vec3 c3 = vvSanitizeHdr(textureLod(srcTex, vec2(p.x, m.y), 0.0).rgb);
    vec3 c4 = vvSanitizeHdr(textureLod(srcTex, vec2(m.x, m.y), 0.0).rgb);

    if (VV_BLOOM_THRESHOLD_MULT > 0.0) {
        float thresh = VV_BLOOM_THRESHOLD_MULT * avgLum;
        return c0 * step(thresh, dot(c0, VV_BLOOM_LUMA)) * 0.5
             + (c1 * step(thresh, dot(c1, VV_BLOOM_LUMA))
              + c2 * step(thresh, dot(c2, VV_BLOOM_LUMA))
              + c3 * step(thresh, dot(c3, VV_BLOOM_LUMA))
              + c4 * step(thresh, dot(c4, VV_BLOOM_LUMA))) * 0.125;
    }
    return c0 * 0.5 + (c1 + c2 + c3 + c4) * 0.125;
}

vec3 bloomDfDownsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * bloomSrcSpan(viewSize, srcScale);
    vec2 offset = vec2(3.0) / viewSize;

    vec2 c = min(baseUv, maxUv);
    vec2 p = min(baseUv + offset, maxUv);
    vec2 m = max(baseUv - offset, vec2(0.0));

    vec3 c0 = textureLod(srcTex, c, 0.0).rgb;
    vec3 c1 = textureLod(srcTex, vec2(p.x, p.y), 0.0).rgb;
    vec3 c2 = textureLod(srcTex, vec2(m.x, p.y), 0.0).rgb;
    vec3 c3 = textureLod(srcTex, vec2(p.x, m.y), 0.0).rgb;
    vec3 c4 = textureLod(srcTex, vec2(m.x, m.y), 0.0).rgb;

    return c0 * 0.5 + (c1 + c2 + c3 + c4) * 0.125;
}

vec3 bloomDfUpsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * bloomSrcSpan(viewSize, srcScale);
    vec2 offset = vec2(2.0) / viewSize;
    vec2 halfOff = offset * 0.5;

    vec2 p1 = min(baseUv + halfOff, maxUv);
    vec2 p2 = min(baseUv + offset,  maxUv);
    vec2 m1 = clamp(baseUv - halfOff, vec2(0.0), maxUv);
    vec2 m2 = max(baseUv - offset,  vec2(0.0));

    vec3 inner =
        textureLod(srcTex, vec2(p1.x, p1.y), 0.0).rgb +
        textureLod(srcTex, vec2(m1.x, p1.y), 0.0).rgb +
        textureLod(srcTex, vec2(p1.x, m1.y), 0.0).rgb +
        textureLod(srcTex, vec2(m1.x, m1.y), 0.0).rgb;

    vec3 outer =
        textureLod(srcTex, vec2(p2.x, p2.y), 0.0).rgb +
        textureLod(srcTex, vec2(m2.x, p2.y), 0.0).rgb +
        textureLod(srcTex, vec2(p2.x, m2.y), 0.0).rgb +
        textureLod(srcTex, vec2(m2.x, m2.y), 0.0).rgb;

    return inner * 0.166 + outer * 0.083;
}
