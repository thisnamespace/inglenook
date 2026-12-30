#!/usr/bin/env python3
"""Gets the company logos that come with your own builds of Inglenook, so the phone asks nobody. Run on a Mac.

  python3 scripts/fetch-company-logos.py          the logos that are missing
  python3 scripts/fetch-company-logos.py --again  the whole list over; an old one stays until a new one comes

It goes through the fixed list in Sources/InglenookCore/Money/KnownPlacesList.swift, the same for everyone, and asks
each company's own site for the icon it puts there to be shown small. The rules are the app's own (LogoHunt.swift,
CompanyLogos.swift and ShopAddress.swift; change them together): https only, the company's own site only, redirects
followed only within it, limits on size, one site at a time with a pause between requests, and no cookies. A site that
says no is left alone, and isn't asked again without --again.

Each picture is drawn again as a small PNG on white, holding pixels and nothing else, and saved as
CompanyLogos/<id>.png. The id is the company's web address on the list. Git ignores that folder, project.yml copies it
into the app, and scripts/testflight.sh won't archive with it there unless told to: the logos belong to their companies.

To leave some out, put their ids in Config/logos-leave-out.txt, one to a line, which git ignores too. "#" starts a note.
Look the set over in the app with "-InglenookUITestMode -InglenookOpenSettings bundledlogos" (a Debug build).
"""
import argparse
import html.parser
import http.client
import json
import os
import pathlib
import re
import shutil
import ssl
import struct
import subprocess
import sys
import tempfile
import time
import urllib.parse
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIST = ROOT / "Sources/InglenookCore/Money/KnownPlacesList.swift"
LEAVE_OUT = ROOT / "Config/logos-leave-out.txt"
FOLDER = ROOT / "CompanyLogos"
# Which sites said no. Losing it only means they are asked once more.
REFUSED = ROOT / "build/company-logos-refused.txt"

# Says what is asking, and where its maker can be reached: the app's own public contact.
USER_AGENT = "Inglenook-logo-script/1 (https://github.com/thisnamespace/inglenook/issues)"
SIDE = 128
GOOD = 120
LEAST = 48
MOST_SIDE = 4_096
MOST_BYTES = {"picture": 1_000_000, "page": 400_000, "manifest": 100_000}
ACCEPT = {
    "picture": "image/png, image/jpeg, image/webp, image/x-icon",
    "page": "text/html",
    "manifest": "application/manifest+json, application/json",
}
MOST_STEPS = 6
MOST_REDIRECTS = 4
MOST_CHARACTERS = 2_000
PAUSE = 1.0
TIMEOUT = 15
# However slowly it comes, one answer takes about this long at most.
LONGEST = 45
# So many sites in a row with no answer at all, and it is the connection and not them.
GIVES_UP_AFTER = 8
REFUSALS = {401, 403, 407, 429, 451, 503}
SECOND_LEVEL = {"co", "com", "org", "net", "gov", "ac", "edu", "ltd", "plc", "me", "or", "ne"}
SIGN_IN = {"login", "log-in", "signin", "sign-in", "account", "captcha", "challenge"}
NAME = re.compile(r"[a-z0-9-]+(\.[a-z0-9-]+)+")
PNG = b"\x89PNG\r\n\x1a\n"


# --- The list

def places(text):
    """(name, id) for each company in KnownPlacesList.swift, in its own order."""
    table = text.split('static let table = """', 1)[1].split('"""', 1)[0]
    found = []
    for line in table.splitlines():
        parts = [part.strip() for part in line.split("|")]
        if len(parts) != 4:
            continue
        if not NAME.fullmatch(parts[1]):
            raise ValueError("Not a web address in the list: " + parts[1])
        found.append((parts[0], parts[1]))
    if not found:
        raise ValueError("The list of companies couldn't be read.")
    return found


def ids_in(path):
    """The ids in a text file, one to a line, without its notes."""
    if not path.exists():
        return set()
    lines = path.read_text(encoding="utf-8").splitlines()
    return {line.split("#", 1)[0].strip().lower() for line in lines} - {""}


# --- Addresses (ShopAddress.swift)

def site_of(host):
    parts = host.lower().split(".")
    if len(parts) <= 2:
        return ".".join(parts)
    two_part = len(parts[-1]) == 2 and parts[-2] in SECOND_LEVEL
    return ".".join(parts[-3 if two_part else -2:])


def own(text, base, domain, upgrades=False):
    """The whole address, when it is https and on this company's own site, or None."""
    try:
        text = text.strip().replace(" ", "%20")
        if not text or len(text) > MOST_CHARACTERS:
            return None
        parts = urllib.parse.urlsplit(urllib.parse.urljoin(base, text))
        scheme, host, port = parts.scheme.lower(), (parts.hostname or "").lower(), parts.port
        if upgrades and scheme == "http":
            scheme, port = "https", None if port == 80 else port
        if scheme != "https" or port not in (None, 443) or parts.username is not None or parts.password is not None:
            return None
        if not NAME.fullmatch(host) or site_of(host) != domain:
            return None
        path = urllib.parse.quote(parts.path or "/", safe="/%:@!$&'()*+,;=~-._")
        query = urllib.parse.quote(parts.query, safe="/%:@!$&'()*+,;=~-._?")
        return urllib.parse.urlunsplit(("https", host, path, query, ""))
    except ValueError:
        return None


def redirected(location, url, domain):
    """Where a redirect leads: only elsewhere on the same site, and never to a page to sign in at."""
    after = own(location, url, domain)
    if after is None or after == url:
        return None
    folders = {part.split(".")[0] for part in urllib.parse.urlsplit(after).path.lower().split("/")}
    return None if folders & SIGN_IN else after


# --- One request

class Refused(Exception):
    """The site doesn't want to be asked."""


class NotThere(Exception):
    """Nothing there, or it leads to another site."""


class NoAnswer(Exception):
    """No answer from that name."""

    def __init__(self, why=None, certificate=False):
        super().__init__(str(why or ""))
        self.certificate = certificate


class TimedOut(NoAnswer):
    pass


class Web:
    """Asks for one address at a time. `connect` is given a host, and a test's leads to a server on this computer."""

    def __init__(self, connect=None, pause=PAUSE):
        trusted = ssl.create_default_context()
        self.connect = connect or (lambda host: http.client.HTTPSConnection(host, timeout=TIMEOUT, context=trusted))
        self.pause = pause
        self.last = None

    def get(self, url, want, domain):
        """(bytes, kind, where it was in the end, whether it was cut short)."""
        for _ in range(MOST_REDIRECTS + 1):
            # Checked at the last moment too, whoever made the address.
            if own(url, url, domain) != url:
                raise NotThere()
            if self.last is not None:
                time.sleep(max(0.0, self.last + self.pause - time.monotonic()))
            try:
                moved, answer = self.once(url, want)
            finally:
                self.last = time.monotonic()
            if moved is None:
                return answer
            url = redirected(moved, url, domain)
            if url is None:
                raise NotThere()
        raise NotThere()

    def once(self, url, want):
        parts, most, began = urllib.parse.urlsplit(url), MOST_BYTES[want], time.monotonic()
        connection = self.connect(parts.netloc)
        try:
            connection.request("GET", parts.path + ("?" + parts.query if parts.query else ""), headers={
                "Host": parts.netloc, "User-Agent": USER_AGENT, "Accept": ACCEPT[want], "Accept-Language": "en-GB",
                "Accept-Encoding": "identity", "Connection": "close"})
            answer = connection.getresponse()
            place = answer.getheader("Location")
            if 300 <= answer.status < 400 and place:
                return place, None
            if answer.status in REFUSALS:
                raise Refused()
            if not 200 <= answer.status < 300:
                raise NotThere()
            data = b""
            while len(data) < most:
                if time.monotonic() - began > LONGEST:
                    raise TimedOut("too slow")
                piece = answer.read(min(8_192, most - len(data)))
                if not piece:
                    break
                data += piece
            cut = len(data) >= most
            if answer.length and not cut:
                raise NoAnswer("only part of it came")
            if (answer.getheader("Content-Encoding") or "identity").lower() in ("gzip", "x-gzip"):
                # Sent packed though it was asked not to be.
                try:
                    data = zlib.decompressobj(47).decompress(data, most)
                except zlib.error:
                    raise NotThere() from None
                cut = cut or len(data) >= most
            return None, (data, (answer.getheader("Content-Type") or "").lower(), url, cut)
        except ssl.SSLCertVerificationError as error:
            raise NoAnswer(error, certificate=True) from None
        except TimeoutError as error:
            raise TimedOut(error) from None
        except (OSError, http.client.HTTPException) as error:
            raise (TimedOut if "timed out" in str(error) else NoAnswer)(error) from None
        finally:
            connection.close()


# --- Where to look (LogoHunt.swift)

def largest(sizes):
    """The largest in "16x16 32x32"."""
    found = [int(match.group()) for match in (re.match(r"[0-9]{1,6}", size) for size in str(sizes or "").split()) if match]
    return max(found) if found else None


class Links(html.parser.HTMLParser):
    """The link tags of a page, and nothing else of it."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.found = []

    def handle_starttag(self, tag, attrs):
        if tag == "link":
            self.found.append({name: value or "" for name, value in attrs})


class Hunt:
    def __init__(self, domain):
        self.domain = domain
        self.asked, self.steps, self.best = set(), 0, 0
        self.start("www." + domain)

    def start(self, host):
        self.host, self.asked_for_page = host, False
        self.waiting = [(self.address("/apple-touch-icon.png"), "picture")]

    def address(self, path):
        return "https://" + self.host + path

    def next(self):
        """What to ask for next, or None when there is a good one or nowhere left to look."""
        while self.best < GOOD and self.steps < MOST_STEPS:
            if not self.waiting and not self.asked_for_page:
                self.asked_for_page = True
                self.waiting = [(self.address("/"), "page")]
            if not self.waiting:
                return None
            step = self.waiting.pop(0)
            if step[0] in self.asked:
                continue
            self.asked.add(step[0])
            self.steps += 1
            return step
        return None

    def tries_without_www(self):
        if self.host == self.domain:
            return False
        self.start(self.domain)
        return True

    def picture(self, text, page):
        url = own(text, page, self.domain, upgrades=True)
        return None if url is None or urllib.parse.urlsplit(url).path.lower().endswith((".svg", ".ico")) else url

    def read_page(self, data, at):
        links = Links()
        try:
            links.feed(data.decode("utf-8", "replace"))
        except (AssertionError, ValueError):
            # A page no browser would mind. What was read before the slip still counts.
            pass
        icons, manifest = [], None
        for link in links.found:
            kinds = set(link.get("rel", "").lower().split())
            url = self.picture(link.get("href", ""), at)
            if url is None:
                continue
            if "manifest" in kinds:
                manifest = manifest or url
            elif kinds & {"apple-touch-icon", "apple-touch-icon-precomposed"}:
                # The size Apple asks for, where it isn't said.
                icons.append((url, largest(link.get("sizes")) or 180))
            elif "icon" in kinds and "svg" not in link.get("type", "").lower():
                icons.append((url, largest(link.get("sizes")) or LEAST))
        self.add(icons)
        if manifest and not any(side >= GOOD for _, side in icons):
            self.waiting.append((manifest, "manifest"))
        favicon = own("/favicon.ico", at, self.domain)
        if favicon:
            self.waiting.append((favicon, "picture"))

    def read_manifest(self, data, at):
        try:
            given = json.loads(data)
        except (ValueError, RecursionError):
            return
        listed = given.get("icons") if isinstance(given, dict) else None
        icons = []
        for icon in (listed if isinstance(listed, list) else [])[:40]:
            if not isinstance(icon, dict) or not isinstance(icon.get("src"), str):
                continue
            # One cut to a shape, or of one colour, isn't how the company shows it.
            if "any" not in str(icon.get("purpose") or "any").lower().split() or "svg" in str(icon.get("type")).lower():
                continue
            url = self.picture(icon["src"], at)
            if url:
                icons.append((url, largest(icon.get("sizes")) or LEAST))
        self.add(icons)

    def add(self, icons):
        """The two most likely to do, first: the smallest that is large enough, then the largest."""
        usable = [icon for icon in icons if icon[1] >= LEAST and icon[1] > self.best and icon[0] not in self.asked]
        ordered = sorted((i for i in usable if i[1] >= GOOD), key=lambda i: i[1]) + sorted((i for i in usable if i[1] < GOOD), key=lambda i: -i[1])
        chosen = []
        for url, _ in ordered:
            if len(chosen) < 2 and (url, "picture") not in chosen:
                chosen.append((url, "picture"))
        self.waiting = chosen + self.waiting


# --- Drawing it again

def ending(data):
    """What kind of picture these bytes start as, or None. Never an SVG, which is made of instructions."""
    if data.startswith(b"\xff\xd8\xff"):
        return "jpg"
    if data.startswith(PNG):
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[4:8] == b"ftyp" and data[8:12] in (b"avif", b"avis", b"mif1"):
        return "avif"
    return "ico" if data.startswith(b"\0\0\1\0") else None


def largest_icon(data):
    """An icon file holds several sizes: the largest, as a PNG or as an icon file of its own."""
    if len(data) < 6:
        return None
    best = None
    for number in range(min(struct.unpack("<H", data[4:6])[0], 16)):
        entry = data[6 + number * 16:22 + number * 16]
        if len(entry) < 16:
            break
        wide, (size, start) = entry[0] or 256, struct.unpack("<II", entry[8:16])
        if size and start + size <= len(data) and (best is None or wide > best[0]):
            best = (wide, entry, data[start:start + size])
    if best is None:
        return None
    if best[2].startswith(PNG):
        return best[2]
    return struct.pack("<HHH", 0, 1, 1) + best[1][:12] + struct.pack("<I", 22) + best[2]


def pixels(png):
    """(width, height, RGBA bytes) of a small PNG."""
    if not png.startswith(PNG):
        raise ValueError("not a PNG")
    at, head, packed, palette, clear = 8, None, b"", b"", b""
    while at + 8 <= len(png):
        length, kind = struct.unpack(">I4s", png[at:at + 8])
        body = png[at + 8:at + 8 + length]
        at += 12 + length
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", body)
        elif kind == b"PLTE":
            palette = body
        elif kind == b"tRNS":
            clear = body
        elif kind == b"IDAT":
            packed += body
        elif kind == b"IEND":
            break
    if head is None:
        raise ValueError("no header")
    width, height, depth, colour, _, _, woven = head
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(colour)
    if channels is None or depth not in (1, 2, 4, 8, 16) or (depth < 8 and channels > 1) or woven:
        raise ValueError("not a PNG this can read")
    if not 0 < width <= SIDE or not 0 < height <= SIDE:
        raise ValueError("not small")
    line, step = (width * channels * depth + 7) // 8, max(1, channels * depth // 8)
    raw = zlib.decompressobj().decompress(packed, (line + 1) * height)
    if len(raw) != (line + 1) * height:
        raise ValueError("cut short")
    out, above = bytearray(), bytearray(line)
    for row in range(height):
        start = row * (line + 1)
        filtered, here = raw[start], bytearray(raw[start + 1:start + 1 + line])
        if filtered > 4:
            raise ValueError("unknown filter")
        for i in range(line):
            left, up, corner = here[i - step] if i >= step else 0, above[i], above[i - step] if i >= step else 0
            if filtered == 1:
                guess = left
            elif filtered == 2:
                guess = up
            elif filtered == 3:
                guess = (left + up) // 2
            elif filtered == 4:
                near = left + up - corner
                guess = min((abs(near - left), 0, left), (abs(near - up), 1, up), (abs(near - corner), 2, corner))[2]
            else:
                guess = 0
            here[i] = (here[i] + guess) & 255
        above = here
        # Each sample as it is written, and as 0 to 255.
        if depth == 8:
            said = list(here)
        elif depth == 16:
            said = [here[i] << 8 | here[i + 1] for i in range(0, line, 2)]
        else:
            said = [(here[i * depth // 8] >> (8 - depth - i * depth % 8)) & ((1 << depth) - 1) for i in range(width)]
        most = (1 << depth) - 1
        shown = said if depth == 8 else [(value * 255 + most // 2) // most for value in said]
        for i in range(0, width * channels, channels):
            if colour == 3:
                entry = palette[said[i] * 3:said[i] * 3 + 3]
                if len(entry) < 3:
                    raise ValueError("no such colour")
                out += entry + bytes([clear[said[i]] if said[i] < len(clear) else 255])
            elif colour in (0, 2):
                sample = said[i:i + channels]
                hidden = len(clear) >= channels * 2 and list(struct.unpack(">%dH" % channels, clear[:channels * 2])) == sample
                out += bytes([shown[i]] * 3 if channels == 1 else shown[i:i + 3]) + bytes([0 if hidden else 255])
            elif colour == 4:
                out += bytes([shown[i]] * 3 + [shown[i + 1]])
            else:
                out += bytes(shown[i:i + 4])
    return width, height, bytes(out)


def on_white(width, height, rgba):
    """Whole, in the middle of a white square, as a PNG of plain pixels. None when nothing would show on white."""
    side = max(width, height)
    left, top = (side - width) // 2, (side - height) // 2
    square, seen = bytearray(b"\xff" * (side * side * 3)), 0
    for y in range(height):
        for x in range(width):
            at = (y * width + x) * 4
            alpha = rgba[at + 3]
            colour = [(part * alpha + 255 * (255 - alpha) + 127) // 255 for part in rgba[at:at + 3]]
            seen += min(colour) < 225
            to = ((y + top) * side + x + left) * 3
            square[to:to + 3] = bytes(colour)
    # A white logo with nothing behind it would be an empty square.
    if seen * 50 < side * side:
        return None

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    rows = b"".join(b"\0" + bytes(square[y * side * 3:(y + 1) * side * 3]) for y in range(side))
    return (PNG + chunk(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


class Sips:
    """macOS's own picture tool, which reads every kind a site sends and makes it small."""
    PROFILE = "/System/Library/ColorSync/Profiles/sRGB Profile.icc"

    def __init__(self, command=("/usr/bin/sips",)):
        self.command = list(command)

    def run(self, *arguments):
        # Its status decides nothing: some versions fail with 0. What it made is looked at.
        return subprocess.run(self.command + [str(a) for a in arguments], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              timeout=30, check=False).stdout.decode("utf-8", "replace")

    def size(self, path):
        said = self.run("-g", "pixelWidth", "-g", "pixelHeight", path)
        sides = [re.search(name + r":\s*([0-9]+)", said) for name in ("pixelWidth", "pixelHeight")]
        return tuple(int(side.group(1)) for side in sides) if all(sides) else None

    def small(self, path, into, shrinks):
        sizing = ["-Z", SIDE] if shrinks else []
        # In the screen's own colours first. Not every picture can be put into them.
        for colours in (["-m", self.PROFILE], []):
            self.run("-s", "format", "png", *sizing, *colours, path, "--out", into)
            if into.exists() and into.stat().st_size:
                return into.read_bytes()
        return None


def logo(data, sips):
    """(PNG, how large it came), or None when it isn't a picture a logo could be."""
    if ending(data) == "ico":
        data = largest_icon(data) or b""
    kind = ending(data)
    if kind is None:
        return None
    with tempfile.TemporaryDirectory() as folder:
        came, made = pathlib.Path(folder) / ("came." + kind), pathlib.Path(folder) / "made.png"
        came.write_bytes(data)
        try:
            # Its size is read before it is drawn: large enough, about as wide as it is high, and not huge.
            size = sips.size(came)
            if size is None or min(size) < LEAST or max(size) > MOST_SIDE or max(size) * 4 > min(size) * 5:
                return None
            small = sips.small(came, made, max(size) > SIDE)
            drawn = on_white(*pixels(small)) if small else None
        except (ValueError, IndexError, struct.error, zlib.error, subprocess.TimeoutExpired):
            return None
    return (drawn, max(size)) if drawn else None


# --- One company, and the list

def find(domain, web, sips):
    """The logo, or why there is none: ("got", PNG), ("none",), ("refused",) or ("silent", certificate)."""
    hunt, best = Hunt(domain), None
    while True:
        step = hunt.next()
        if step is None:
            break
        url, want = step
        try:
            data, kind, at, cut = web.get(url, want, domain)
        except Refused:
            return ("got", best) if best else ("refused",)
        except NotThere:
            continue
        except NoAnswer as error:
            if not isinstance(error, TimedOut) and hunt.tries_without_www():
                continue
            return ("got", best) if best else ("silent", error.certificate)
        if want == "page":
            if "html" in kind:
                hunt.read_page(data, at)
        elif cut:
            continue
        elif want == "manifest":
            hunt.read_manifest(data, at)
        else:
            drawn = logo(data, sips)
            if drawn and drawn[1] > hunt.best:
                best, hunt.best = drawn
    return ("got", best) if best else ("none",)


def save(data, path, beside):
    """Whole or not at all: an app is never built with half a file."""
    beside.mkdir(parents=True, exist_ok=True)
    handle, part = tempfile.mkstemp(dir=beside, prefix="company-logo-")
    with os.fdopen(handle, "wb") as file:
        file.write(data)
    os.chmod(part, 0o644)
    os.replace(part, path)


def run(listed, folder, leave_out, refused_file, web, sips, again=False, say=print):
    """Goes through the list. 0 when it got to the end, 1 when it was stopped or the connection went."""
    folder.mkdir(parents=True, exist_ok=True)
    known = {place for _, place in listed}
    for stranger in sorted(leave_out - known):
        say("Not on the list, so it can't be left out: " + stranger)
    # A company left out, or no longer on the list, has no file.
    for file in sorted(folder.glob("*.png")):
        if file.name[:-4] not in known - leave_out:
            file.unlink()
            say("Taken out: " + file.name[:-4])
    refused = set() if again else ids_in(refused_file) & known
    wanted = [(name, place) for name, place in listed if place not in leave_out]
    asking = [(name, place) for name, place in wanted if again or (not (folder / (place + ".png")).exists() and place not in refused)]
    say("Asking {} of {} companies, one at a time.".format(len(asking), len(listed)))
    got, missed, silent, stopped = 0, 0, [], False
    try:
        for name, place in asking:
            end = find(place, web, sips)
            silent = silent + [end[1]] if end[0] == "silent" else []
            if end[0] == "got":
                save(end[1], folder / (place + ".png"), refused_file.parent)
                got += 1
                say("  got     {} ({})".format(name, place))
                continue
            if end[0] == "refused":
                refused.add(place)
            missed += 1
            why = {"refused": "it said no, so it is left alone", "silent": "no answer", "none": "no icon that is clear enough"}[end[0]]
            say("  missed  {} ({}): {}".format(name, place, why))
            if len(silent) >= GIVES_UP_AFTER:
                stopped = True
                break
    except KeyboardInterrupt:
        stopped = True
        say("Stopped. What came is kept.")
    finally:
        save("".join(place + "\n" for place in sorted(refused)).encode(), refused_file, refused_file.parent)
    if len(silent) >= GIVES_UP_AFTER:
        say("{} sites in a row gave no answer, so the connection has probably gone. Run this again to carry on.".format(len(silent)))
        if all(silent):
            say("Or this Python can't check a site's certificate: try /usr/bin/python3.")
    say("Got {} this time and missed {}.".format(got, missed))
    without = [place for _, place in wanted if not (folder / (place + ".png")).exists()]
    say("{} of {} are in {}{}.".format(len(wanted) - len(without), len(listed), folder.name,
                                       ", with {} left out".format(len(leave_out & known)) if leave_out & known else ""))
    if without:
        say("Without a logo, so they keep their tile: " + ", ".join(without))
    return 1 if stopped else 0


def main():
    reader = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    reader.add_argument("--again", action="store_true", help="ask for the whole list again, and not only what is missing")
    again = reader.parse_args().again
    sips = Sips()
    if shutil.which(sips.command[0]) is None:
        sys.exit("This needs a Mac: macOS's sips draws the pictures.")
    ended = run(places(LIST.read_text(encoding="utf-8")), FOLDER, ids_in(LEAVE_OUT), REFUSED, Web(), sips, again)
    print("Now build Inglenook. If an old logo still shows, use Product, Clean Build Folder first.")
    sys.exit(ended)


if __name__ == "__main__":
    main()
