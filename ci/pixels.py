#!/usr/bin/env python3
"""Read a PNG with the standard library only, and answer two questions about its pixels.

    pixels.py mean_luma <a.png>          -> prints the mean luma (0-255) of the picture
    pixels.py changed <a.png> <b.png>    -> prints "changed=<n> of <total> (<pct>%)"

The audit needs both numbers to judge a frame that no word can prove: a dark frame is dark, and a
repaint frame changed the picture. Both are read from the pixels, not from a filename or a claim.

A 16-bit channel is read from its high byte: the questions are whether the screen is dark and whether
the picture changed, and the coarse value answers both. Exit status is 1 when the file cannot be read
at all, so a broken read is never mistaken for a dark screen or a repainted one.
"""
import struct
import sys
import zlib


def read_png(path):
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("not a png: %s" % path)
    pos = 8
    idat = b""
    width = height = bit = colour = interlace = None
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, bit, colour, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
        pos += 12 + length
    if bit not in (8, 16) or interlace != 0 or colour not in (2, 6):
        raise SystemExit("unsupported png: bit=%s colour=%s interlace=%s" % (bit, colour, interlace))
    step = bit // 8
    channels = 3 if colour == 2 else 4
    bpp = channels * step
    raw = zlib.decompress(idat)
    stride = width * bpp
    pixels = bytearray(width * height * bpp)
    previous = bytearray(stride)
    at = 0
    for y in range(height):
        filter_type = raw[at]
        at += 1
        line = bytearray(raw[at:at + stride])
        at += stride
        if filter_type == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                line[i] = (line[i] + previous[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + previous[i]) >> 1)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                up = previous[i]
                upleft = previous[i - bpp] if i >= bpp else 0
                pa = abs(up - upleft)
                pb = abs(left - upleft)
                pc = abs(left + up - 2 * upleft)
                pred = left if (pa <= pb and pa <= pc) else (up if pb <= pc else upleft)
                line[i] = (line[i] + pred) & 0xFF
        elif filter_type != 0:
            raise SystemExit("bad png filter %d on row %d" % (filter_type, y))
        pixels[y * stride:(y + 1) * stride] = line
        previous = line
    return width, height, bpp, step, pixels


def mean_luma(path):
    width, height, bpp, step, pixels = read_png(path)
    total = 0
    for i in range(0, len(pixels), bpp):
        total += (299 * pixels[i] + 587 * pixels[i + step] + 114 * pixels[i + 2 * step]) // 1000
    count = width * height
    return total / count if count else 0.0


def changed(first, second):
    wa, ha, ba, sa, pa = read_png(first)
    wb, hb, bb, sb, pb = read_png(second)
    if (wa, ha) != (wb, hb):
        return None, None, None, "the two pictures are %dx%d and %dx%d, so they cannot be compared" % (wa, ha, wb, hb)
    if ba != bb or sa != sb:
        return None, None, None, "the two pictures have different pixel formats, so they cannot be compared"
    total = wa * ha
    different = 0
    for i in range(0, len(pa), ba):
        if pa[i] != pb[i] or pa[i + sa] != pb[i + sa] or pa[i + 2 * sa] != pb[i + 2 * sa]:
            different += 1
    return different, total, (100.0 * different / total if total else 0.0), None


def main(argv):
    if len(argv) >= 3 and argv[1] == "mean_luma":
        print("%.1f" % mean_luma(argv[2]))
        return 0
    if len(argv) >= 4 and argv[1] == "changed":
        different, total, percent, error = changed(argv[2], argv[3])
        if error:
            print("::error::" + error)
            return 1
        print("changed=%d of %d (%.1f%%)" % (different, total, percent))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
