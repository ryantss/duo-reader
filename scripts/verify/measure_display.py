#!/usr/bin/env python3
"""Derive the simctl screenshot size from a hinge posture document.

`hinge posture --json` reports the panel that hosts the UI, its native pixel
size, and its rotation. simctl writes the framebuffer after that rotation, so
a 90 or 270 degree panel comes out with the axes swapped. The physical
1878x2670 panel is not this number.
"""

import json
import sys


def screenshot_size(width, height, rotation):
    digits = "".join(ch for ch in str(rotation or "") if ch.isdigit())
    if digits in ("90", "270"):
        return height, width
    return width, height


def measure(data):
    displays = data.get("displays") or []
    name = data.get("activeDisplay") or ""
    chosen = None
    for item in displays:
        if name and item.get("name") == name:
            chosen = item
            break
    if chosen is None:
        for item in displays:
            if item.get("active"):
                chosen = item
                break
    if chosen is None:
        raise ValueError("posture names no active display")
    size = chosen.get("size") or []
    if len(size) != 2:
        raise ValueError("active display has no size")
    native_width = int(size[0])
    native_height = int(size[1])
    if native_width <= 0 or native_height <= 0:
        raise ValueError("active display size is empty")
    width, height = screenshot_size(native_width, native_height, chosen.get("rotation"))
    return {
        "orientation": data.get("orientation") or "",
        "display": chosen.get("name") or "",
        "rotation": str(chosen.get("rotation") or ""),
        "native_width": native_width,
        "native_height": native_height,
        "width": width,
        "height": height,
    }


def load(path):
    with open(path, "rb") as handle:
        raw = handle.read().decode("utf-8")
    start = raw.find("{")
    if start < 0:
        raise ValueError("posture output has no JSON object")
    return json.loads(raw[start:])


def format_row(measured):
    return "{0}\t{1}\t{2}\t{3}x{4}\t{5}x{6}".format(
        measured["orientation"],
        measured["display"],
        measured["rotation"],
        measured["native_width"],
        measured["native_height"],
        measured["width"],
        measured["height"],
    )


def self_test():
    # hinge 0.3.1 README, device orientation portrait: the inner panel is
    # 2007x2853 mounted at rot90, and simctl's screenshot of it is 2853x2007.
    portrait = measure({
        "orientation": "portrait",
        "activeDisplay": "LCD-1",
        "displays": [
            {"name": "LCD", "active": False, "rotation": "rot0", "size": [1398, 2034]},
            {"name": "LCD-1", "active": True, "rotation": "rot90", "size": [2007, 2853]},
        ],
    })
    assert (portrait["width"], portrait["height"]) == (2853, 2007), portrait
    assert portrait["display"] == "LCD-1"
    assert portrait["orientation"] == "portrait"
    landscape = measure({
        "orientation": "landscape-left",
        "activeDisplay": "LCD-1",
        "displays": [
            {"name": "LCD-1", "active": True, "rotation": "rot0", "size": [2007, 2853]},
        ],
    })
    assert (landscape["width"], landscape["height"]) == (2007, 2853), landscape
    turned = measure({
        "orientation": "landscape-right",
        "activeDisplay": "LCD-1",
        "displays": [
            {"name": "LCD-1", "active": True, "rotation": "rot270", "size": [2853, 2007]},
        ],
    })
    assert (turned["width"], turned["height"]) == (2007, 2853), turned
    try:
        measure({"orientation": "portrait", "activeDisplay": "LCD-1", "displays": []})
    except ValueError:
        pass
    else:
        raise AssertionError("missing display was accepted")
    print("measure_display self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    if len(argv) != 1:
        print("usage: measure_display.py POSTURE.json", file=sys.stderr)
        return 2
    try:
        print(format_row(measure(load(argv[0]))))
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print("could not measure the active display: {0}".format(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
