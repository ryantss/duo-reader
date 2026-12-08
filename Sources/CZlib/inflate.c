#include "CZlib.h"

#include <string.h>
#include <zlib.h>

int comic_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_len, size_t *out_len) {
    z_stream stream;
    int rc;
    if (src == NULL || dst == NULL || out_len == NULL) {
        return 1;
    }
    if (src_len > 0xffffffffu || dst_len > 0xffffffffu) {
        return 1;
    }
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
        return 1;
    }
    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    stream.next_out = dst;
    stream.avail_out = (uInt)dst_len;
    rc = inflate(&stream, Z_FINISH);
    *out_len = stream.total_out;
    inflateEnd(&stream);
    return rc == Z_STREAM_END ? 0 : 2;
}

uint32_t comic_crc32(const uint8_t *src, size_t len) {
    uLong crc = crc32(0L, Z_NULL, 0);
    if (src == NULL || len == 0) {
        return (uint32_t)crc;
    }
    while (len > 0) {
        uInt chunk = len > 0xffffffffu ? 0xffffffffu : (uInt)len;
        crc = crc32(crc, src, chunk);
        src += chunk;
        len -= chunk;
    }
    return (uint32_t)crc;
}
