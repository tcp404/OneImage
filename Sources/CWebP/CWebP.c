#include "CWebP.h"
#include "webp/decode.h"
#include "webp/encode.h"

int ISWebPInfo(const uint8_t *data, size_t length, int *width, int *height, int *animated) {
    WebPBitstreamFeatures features;
    if (WebPGetFeatures(data, length, &features) != VP8_STATUS_OK) return 0;
    *width = features.width;
    *height = features.height;
    *animated = features.has_animation;
    return 1;
}
uint8_t *ISWebPDecode(const uint8_t *data, size_t length, int *width, int *height) {
    return WebPDecodeRGBA(data, length, width, height);
}
size_t ISWebPEncode(const uint8_t *rgba, int width, int height, int stride, float quality, int lossless, uint8_t **output) {
    if (lossless) return WebPEncodeLosslessRGBA(rgba, width, height, stride, output);
    return WebPEncodeRGBA(rgba, width, height, stride, quality, output);
}
void ISWebPFree(void *pointer) { WebPFree(pointer); }
