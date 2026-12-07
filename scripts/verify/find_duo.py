#!/usr/bin/env python3
"""Print the available iPhone Duo simulator on iOS 27.1.

Output is one tab-separated line: udid, name, runtime, state.
Exits 1 when that simulator is not available.
"""

import json
import subprocess
import sys


def runtime_is_ios_27_1(key):
    return key.endswith("iOS-27-1") or key.endswith("iOS 27.1")


def select(devices_by_runtime):
    matches = []
    for runtime, devices in devices_by_runtime.items():
        if not runtime_is_ios_27_1(runtime):
            continue
        for device in devices:
            if device.get("name") != "iPhone Duo":
                continue
            if not device.get("isAvailable", True):
                continue
            matches.append(
                {
                    "udid": device["udid"],
                    "name": device["name"],
                    "runtime": runtime,
                    "state": device.get("state", "Shutdown"),
                }
            )
    if not matches:
        return None
    booted = [device for device in matches if device["state"] == "Booted"]
    if len(booted) > 1:
        raise RuntimeError("more than one booted iPhone Duo on iOS 27.1")
    if booted:
        return booted[0]
    matches.sort(key=lambda device: device["udid"])
    return matches[0]


def self_test():
    duo = {
        "udid": "DUO-271",
        "name": "iPhone Duo",
        "isAvailable": True,
        "state": "Shutdown",
    }
    other = {
        "udid": "PHONE-271",
        "name": "iPhone 18 Pro",
        "isAvailable": True,
        "state": "Booted",
    }
    hidden = {
        "udid": "DUO-HIDDEN",
        "name": "iPhone Duo",
        "isAvailable": False,
        "state": "Shutdown",
    }
    chosen = select(
        {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [other, duo, hidden],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
                {
                    "udid": "DUO-272",
                    "name": "iPhone Duo",
                    "isAvailable": True,
                    "state": "Booted",
                }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-10": [
                {
                    "udid": "DUO-2710",
                    "name": "iPhone Duo",
                    "isAvailable": True,
                    "state": "Booted",
                }
            ],
        }
    )
    assert chosen["udid"] == "DUO-271", chosen
    booted = select(
        {
            "iOS 27.1": [
                dict(duo, state="Shutdown", udid="B"),
                dict(duo, state="Booted", udid="A"),
            ]
        }
    )
    assert booted["udid"] == "A", booted
    assert select({"iOS 27.2": [duo]}) is None
    assert select({"iOS 27.1": [other]}) is None
    try:
        select(
            {
                "iOS 27.1": [
                    dict(duo, state="Booted", udid="A"),
                    dict(duo, state="Booted", udid="B"),
                ]
            }
        )
    except RuntimeError:
        pass
    else:
        raise AssertionError("two booted devices should fail")
    print("find_duo self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    raw = subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"]
    )
    payload = json.loads(raw)
    try:
        chosen = select(payload.get("devices", {}))
    except RuntimeError as error:
        print(error, file=sys.stderr)
        return 1
    if chosen is None:
        print("no available iPhone Duo simulator on iOS 27.1", file=sys.stderr)
        return 1
    print(
        "{udid}\t{name}\t{runtime}\t{state}".format(**chosen)
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
