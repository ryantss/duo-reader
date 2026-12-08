#!/usr/bin/env python3
"""Check a simulator screenshot or video, or run the checker's own self-test.

Screenshots must be real frames of the expected display: a PNG header and a
minimum size are not enough. Near-uniform, black, and white frames are rejected.

Videos are rewritten in place. simctl recordVideo leaves a long static tail and
writes composition offsets as unsigned values, so negative offsets look like
huge timestamps. This trims that tail, shifts timestamps so none are negative,
and requires two distinct frames.
"""

import contextlib
import hashlib
import os
import struct
import sys
import tempfile
import zlib

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MIN_PIXELS = 10000
MIN_MP4_BYTES = 64
# A frame this flat is a blank or stuck framebuffer, not the library screen.
MIN_LUMA_VARIANCE = 150.0
# Holds longer than this are the encoder sitting on one frame after the rotation.
MAX_SAMPLE_SECONDS = 0.5
# A trailing run of small samples that includes a multi-second hold is the static tail.
TAIL_SAMPLE_BYTES = 2048
TAIL_HOLD_SECONDS = 1.0


def png_size(header):
    if not header.startswith(PNG_MAGIC) or header[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", header[16:24])


def decode_png(data):
    if not data.startswith(PNG_MAGIC):
        raise ValueError("missing png signature")
    offset = 8
    width = height = bit_depth = color_type = interlace = None
    idat = bytearray()
    while offset + 8 <= len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        tag = data[offset + 4:offset + 8]
        start = offset + 8
        end = start + length
        if end + 4 > len(data):
            raise ValueError("truncated png chunk")
        chunk = data[start:end]
        if tag == b"IHDR":
            width, height, bit_depth, color_type, compression, filt, interlace = struct.unpack(">IIBBBBB", chunk)
            if compression != 0 or filt != 0:
                raise ValueError("unsupported png compression")
        elif tag == b"IDAT":
            idat.extend(chunk)
        elif tag == b"IEND":
            break
        offset = end + 4
    if width is None or not idat:
        raise ValueError("png is missing IHDR or IDAT")
    if interlace != 0 or bit_depth != 8 or color_type not in (0, 2, 6):
        raise ValueError("png pixel format is not 8-bit gray, rgb, or rgba")
    channels = {0: 1, 2: 3, 6: 4}[color_type]
    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    expected = height * (stride + 1)
    if len(raw) < expected:
        raise ValueError("png image data is short")
    rows = []
    source = 0
    previous = bytearray(stride)
    for _ in range(height):
        filter_type = raw[source]
        scan = bytearray(raw[source + 1:source + 1 + stride])
        source += stride + 1
        if filter_type == 0:
            pass
        elif filter_type == 1:
            for i in range(stride):
                left = scan[i - channels] if i >= channels else 0
                scan[i] = (scan[i] + left) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                scan[i] = (scan[i] + previous[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                left = scan[i - channels] if i >= channels else 0
                scan[i] = (scan[i] + ((left + previous[i]) // 2)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                left = scan[i - channels] if i >= channels else 0
                up = previous[i]
                up_left = previous[i - channels] if i >= channels else 0
                scan[i] = (scan[i] + paeth(left, up, up_left)) & 0xFF
        else:
            raise ValueError("unsupported png filter")
        rows.append(bytes(scan))
        previous = scan
    return width, height, channels, rows


def paeth(left, up, up_left):
    estimate = left + up - up_left
    distances = (abs(estimate - left), abs(estimate - up), abs(estimate - up_left))
    if distances[0] <= distances[1] and distances[0] <= distances[2]:
        return left
    if distances[1] <= distances[2]:
        return up
    return up_left


def luma_variance(channels, rows):
    count = 0
    mean = 0.0
    moment = 0.0
    for row in rows:
        for index in range(0, len(row), channels):
            if channels == 1:
                luma = row[index]
            else:
                luma = (row[index] + row[index + 1] + row[index + 2]) / 3.0
            count += 1
            delta = luma - mean
            mean += delta / count
            moment += delta * (luma - mean)
    if count == 0:
        return 0.0
    return moment / count


def parse_expect(text):
    width, _, height = text.partition("x")
    if not width.isdigit() or not height.isdigit():
        raise ValueError("expected size must look like 1398x2034")
    return int(width), int(height)


def check_png(path, kind, expect):
    size = os.path.getsize(path)
    with open(path, "rb") as handle:
        data = handle.read()
    try:
        width, height, channels, rows = decode_png(data)
    except (ValueError, zlib.error) as error:
        print("not a usable png ({0} bytes, {1}): {2}".format(size, error, path), file=sys.stderr)
        return 1
    if width * height < MIN_PIXELS:
        print("png is too small ({0}x{1}): {2}".format(width, height, path), file=sys.stderr)
        return 1
    # A passed-in size is the display's measured framebuffer. The inner panel's
    # portrait capture is wider than it is tall, so that measurement wins over
    # the cover's "portrait is taller" rule.
    if expect is None and kind == "png-portrait" and not height > width:
        print("expected portrait but png is {0}x{1}: {2}".format(width, height, path), file=sys.stderr)
        return 1
    if expect is None and kind == "png-landscape" and not width > height:
        print("expected landscape but png is {0}x{1}: {2}".format(width, height, path), file=sys.stderr)
        return 1
    if expect is not None and (width, height) != expect:
        print(
            "expected {0}x{1} but png is {2}x{3}: {4}".format(expect[0], expect[1], width, height, path),
            file=sys.stderr,
        )
        return 1
    variance = luma_variance(channels, rows)
    if variance < MIN_LUMA_VARIANCE:
        print(
            "png is near-uniform (luma variance {0:.1f}): {1}".format(variance, path),
            file=sys.stderr,
        )
        return 1
    return 0


def box(tag, payload):
    return struct.pack(">I", 8 + len(payload)) + tag + payload


def fullbox(tag, version, flags, payload):
    return box(tag, struct.pack(">I", (version << 24) | flags) + payload)


def children(buf, start, end):
    boxes = []
    cursor = start
    while cursor + 8 <= end:
        size = struct.unpack_from(">I", buf, cursor)[0]
        header = 8
        if size == 1:
            if cursor + 16 > end:
                raise ValueError("truncated extended box size")
            size = struct.unpack_from(">Q", buf, cursor + 8)[0]
            header = 16
        elif size == 0:
            size = end - cursor
        if size < header or cursor + size > end:
            raise ValueError("truncated mp4 box")
        boxes.append((buf[cursor + 4:cursor + 8], cursor, size, header))
        cursor += size
    return boxes


def find_child(buf, start, end, tag):
    for found, offset, size, header in children(buf, start, end):
        if found == tag:
            return offset, size, header
    return None


def read_runs(payload, signed):
    count = struct.unpack_from(">I", payload, 4)[0]
    values = []
    cursor = 8
    code = ">Ii" if signed else ">II"
    for _ in range(count):
        samples, value = struct.unpack_from(code, payload, cursor)
        values.extend([value] * samples)
        cursor += 8
    return values


def parse_mp4(data):
    root = children(data, 0, len(data))
    ftyp = next((item for item in root if item[0] == b"ftyp"), None)
    moov_box = next((item for item in root if item[0] == b"moov"), None)
    if ftyp is None or moov_box is None:
        raise ValueError("mp4 is missing ftyp or moov")
    _, moov_at, moov_size, moov_header = moov_box
    mvhd = find_child(data, moov_at + moov_header, moov_at + moov_size, b"mvhd")
    if mvhd is None:
        raise ValueError("mp4 is missing mvhd")
    movie_timescale, _ = read_full_duration(data, mvhd)
    video = None
    for tag, offset, size, header in children(data, moov_at + moov_header, moov_at + moov_size):
        if tag != b"trak":
            continue
        parsed = parse_trak(data, offset, size, header)
        if parsed is not None:
            video = parsed
            break
    if video is None:
        raise ValueError("mp4 has no video track")
    video["ftyp"] = data[ftyp[1]:ftyp[1] + ftyp[2]]
    video["movie_timescale"] = movie_timescale
    return video


def read_full_duration(data, located):
    offset, size, header = located
    version = data[offset + header]
    if version == 0:
        timescale = struct.unpack_from(">I", data, offset + header + 12)[0]
        duration = struct.unpack_from(">I", data, offset + header + 16)[0]
    elif version == 1:
        timescale = struct.unpack_from(">I", data, offset + header + 20)[0]
        duration = struct.unpack_from(">Q", data, offset + header + 24)[0]
    else:
        raise ValueError("unsupported box version")
    return timescale, duration


def parse_trak(data, offset, size, header):
    mdia = find_child(data, offset + header, offset + size, b"mdia")
    if mdia is None:
        return None
    hdlr = find_child(data, mdia[0] + mdia[2], mdia[0] + mdia[1], b"hdlr")
    if hdlr is None:
        return None
    handler = data[hdlr[0] + hdlr[2] + 8:hdlr[0] + hdlr[2] + 12]
    if handler != b"vide":
        return None
    mdhd = find_child(data, mdia[0] + mdia[2], mdia[0] + mdia[1], b"mdhd")
    minf = find_child(data, mdia[0] + mdia[2], mdia[0] + mdia[1], b"minf")
    tkhd = find_child(data, offset + header, offset + size, b"tkhd")
    if mdhd is None or minf is None or tkhd is None:
        raise ValueError("video track is missing mdhd, tkhd, or minf")
    media_timescale, _ = read_full_duration(data, mdhd)
    stbl = find_child(data, minf[0] + minf[2], minf[0] + minf[1], b"stbl")
    vmhd = find_child(data, minf[0] + minf[2], minf[0] + minf[1], b"vmhd")
    minf_hdlr = find_child(data, minf[0] + minf[2], minf[0] + minf[1], b"hdlr")
    dinf = find_child(data, minf[0] + minf[2], minf[0] + minf[1], b"dinf")
    if stbl is None or vmhd is None or minf_hdlr is None or dinf is None:
        raise ValueError("video sample table is incomplete")
    stsd = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"stsd")
    stts = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"stts")
    stsz = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"stsz")
    stsc = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"stsc")
    stco = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"stco")
    co64 = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"co64")
    if None in (stsd, stts, stsz, stsc) or (stco is None and co64 is None):
        raise ValueError("video sample table is missing sample sizes or offsets")
    durations = read_runs(data[stts[0] + stts[2]:stts[0] + stts[1]], signed=False)
    ctts = find_child(data, stbl[0] + stbl[2], stbl[0] + stbl[1], b"ctts")
    if ctts is None:
        offsets = [0] * len(durations)
    else:
        version = data[ctts[0] + ctts[2]]
        offsets = read_runs(data[ctts[0] + ctts[2]:ctts[0] + ctts[1]], signed=(version == 1))
        if version == 0:
            offsets = [value - 0x100000000 if value >= 0x80000000 else value for value in offsets]
    sizes = read_sizes(data, stsz)
    chunk_offsets = read_chunk_offsets(data, stco, co64)
    sample_offsets = sample_file_offsets(data, stsc, sizes, chunk_offsets)
    if not (len(durations) == len(sizes) == len(sample_offsets) == len(offsets)):
        raise ValueError("video sample tables disagree")
    samples = []
    for index, (duration, offset, sample_size, file_offset) in enumerate(zip(durations, offsets, sizes, sample_offsets)):
        end = file_offset + sample_size
        if end > len(data):
            raise ValueError("sample extends past the file")
        samples.append({
            "duration": duration,
            "offset": offset,
            "payload": data[file_offset:end],
        })
    return {
        "timescale": media_timescale,
        "samples": samples,
        "mvhd": data_slice(data, find_mvhd(data)),
        "tkhd": data[tkhd[0]:tkhd[0] + tkhd[1]],
        "mdhd": data[mdhd[0]:mdhd[0] + mdhd[1]],
        "hdlr": data[hdlr[0]:hdlr[0] + hdlr[1]],
        "vmhd": data[vmhd[0]:vmhd[0] + vmhd[1]],
        "minf_hdlr": data[minf_hdlr[0]:minf_hdlr[0] + minf_hdlr[1]],
        "dinf": data[dinf[0]:dinf[0] + dinf[1]],
        "stsd": data[stsd[0]:stsd[0] + stsd[1]],
    }


def find_mvhd(data):
    moov = next(item for item in children(data, 0, len(data)) if item[0] == b"moov")
    found = find_child(data, moov[1] + moov[3], moov[1] + moov[2], b"mvhd")
    if found is None:
        raise ValueError("mp4 is missing mvhd")
    return found


def data_slice(data, located):
    return data[located[0]:located[0] + located[1]]


def read_sizes(data, stsz):
    payload = data[stsz[0] + stsz[2]:stsz[0] + stsz[1]]
    sample_size, count = struct.unpack_from(">II", payload, 4)
    if sample_size:
        return [sample_size] * count
    return list(struct.unpack_from(">{0}I".format(count), payload, 12))


def read_chunk_offsets(data, stco, co64):
    if stco is not None:
        payload = data[stco[0] + stco[2]:stco[0] + stco[1]]
        count = struct.unpack_from(">I", payload, 4)[0]
        return list(struct.unpack_from(">{0}I".format(count), payload, 8))
    payload = data[co64[0] + co64[2]:co64[0] + co64[1]]
    count = struct.unpack_from(">I", payload, 4)[0]
    return list(struct.unpack_from(">{0}Q".format(count), payload, 8))


def sample_file_offsets(data, stsc, sizes, chunk_offsets):
    payload = data[stsc[0] + stsc[2]:stsc[0] + stsc[1]]
    count = struct.unpack_from(">I", payload, 4)[0]
    entries = []
    cursor = 8
    for _ in range(count):
        first, per_chunk, _desc = struct.unpack_from(">III", payload, cursor)
        entries.append((first, per_chunk))
        cursor += 12
    per_chunk = []
    for index in range(len(chunk_offsets)):
        chunk_number = index + 1
        chosen = entries[0][1]
        for first, samples in entries:
            if first <= chunk_number:
                chosen = samples
        per_chunk.append(chosen)
    offsets = []
    sample_index = 0
    for chunk_offset, samples in zip(chunk_offsets, per_chunk):
        cursor = chunk_offset
        for _ in range(samples):
            offsets.append(cursor)
            cursor += sizes[sample_index]
            sample_index += 1
    if sample_index != len(sizes):
        raise ValueError("chunk table does not cover every sample")
    return offsets


def trim_samples(samples, timescale):
    if not samples:
        raise ValueError("video has no samples")
    hold_ticks = max(int(timescale * TAIL_HOLD_SECONDS), 1)
    end = len(samples)
    while end > 0 and len(samples[end - 1]["payload"]) < TAIL_SAMPLE_BYTES:
        end -= 1
    if end < len(samples) and any(sample["duration"] > hold_ticks for sample in samples[end:]):
        samples = samples[:end]
    if len(samples) < 2:
        raise ValueError("video has no rotation once the static tail is removed")
    cap = max(int(timescale * MAX_SAMPLE_SECONDS), 1)
    trimmed = []
    for sample in samples:
        trimmed.append({
            "duration": max(1, min(sample["duration"], cap)),
            "offset": sample["offset"],
            "payload": sample["payload"],
        })
    return trimmed


def composition_times(samples):
    decode = 0
    times = []
    for sample in samples:
        times.append(decode + sample["offset"])
        decode += sample["duration"]
    return times


def shift_offsets(samples):
    """Keep every composition time at or after zero.

    simctl writes those offsets into a version-0 ctts box, which is unsigned, so a
    negative offset is read back as a huge timestamp. The rewritten box is version 1.
    """
    shift = -min(0, min(composition_times(samples)))
    shifted = []
    for sample in samples:
        shifted.append({
            "duration": sample["duration"],
            "offset": sample["offset"] + shift,
            "payload": sample["payload"],
        })
    return shifted


def run_length(values, signed):
    runs = []
    for value in values:
        if runs and runs[-1][1] == value:
            runs[-1][0] += 1
        else:
            runs.append([1, value])
    body = struct.pack(">I", len(runs))
    code = ">Ii" if signed else ">II"
    for count, value in runs:
        body += struct.pack(code, count, value)
    return body


def patch_duration(raw, ticks):
    version = raw[8]
    patched = bytearray(raw)
    if version == 0:
        struct.pack_into(">I", patched, 8 + 16, ticks & 0xFFFFFFFF)
    elif version == 1:
        struct.pack_into(">Q", patched, 8 + 24, ticks)
    else:
        raise ValueError("unsupported duration version")
    return bytes(patched)


def patch_tkhd_duration(raw, ticks):
    version = raw[8]
    patched = bytearray(raw)
    if version == 0:
        struct.pack_into(">I", patched, 8 + 20, ticks & 0xFFFFFFFF)
    elif version == 1:
        struct.pack_into(">Q", patched, 8 + 28, ticks)
    else:
        raise ValueError("unsupported tkhd version")
    return bytes(patched)


def write_mp4(movie):
    samples = movie["samples"]
    durations = [sample["duration"] for sample in samples]
    offsets = [sample["offset"] for sample in offsets_checked(samples)]
    payloads = b"".join(sample["payload"] for sample in samples)
    stts = fullbox(b"stts", 0, 0, run_length(durations, signed=False))
    ctts = fullbox(b"ctts", 1, 0, run_length(offsets, signed=True))
    stsc = fullbox(b"stsc", 0, 0, struct.pack(">IIII", 1, 1, len(samples), 1))
    size_body = struct.pack(">II", 0, len(samples)) + b"".join(struct.pack(">I", len(sample["payload"])) for sample in samples)
    stsz = fullbox(b"stsz", 0, 0, size_body)
    # Placeholder; the chunk offset is filled once the moov length is known.
    stco = fullbox(b"stco", 0, 0, struct.pack(">II", 1, 0))
    stbl = box(b"stbl", movie["stsd"] + stts + ctts + stsc + stsz + stco)
    minf = box(b"minf", movie["vmhd"] + movie["minf_hdlr"] + movie["dinf"] + stbl)
    media_duration = sum(durations)
    movie_ticks = media_duration
    if movie["movie_timescale"] != movie["timescale"] and movie["timescale"]:
        movie_ticks = media_duration * movie["movie_timescale"] // movie["timescale"]
    mdhd = patch_duration(movie["mdhd"], media_duration)
    mvhd = patch_duration(movie["mvhd"], movie_ticks)
    tkhd = patch_tkhd_duration(movie["tkhd"], movie_ticks)
    mdia = box(b"mdia", mdhd + movie["hdlr"] + minf)
    trak = box(b"trak", tkhd + mdia)
    moov = box(b"moov", mvhd + trak)
    mdat = box(b"mdat", payloads)
    chunk = len(movie["ftyp"]) + len(moov) + 8
    if chunk > 0xFFFFFFFF:
        raise ValueError("video is too large for a 32-bit chunk offset")
    stco_at = moov.find(stco)
    moov = moov[:stco_at] + fullbox(b"stco", 0, 0, struct.pack(">II", 1, chunk)) + moov[stco_at + len(stco):]
    return movie["ftyp"] + moov + mdat


def offsets_checked(samples):
    return samples


def distinct_payloads(samples):
    return {hashlib.sha256(sample["payload"]).digest() for sample in samples}


def normalize_mp4(data):
    movie = parse_mp4(data)
    samples = trim_samples(movie["samples"], movie["timescale"])
    samples = shift_offsets(samples)
    if min(composition_times(samples)) < 0:
        raise ValueError("failed to remove negative timestamps")
    if len(distinct_payloads(samples)) < 2:
        raise ValueError("video does not contain two distinct frames")
    movie["samples"] = samples
    rewritten = write_mp4(movie)
    checked = parse_mp4(rewritten)
    if min(composition_times(checked["samples"])) < 0:
        raise ValueError("rewritten video still has a negative timestamp")
    if len(distinct_payloads(checked["samples"])) < 2:
        raise ValueError("rewritten video lost a distinct frame")
    return rewritten


def check_mp4(path):
    size = os.path.getsize(path)
    with open(path, "rb") as handle:
        header = handle.read(32)
        handle.seek(0)
        data = handle.read()
    if b"ftyp" not in header or size < MIN_MP4_BYTES:
        print("not a usable mp4 ({0} bytes): {1}".format(size, path), file=sys.stderr)
        return 1
    try:
        rewritten = normalize_mp4(data)
    except ValueError as error:
        print("unusable video ({0}): {1}".format(error, path), file=sys.stderr)
        return 1
    temporary = path + ".trim"
    with open(temporary, "wb") as handle:
        handle.write(rewritten)
    os.replace(temporary, path)
    return 0


def check(kind, path, expect=None):
    if not os.path.isfile(path):
        print("missing file: {0}".format(path), file=sys.stderr)
        return 1
    if kind in ("png", "png-portrait", "png-landscape"):
        return check_png(path, kind, expect)
    if kind == "mp4":
        return check_mp4(path)
    print("unknown kind: {0}".format(kind), file=sys.stderr)
    return 1


def png_image(width, height, pixel):
    def chunk(tag, payload):
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)

    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            raw.append(pixel(x, y) & 0xFF)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return PNG_MAGIC + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b"")


def build_test_mp4(samples):
    """samples are (payload, duration_ticks, composition_offset) at timescale 600."""
    ftyp = box(b"ftyp", b"isom" + struct.pack(">I", 0) + b"isom")
    mvhd = fullbox(
        b"mvhd",
        0,
        0,
        struct.pack(">IIIII", 0, 0, 600, sum(item[1] for item in samples), 0x00010000)
        + b"\x01\x00" + b"\x00" * 10
        + struct.pack(">9i", 0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000)
        + b"\x00" * 24
        + struct.pack(">I", 2),
    )
    tkhd = fullbox(
        b"tkhd",
        0,
        3,
        struct.pack(">IIII", 0, 0, 1, 0)
        + struct.pack(">I", sum(item[1] for item in samples))
        + b"\x00" * 8
        + struct.pack(">HHH", 0, 0, 0)
        + struct.pack(">9i", 0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000)
        + struct.pack(">II", 100 << 16, 100 << 16),
    )
    mdhd = fullbox(b"mdhd", 0, 0, struct.pack(">IIIIIHH", 0, 0, 600, sum(item[1] for item in samples), 0, 0x55C4, 0))
    hdlr = fullbox(b"hdlr", 0, 0, b"\x00\x00\x00\x00vide" + b"\x00" * 12 + b"Video\x00")
    vmhd = fullbox(b"vmhd", 0, 1, struct.pack(">HHHH", 0, 0, 0, 0))
    url = fullbox(b"url ", 0, 1, b"")
    dinf = box(b"dinf", fullbox(b"dref", 0, 0, struct.pack(">I", 1) + url))
    stsd = fullbox(b"stsd", 0, 0, struct.pack(">I", 1) + box(b"avc1", b"\x00" * 78))
    payloads = b"".join(item[0] for item in samples)
    durations = [item[1] for item in samples]
    offsets = [item[2] for item in samples]
    stts = fullbox(b"stts", 0, 0, run_length(durations, signed=False))
    ctts = fullbox(b"ctts", 0, 0, run_length([off & 0xFFFFFFFF for off in offsets], signed=False))
    stsc = fullbox(b"stsc", 0, 0, struct.pack(">IIII", 1, 1, len(samples), 1))
    stsz = fullbox(
        b"stsz",
        0,
        0,
        struct.pack(">II", 0, len(samples)) + b"".join(struct.pack(">I", len(item[0])) for item in samples),
    )
    stco = fullbox(b"stco", 0, 0, struct.pack(">II", 1, 0))
    stbl = box(b"stbl", stsd + stts + ctts + stsc + stsz + stco)
    minf = box(b"minf", vmhd + hdlr + dinf + stbl)
    mdia = box(b"mdia", mdhd + hdlr + minf)
    trak = box(b"trak", tkhd + mdia)
    moov = box(b"moov", mvhd + trak)
    mdat = box(b"mdat", payloads)
    chunk = len(ftyp) + len(moov) + 8
    stco_at = moov.find(stco)
    moov = moov[:stco_at] + fullbox(b"stco", 0, 0, struct.pack(">II", 1, chunk)) + moov[stco_at + len(stco):]
    return ftyp + moov + mdat


def self_test():
    directory = tempfile.mkdtemp(prefix="duo-verify-")
    solid = os.path.join(directory, "solid.png")
    portrait = os.path.join(directory, "portrait.png")
    landscape = os.path.join(directory, "landscape.png")
    with open(solid, "wb") as handle:
        handle.write(png_image(100, 140, lambda x, y: 255))
    with open(portrait, "wb") as handle:
        handle.write(png_image(100, 140, lambda x, y: 0 if y < 40 else 255))
    with open(landscape, "wb") as handle:
        handle.write(png_image(140, 100, lambda x, y: 0 if x < 40 else 240))
    video = os.path.join(directory, "rotate.mp4")
    one_frame = os.path.join(directory, "still.mp4")
    with open(video, "wb") as handle:
        handle.write(build_test_mp4([
            (b"frame-a" * 400, 120, 0),
            (b"frame-b" * 400, 90, -30),
            (b"tail" * 10, 600 * 40, 0),
        ]))
    with open(one_frame, "wb") as handle:
        handle.write(build_test_mp4([(b"only" * 40, 100, 0), (b"only" * 40, 600 * 20, 0)]))
    with open(os.devnull, "w") as sink, contextlib.redirect_stderr(sink):
        assert check("png", solid) == 1
        assert check("png-landscape", portrait) == 1
        assert check("png-portrait", landscape) == 1
        assert check("png-portrait", portrait, (1398, 2034)) == 1
        assert check("png-portrait", landscape, (140, 100)) == 0
        assert check("mp4", one_frame) == 1
        assert check("png", os.path.join(directory, "missing.png")) == 1
    assert check("png", portrait) == 0
    assert check("png-portrait", portrait, (100, 140)) == 0
    assert check("png-landscape", landscape, (140, 100)) == 0
    assert check("mp4", video) == 0
    rewritten = open(video, "rb").read()
    movie = parse_mp4(rewritten)
    assert len(movie["samples"]) == 2
    assert min(composition_times(movie["samples"])) >= 0
    assert len(distinct_payloads(movie["samples"])) == 2
    assert sum(sample["duration"] for sample in movie["samples"]) < 600 * 2
    print("check_capture self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    kinds = ("png", "png-portrait", "png-landscape", "mp4")
    if len(argv) < 2 or argv[0] not in kinds:
        print("usage: check_capture.py png|png-portrait|png-landscape|mp4 PATH [WIDTHxHEIGHT]", file=sys.stderr)
        return 2
    expect = None
    if len(argv) == 3:
        try:
            expect = parse_expect(argv[2])
        except ValueError as error:
            print(str(error), file=sys.stderr)
            return 2
    elif len(argv) != 2:
        print("usage: check_capture.py png|png-portrait|png-landscape|mp4 PATH [WIDTHxHEIGHT]", file=sys.stderr)
        return 2
    if argv[0] == "mp4" and expect is not None:
        print("mp4 does not take a size", file=sys.stderr)
        return 2
    return check(argv[0], argv[1], expect)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
