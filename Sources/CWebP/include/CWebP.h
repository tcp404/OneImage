#ifndef IMAGESHIFT_WEBP_H
#define IMAGESHIFT_WEBP_H
#include <stdint.h>
#include <stddef.h>

int ISWebPInfo(const uint8_t *data, size_t length, int *width, int *height, int *animated);
uint8_t *ISWebPDecode(const uint8_t *data, size_t length, int *width, int *height);
size_t ISWebPEncode(const uint8_t *rgba, int width, int height, int stride, float quality, int lossless, uint8_t **output);
void ISWebPFree(void *pointer);
#endif
