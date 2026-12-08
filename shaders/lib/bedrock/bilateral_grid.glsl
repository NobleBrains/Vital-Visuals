// Vital Visuals — 1:1 Port of Bedrock BilateralGrid & ApplyLocalExposure
//
// Spec:
//   - bedrock_shaders/BilateralGrid/{ClearBilateralGrid,BuildBilateralGrid,FilterBilateralGrid}
//   - bedrock_shaders/LocalExposure/ApplyLocalExposure/Fragment_4ead9ca516.glsl
//   - RenderDoc measured constants:
//       GridDimensions = (16, 10, 32)
//       LuminanceRangeParams = (-10.0, 20.0, exp2(-10.0), exp2(20.0))
//       LocalExposureParams  = (0.75, 1.0, 0.4)
//       BilateralFilterParams = (6)          -> filter radius 6 cells, sigma^2 = 0.5 * 6 * 6
//       GaussianBlurParams    = (12, 1)      -> radius 12 taps, step 1, sigma^2 = 0.5 * 12 * 12
//       BuildBilateralGrid SceneResolution = 540x337 (bloom pyramid 1/4 level)
//       GaussianDownsample input/output    = 135x84  (bloom pyramid 1/16 level)
//   (RenderDoc calib2_t00 eids 18074, 18097, 18219, 18245)
//
// Passes: composite8.csh (ClearBilateralGrid), composite21.csh (BuildBilateralGrid),
//         composite21_a.csh (FilterBilateralGrid -> vvBgFiltered image3D),
//         composite21_b.csh (GaussianDownsample -> vvLeLogLum image2D), composite22.fsh (Apply).

const int   VV_BG_X = 16;
const int   VV_BG_Y = 10;
const int   VV_BG_Z = 32;
const float VV_BG_LOG_MIN   = -10.0;
const float VV_BG_LOG_MAX   =  20.0;
const float VV_BG_LOG_RANGE =  30.0;
const float VV_BG_LUM_MIN   = 0.0009765625; // exp2(-10.0)
const float VV_BG_LUM_MAX   = 1048576.0;    // exp2(20.0)

const float VV_LE_CONTRAST  = 0.75; // LocalExposureParams.x
const float VV_LE_DETAIL    = 1.0;  // LocalExposureParams.y
const float VV_LE_BLEND     = 0.4;  // LocalExposureParams.z
const int   VV_BG_FILTER_RADIUS = 6;   // BilateralFilterParams.x
const int   VV_LE_BLUR_RADIUS   = 12;  // GaussianBlurParams.x
const int   VV_LE_BLUR_STEP     = 1;   // GaussianBlurParams.y

layout(std430, binding = 1) buffer VitalBilateralGridBuffer {
    // 16 * 10 * 32 = 5120 cells, 2 uints per cell: [idx*2 + 0] = weight (8.8), [idx*2 + 1] = value (8.8)
    uint vvBilateralGrid[];
};

int bgCellOffset(int x, int y, int z) {
    return ((z * VV_BG_Y + y) * VV_BG_X + x) * 2;
}

