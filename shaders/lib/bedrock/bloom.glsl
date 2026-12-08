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

vec2 bloomMaxUv(vec2 viewSize, float srcScale) {
    return (floor(viewSize * srcScale) - vec2(0.5)) / viewSize;
}

vec3 bloomThresholdedDownsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale, float avgLum) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * srcScale;
    vec2 offset = vec2(3.0) / viewSize;
    float thresh = VV_BLOOM_THRESHOLD_MULT * avgLum;

    vec3 c0 = max(texture(srcTex, clamp(baseUv, vec2(0.0), maxUv)).rgb, vec3(0.0));
    vec3 c1 = max(texture(srcTex, clamp(baseUv + vec2( offset.x,  offset.y), vec2(0.0), maxUv)).rgb, vec3(0.0));
    vec3 c2 = max(texture(srcTex, clamp(baseUv + vec2(-offset.x,  offset.y), vec2(0.0), maxUv)).rgb, vec3(0.0));
    vec3 c3 = max(texture(srcTex, clamp(baseUv + vec2( offset.x, -offset.y), vec2(0.0), maxUv)).rgb, vec3(0.0));
    vec3 c4 = max(texture(srcTex, clamp(baseUv + vec2(-offset.x, -offset.y), vec2(0.0), maxUv)).rgb, vec3(0.0));

    return c0 * step(thresh, dot(c0, VV_BLOOM_LUMA)) * 0.5
         + c1 * step(thresh, dot(c1, VV_BLOOM_LUMA)) * 0.125
         + c2 * step(thresh, dot(c2, VV_BLOOM_LUMA)) * 0.125
         + c3 * step(thresh, dot(c3, VV_BLOOM_LUMA)) * 0.125
         + c4 * step(thresh, dot(c4, VV_BLOOM_LUMA)) * 0.125;
}

vec3 bloomDfDownsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * srcScale;
    vec2 offset = vec2(3.0) / viewSize;

    vec3 c0 = texture(srcTex, clamp(baseUv, vec2(0.0), maxUv)).rgb;
    vec3 c1 = texture(srcTex, clamp(baseUv + vec2( offset.x,  offset.y), vec2(0.0), maxUv)).rgb;
    vec3 c2 = texture(srcTex, clamp(baseUv + vec2(-offset.x,  offset.y), vec2(0.0), maxUv)).rgb;
    vec3 c3 = texture(srcTex, clamp(baseUv + vec2( offset.x, -offset.y), vec2(0.0), maxUv)).rgb;
    vec3 c4 = texture(srcTex, clamp(baseUv + vec2(-offset.x, -offset.y), vec2(0.0), maxUv)).rgb;

    return c0 * 0.5 + (c1 + c2 + c3 + c4) * 0.125;
}

vec3 bloomDfUpsample(sampler2D srcTex, vec2 uv, vec2 viewSize, float srcScale) {
    vec2 maxUv = bloomMaxUv(viewSize, srcScale);
    vec2 baseUv = uv * srcScale;
    vec2 offset = vec2(2.0) / viewSize;
    vec2 halfOff = offset * 0.5;

    vec3 inner =
        texture(srcTex, clamp(baseUv + vec2( halfOff.x,  halfOff.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2(-halfOff.x,  halfOff.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2( halfOff.x, -halfOff.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2(-halfOff.x, -halfOff.y), vec2(0.0), maxUv)).rgb;

    vec3 outer =
        texture(srcTex, clamp(baseUv + vec2( offset.x,  offset.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2(-offset.x,  offset.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2( offset.x, -offset.y), vec2(0.0), maxUv)).rgb +
        texture(srcTex, clamp(baseUv + vec2(-offset.x, -offset.y), vec2(0.0), maxUv)).rgb;

    return inner * 0.166 + outer * 0.083;
}
