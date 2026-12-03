"""Check that imgdataopt decodes a PNG whose first row uses the Up filter."""

import struct
import subprocess
import sys
import zlib

imgdataopt, workdir = sys.argv[1:]
width, height = 4, 3
pixels = [[10, 20, 30, 40], [11, 22, 33, 44], [0, 255, 128, 7]]


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))


# Filter 2 (Up) for every row. In the first row, Up adds nothing.
raw = bytes([2]) + bytes(pixels[0])
for prev, row in zip(pixels, pixels[1:]):
    raw += bytes([2]) + bytes((r - p) & 255 for r, p in zip(row, prev))
png = (
    b"\x89PNG\r\n\x1a\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(raw))
    + chunk(b"IEND", b"")
)
with open(workdir + "/in.png", "wb") as f:
    f.write(png)
subprocess.run([imgdataopt, workdir + "/in.png", workdir + "/out.pgm"], check=True)
with open(workdir + "/out.pgm", "rb") as f:
    data = f.read()
expected = b"".join(bytes(row) for row in pixels)
actual = data[-len(expected):]
if actual != expected:
    sys.exit("imgdataopt decoded %r, expected %r" % (list(actual), list(expected)))
print("ok")
