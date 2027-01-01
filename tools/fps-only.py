#!/usr/bin/python3
"""Makes Moonlight's stats show just "30 FPS". Usage: fps-only.py <original> <result>. The other lines become empty texts."""
import sys
b = open(sys.argv[1], "rb").read()
def put(old, new):
    global b
    assert b.count(old + b"\0") == 1, old
    b = b.replace(old + b"\0", new + b"\0" * (len(old) + 1 - len(new)))
put(b"Video stream: %dx%d %.2f FPS (Codec: %s)\n", b"")
put(b"Incoming frame rate from network: %.2f FPS\nDecoding frame rate: %.2f FPS\nRendering frame rate: %.2f FPS\n", b"%.0f FPS")
put(b"Host processing latency min/max/average: %.1f/%.1f/%.1f ms\n", b"")
i = b.index(b"Frames dropped by your network connection: %.2f%%\n"); put(b[i:b.index(b"\0", i)], b"")
open(sys.argv[2], "wb").write(b)
