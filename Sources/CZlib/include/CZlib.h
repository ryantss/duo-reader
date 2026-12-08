#ifndef CZLIB_H
#define CZLIB_H

#include <stddef.h>
#include <stdint.h>

int comic_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_len, size_t *out_len);
uint32_t comic_crc32(const uint8_t *src, size_t len);

#endif
