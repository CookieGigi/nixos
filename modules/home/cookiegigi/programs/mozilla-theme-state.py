#!/usr/bin/env python3
"""Ensure a side-loaded Catppuccin theme is the active one (Firefox/Thunderbird).

Neither app has a preference that can enable a side-loaded theme: a
profile-extensions XPI installs as userDisabled, and the enabled state
lives in two runtime files that startup reconciles against each other:

  - <profile>/extensions.json        (AddonDatabase)
  - <profile>/addonStartup.json.lz4  (XPIStates, mozLz4-compressed JSON)

Selecting a theme in the UI is equivalent to setting, in BOTH files:
the theme enabled/active with userDisabled=false, and every other theme
(notably default-theme@mozilla.org) disabled with userDisabled=true.
Missing `userDisabled: true` on the default theme lets its bootstrap run
last at startup and it silently wins the rendering.

Usage: mozilla-theme-state.py ensure <profile-dir> <theme-id>
"""

import json
import os
import struct
import sys

MAGIC = b"mozLz40\0"


def lz4_block_decode(data):
    out = bytearray()
    i = 0
    n = len(data)
    while i < n:
        token = data[i]
        i += 1
        lit_len = token >> 4
        if lit_len == 15:
            while True:
                b = data[i]
                i += 1
                lit_len += b
                if b != 255:
                    break
        out += data[i : i + lit_len]
        i += lit_len
        if i >= n:
            break
        offset = data[i] | (data[i + 1] << 8)
        i += 2
        match_len = (token & 0xF) + 4
        if (token & 0xF) == 15:
            while True:
                b = data[i]
                i += 1
                match_len += b
                if b != 255:
                    break
        start = len(out) - offset
        for k in range(match_len):
            out.append(out[start + k])
    return bytes(out)


def lz4_block_encode_literal(src):
    """Encode as pure literals: a valid LZ4 block, just uncompressed.

    Must be a single sequence: in the block format every sequence except
    the last ends with a match part, so decoders expect literals to be
    followed by an offset once mid-block. One token covering the whole
    payload is therefore the only valid all-literal encoding.
    """
    out = bytearray()
    lit_len = len(src)
    if lit_len < 15:
        out.append(lit_len << 4)
    else:
        out.append(0xF0)
        rem = lit_len - 15
        while rem >= 255:
            out.append(255)
            rem -= 255
        out.append(rem)
    out += src
    return bytes(out)


def fix_extensions_json(path, theme_id):
    with open(path) as f:
        d = json.load(f)
    changed = False
    for a in d.get("addons", []):
        if a["id"] == theme_id:
            want = {"active": True, "userDisabled": False, "seen": True}
        elif a.get("type") == "theme":
            # every other theme steps aside, mirroring what a UI theme
            # selection does (including the built-in default)
            want = {"active": False, "userDisabled": True}
        else:
            continue
        for k, v in want.items():
            if a.get(k) != v:
                a[k] = v
                changed = True
    if changed:
        with open(path, "w") as f:
            json.dump(d, f)
    return changed


def fix_xpi_states(path, theme_id):
    with open(path, "rb") as f:
        blob = f.read()
    assert blob[:8] == MAGIC, f"{path}: not a mozLz40 file"
    size = struct.unpack("<I", blob[8:12])[0]
    data = json.loads(lz4_block_decode(blob[12:]))
    changed = False
    for loc in data.values():
        for aid, entry in (loc.get("addons") or {}).items():
            if not isinstance(entry, dict) or entry.get("type") != "theme":
                continue
            want = aid == theme_id
            if entry.get("enabled") is not want:
                entry["enabled"] = want
                changed = True
    if changed:
        text = json.dumps(data).encode()
        with open(path, "wb") as f:
            f.write(MAGIC)
            f.write(struct.pack("<I", len(text)))
            f.write(lz4_block_encode_literal(text))
    return changed


def main():
    if len(sys.argv) != 4 or sys.argv[1] != "ensure":
        print(__doc__)
        return 1
    _, _, profile, theme_id = sys.argv
    if os.path.lexists(os.path.join(profile, "lock")):
        # On Linux the lock is a symlink whose target is an address string
        # (e.g. 127.0.0.1:+12345), never a real file, so os.path.exists()
        # would follow it and miss the running instance.
        print(
            f"mozilla-theme-state: the application appears to be running on {profile};"
            " close it and re-run the activation for the theme state to stick"
        )
        return 0
    epath = os.path.join(profile, "extensions.json")
    spath = os.path.join(profile, "addonStartup.json.lz4")
    if not os.path.exists(epath):
        # Fresh profile: the XPI side-loads on the application's first start
        # and lands disabled; the next activation fixes the state.
        print(f"mozilla-theme-state: {epath} missing, nothing to do yet")
        return 0
    c1 = fix_extensions_json(epath, theme_id)
    c2 = fix_xpi_states(spath, theme_id) if os.path.exists(spath) else False
    print(f"mozilla-theme-state: extensions.json {'fixed' if c1 else 'ok'}, "
          f"addonStartup.json.lz4 {'fixed' if c2 else 'ok'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
