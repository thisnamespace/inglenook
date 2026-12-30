"""Stands in for macOS's sips in test_company_logos.py, where there may be no Mac: PNG only, and the nearest pixel.
With "-t" it stands in for Quick Look's qlmanage: a square of ink for any SVG, once it has looked at what it was given."""
import importlib.util
import pathlib
import struct
import sys
import zlib

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("logos", pathlib.Path(__file__).resolve().parent.parent / "fetch-company-logos.py")
logos = importlib.util.module_from_spec(spec)
spec.loader.exec_module(logos)


def png(width, height, rgba, extra=b""):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    rows = b"".join(b"\0" + rgba[y * width * 4:(y + 1) * width * 4] for y in range(height))
    return logos.PNG + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)) + extra + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def main(arguments):
    if "-t" in arguments:
        source, side = pathlib.Path(arguments[-1]), int(arguments[arguments.index("-s") + 1])
        text = source.read_text()
        if "http" in text.replace("http://www.w3.org/", "") or "script" in text or 'width="%d"' % side not in text:
            sys.exit("This shouldn't have been drawn: " + text)
        ink = b"\x14\x28\x3c\xff" * (side // 2) + b"\xff" * 4 * (side - side // 2)
        (pathlib.Path(arguments[arguments.index("-o") + 1]) / (source.name + ".png")).write_bytes(png(side, side, ink * side))
        return
    source = pathlib.Path(arguments[-1] if "-g" in arguments else arguments[-3])
    data = source.read_bytes()
    if not data.startswith(logos.PNG) or len(data) < 40:
        print("Error: not a picture", file=sys.stderr)
        return
    width, height = struct.unpack(">II", data[16:24])
    if "-g" in arguments:
        print("%s\n  pixelWidth: %d\n  pixelHeight: %d" % (source, width, height))
        return
    logos.SIDE = 5_000
    width, height, rgba = logos.pixels(data)
    if "-Z" in arguments:
        most = int(arguments[arguments.index("-Z") + 1])
        wide, high = max(1, width * most // max(width, height)), max(1, height * most // max(width, height))
        rgba = b"".join(rgba[(y * height // high * width + x * width // wide) * 4:][:4] for y in range(high) for x in range(wide))
        width, height = wide, high
    pathlib.Path(arguments[-1]).write_bytes(png(width, height, rgba))


if __name__ == "__main__":
    main(sys.argv[1:])
