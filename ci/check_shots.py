#!/usr/bin/env python3
"""A picture that is missing, tiny, blank, or the same as another one fails the build.

Reads the PNG header itself: the CI image has no ImageMagick, and pulling in a library
for four numbers is not worth a dependency. A solid-colour screen compresses to almost
nothing, so bytes-per-pixel is the blank check.
"""
import hashlib
import os
import struct
import sys

EXPECTED = [
    "01-chat", "02-files", "03-search", "04-sidebar", "05-more", "06-court", "07-room",
    "08-notif", "09-skills-ar", "10-skills-en", "11-themes", "12-theme-applied", "13-widget", "15-message-menu", "16-settings", "17-offline-open", "18-offline-queued", "19-offline-sent",
    "20-md-en-reply", "21-slash-list", "22-emoji-picker", "23-emoji-search", "24-token-counter", "25-voice-before", "28-voice-ready", "29-voice-deleted",
]

# A drawn phone screen of this app lands around 0.06-0.10 bytes per pixel; one flat colour
# lands under 0.01.
MIN_BYTES_PER_PIXEL = 0.02

# 13-widget is the widget itself, drawn at widget size, not a phone screen.
MIN_SIZE = {"13-widget": (400, 200)}
PHONE_MIN = (400, 800)

# Two pictures that are the same image on purpose. Deleting the downloaded voice puts the row
# back exactly as it looked before it was downloaded, «نزّل» and all, so 25 and 29 are meant to
# match. Every other pair of identical pictures is the walk photographing one screen twice, and
# that still fails: run 48062887364 failed on this pair before the exception existed.
ALLOWED_SAME = [frozenset(("25-voice-before", "29-voice-deleted"))]


def png_size(path):
    """Width and height from the IHDR chunk, without decoding the image."""
    with open(path, "rb") as f:
        head = f.read(24)
    if len(head) < 24 or head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        raise ValueError("not a PNG")
    w, h = struct.unpack(">II", head[16:24])
    return w, h


def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 16), b""):
            h.update(block)
    return h.hexdigest()


def main(folder):
    problems = []
    seen = {}
    hashes = {}
    for name in EXPECTED:
        path = os.path.join(folder, name + ".png")
        if not os.path.exists(path):
            problems.append(f"{name}: missing")
            continue
        size = os.path.getsize(path)
        # The flat floor is for a phone screen. The widget is drawn at widget size, so the same
        # drawing is a fraction of the bytes: 13-widget came in at 17,682 bytes and failed this
        # floor while being a perfectly drawn widget (run 48065122670). Its own size check and the
        # bytes-per-pixel check below are what guard it.
        if name not in MIN_SIZE and size < 20000:
            problems.append(f"{name}: only {size} bytes")
        try:
            w, h = png_size(path)
        except ValueError as e:
            problems.append(f"{name}: {e}")
            continue
        min_w, min_h = MIN_SIZE.get(name, PHONE_MIN)
        if w < min_w or h < min_h:
            problems.append(f"{name}: {w}x{h} is smaller than {min_w}x{min_h}")
            continue
        per_pixel = size / float(w * h)
        if per_pixel < MIN_BYTES_PER_PIXEL:
            problems.append(f"{name}: blank or one colour ({per_pixel:.4f} bytes per pixel)")
        seen[name] = size
        hashes[name] = digest(path)
    by_hash = {}
    for name, h in hashes.items():
        by_hash.setdefault(h, []).append(name)
    for names in by_hash.values():
        if len(names) < 2 or frozenset(names) in ALLOWED_SAME:
            continue
        problems.append("the same image for " + " and ".join(sorted(names)))
    for line in problems:
        print("FAIL " + line)
    if problems:
        return 1
    print(f"ok: {len(seen)} pictures, all drawn")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "screenshots"))
