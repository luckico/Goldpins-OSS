#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that a packaged app is the edition it should be.

  tool/verify_edition.py store|full <.aab|.apk|.ipa|.pkg|.app|.zip|directory>

store (App Store, Google Play): the engine carries the store marker, never the full one, and no image that only
Nintendo Switch games use is bundled. full: the engine carries the full marker.
"""
import os
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

LIBRARY = re.compile(r"(^|/)(lib)?goldpins_engine(\.(dylib|so|dll))?$")
IMAGE = re.compile(r"/assets/(sprites|badges)/([^/]+)\.png$")
SPRITE_PACK = re.compile(r"/assets/sprites/sprites\.pak$")
SWITCH_IMAGE = re.compile(
    r"^(b_(80[89]|8[1-9]\d|9\d\d|1\d{3})(_.*|s|f|fs)?|b_.*_gmaxs?|b_25_8ps?|b_133_1ps?|bitem_(9[6-9]\d|\d{4,})|bitem_tr"
    r"|_ball(2[7-9]|3\d)|alpha.*|dyna|starter|sickfrostbite|ribbonmark.*|badge_(5[1-9]|60))$")


def parse_sprite_pack(data):
    """Return all sprite names stored in a GPSP v1 sprites.pak archive."""
    if len(data) < 12 or data[:4] != b"GPSP":
        raise ValueError("invalid sprites.pak magic header")
    version, count = struct.unpack_from("<II", data, 4)
    if version != 1:
        raise ValueError(f"unsupported sprites.pak version: {version}")
    names = []
    pos = 12
    for _ in range(count):
        (name_len,) = struct.unpack_from("<H", data, pos)
        pos += 2
        name = data[pos:pos + name_len].decode("utf-8")
        pos += name_len
        offset, length = struct.unpack_from("<II", data, pos)
        pos += 8
        if offset + length > len(data):
            raise ValueError(f"sprite {name!r} points past end of archive")
        names.append(name)
    return names


def files(path):
    """Yields (name, reader) for every file in an archive, installer package or folder."""
    if os.path.isdir(path):
        for root, _, names in os.walk(path):
            for n in names:
                full = os.path.join(root, n)
                if not os.path.islink(full):
                    norm = "/" + full.replace("\\", "/").lstrip("/")
                    yield norm, lambda f=full: open(f, "rb").read()
    elif zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as z:
            for n in z.namelist():
                yield "/" + n.replace("\\", "/").lstrip("/"), lambda f=n: z.read(f)
    elif path.endswith(".pkg"):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "pkg")
            subprocess.run(["pkgutil", "--expand-full", path, out], check=True)
            yield from files(out)
    else:
        sys.exit(f"verify_edition: cannot read {path}")


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("store", "full"):
        sys.exit(__doc__)
    want, path = sys.argv[1], sys.argv[2]
    markers = {e: f"goldpins_edition_{e}".encode() for e in ("store", "full")}
    problems, libraries, images = [], 0, 0
    for name, read in files(path):
        if LIBRARY.search(name):
            data = read()
            libraries += 1
            found = [e for e, m in markers.items() if m in data]
            if found != [want]:
                problems.append(f"{name}: engine edition is {found or 'unknown'}, expected {want}")
        elif SPRITE_PACK.search(name):
            try:
                sprite_names = parse_sprite_pack(read())
            except Exception as exc:
                problems.append(f"{name}: {exc}")
                continue
            images += len(sprite_names)
            if want == "store":
                for sprite in sprite_names:
                    if SWITCH_IMAGE.match(sprite):
                        problems.append(f"{name}#{sprite}: only used by Nintendo Switch games")
        elif m := IMAGE.search(name):
            images += 1
            if want == "store" and SWITCH_IMAGE.match(m[2]):
                problems.append(f"{name}: only used by Nintendo Switch games")
    if not libraries:
        problems.append("no engine library found")
    if not images:
        problems.append("no images found")
    for p in problems[:20]:
        print("ERROR:", p, file=sys.stderr)
    if problems:
        sys.exit(f"verify_edition: {len(problems)} problem(s) in {path}")
    print(f"OK   {want} edition: {libraries} engine librar{'y' if libraries == 1 else 'ies'}, {images} images")


main()
