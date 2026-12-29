#!/usr/bin/env python3
"""Writes the update manifest the Android client reads to find a newer build.

    python3 tool/update_manifest.py --version 2.0.17 --dir /opt/data/downloads

The directory is where the split APKs live (yamabiko-android-<abi>-<version>.apk);
the manifest it writes there is yamabiko-android-update.json, served as
https://dl.1122275.xyz/yamabiko-android-update.json (kUpdateManifestUrl in
lib/update.dart).
"""
import argparse
import hashlib
import json
import os
import sys
import time

ABIS = ["arm64-v8a", "armeabi-v7a", "x86_64"]
BASE = "https://dl.1122275.xyz"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--dir", required=True)
    ap.add_argument("--notes", default="")
    ap.add_argument("--base", default=BASE)
    a = ap.parse_args()

    apks = {}
    for abi in ABIS:
        name = f"yamabiko-android-{abi}-{a.version}.apk"
        path = os.path.join(a.dir, name)
        if not os.path.isfile(path):
            print(f"missing: {path}", file=sys.stderr)
            return 1
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        apks[abi] = {
            "url": f"{a.base}/{name}",
            "size": os.path.getsize(path),
            "sha256": h.hexdigest(),
        }

    manifest = {
        "version": a.version,
        "notes": a.notes,
        "publishedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "apks": apks,
    }
    out = os.path.join(a.dir, "yamabiko-android-update.json")
    with open(out, "w") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
