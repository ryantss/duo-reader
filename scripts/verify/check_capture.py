#!/usr/bin/env python3
"""Check a simulator screenshot or video, or run the checker's own self-test."""

import contextlib
import os
import struct
import sys
import tempfile
import zlib

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MIN_PNG_BYTES = 10000
MIN_MP4_BYTES = 8192


def png_size(header):
    if not header.startswith(PNG_MAGIC) or header[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", header[16:24])


def check(kind, path):
    if not os.path.isfile(path):
        print("missing file: {0}".format(path), file=sys.stderr)
        return 1
    size = os.path.getsize(path)
    with open(path, "rb") as handle:
        header = handle.read(64)
    if kind in ("png", "png-portrait", "png-landscape"):
        dimensions = png_size(header)
        if dimensions is None or size < MIN_PNG_BYTES:
            print("not a usable png ({0} bytes): {1}".format(size, path), file=sys.stderr)
            return 1
        width, height = dimensions
        if kind == "png-portrait" and not height > width:
            print("expected portrait but png is {0}x{1}: {2}".format(width, height, path), file=sys.stderr)
            return 1
        if kind == "png-landscape" and not width > height:
            print("expected landscape but png is {0}x{1}: {2}".format(width, height, path), file=sys.stderr)
            return 1
        return 0
    if kind == "mp4":
        if b"ftyp" not in header or size < MIN_MP4_BYTES:
            print("not a usable mp4 ({0} bytes): {1}".format(size, path), file=sys.stderr)
            return 1
        return 0
    print("unknown kind: {0}".format(kind), file=sys.stderr)
    return 1


def png_with_size(width, height):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = b"\x00" * (height * (1 + width))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return PNG_MAGIC + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def self_test():
    directory = tempfile.mkdtemp(prefix="duo-verify-")
    small_png = os.path.join(directory, "small.png")
    good_png = os.path.join(directory, "good.png")
    small_mp4 = os.path.join(directory, "small.mp4")
    good_mp4 = os.path.join(directory, "good.mp4")
    with open(small_png, "wb") as handle:
        handle.write(png_with_size(1, 2))
    with open(good_png, "wb") as handle:
        handle.write(png_with_size(2, 4) + b"\x00" * MIN_PNG_BYTES)
    with open(small_mp4, "wb") as handle:
        handle.write(b"\x00\x00\x00\x18ftypisom")
    with open(good_mp4, "wb") as handle:
        handle.write(b"\x00\x00\x00\x18ftypisom" + b"\x00" * MIN_MP4_BYTES)
    wide = os.path.join(directory, "wide.png")
    with open(wide, "wb") as handle:
        handle.write(png_with_size(4, 2) + b"\x00" * MIN_PNG_BYTES)
    with open(os.devnull, "w") as sink, contextlib.redirect_stderr(sink):
        assert check("png", small_png) == 1
        assert check("png-landscape", good_png) == 1
        assert check("png-portrait", wide) == 1
        assert check("mp4", small_mp4) == 1
        assert check("png", os.path.join(directory, "missing.png")) == 1
    assert check("png", good_png) == 0
    assert check("png-portrait", good_png) == 0
    assert check("png-landscape", wide) == 0
    assert check("mp4", good_mp4) == 0
    print("check_capture self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    if len(argv) != 2 or argv[0] not in ("png", "png-portrait", "png-landscape", "mp4"):
        print("usage: check_capture.py png|png-portrait|png-landscape|mp4 PATH", file=sys.stderr)
        return 2
    return check(argv[0], argv[1])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
