#!/usr/bin/env python3
"""Gets the company logos that come with your own builds of Inglenook, so the phone asks nobody. Run on a Mac.

  python3 scripts/fetch-company-logos.py            the logos that are missing; the rest are kept
  python3 scripts/fetch-company-logos.py --by-hand  only puts in the pictures you dropped in, and asks nobody
  python3 scripts/fetch-company-logos.py --again    the whole list over; an old one stays until a new one comes

A picture of your own. Some companies never give a script their icon. For one of those, save a picture in LogosByHand/,
named after the company as the list has it: LogosByHand/Tesco.png, "John Lewis.jpg" or argos.co.uk.png. Capitals, spaces
and punctuation don't matter. It can be a PNG, JPEG, WebP, AVIF, HEIC, ICO or SVG, 48 pixels or more on its shorter side
and up to four times as wide as it is high; 180 by 180 or more is best. Then run this with --by-hand. It says which it
used and what is wrong with any it couldn't. Yours is used before the site's, and that company isn't asked again while it
is there. Git ignores that folder too.

It goes through the fixed list in Sources/InglenookCore/Money/KnownPlacesList.swift, the same for everyone, and asks
each company's own site for the icon it puts there to be shown small. It says what it is, asks for one thing at a time
with a pause between, sends no cookies, and does what each site's robots.txt says. A site that says no, or puts up a check
for people, is left alone and isn't asked again without --again. It ends with who is missing, and why. Control-C stops it, and
keeps what came.

It starts with the rules the app has (LogoHunt.swift, CompanyLogos.swift and ShopAddress.swift) and looks in more places,
since it runs here and not on a phone:
- An icon or manifest that the company's own page names is fetched from where the page says, such as the company's
  separate picture host. The app never does that. A name that leads to a machine on this network is never connected to.
- A company's address may lead to its own name with another usual ending, such as .co.uk to .com. If it leads to any
  other name, nothing is taken from there, and the end says where it went, so the list can be put right.
- An icon that is only an SVG is copied out, shapes and colours only, and drawn by macOS's Quick Look.

Each picture is drawn again as a small PNG on white, holding pixels and nothing else, and saved as
CompanyLogos/<id>.png. The id is the company's web address on the list. Git ignores that folder, project.yml copies it
into the app, and scripts/testflight.sh won't archive with it there unless told to: the logos belong to their companies.

To leave some out, put their ids in Config/logos-leave-out.txt, one to a line, which git ignores too. "#" starts a note.
Look the set over in the app with "-InglenookUITestMode -InglenookOpenSettings bundledlogos" (a Debug build).
"""
import argparse
import difflib
import html.parser
import http.client
import ipaddress
import json
import os
import pathlib
import re
import shutil
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import time
import unicodedata
import urllib.parse
import xml.etree.ElementTree as ElementTree
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIST = ROOT / "Sources/InglenookCore/Money/KnownPlacesList.swift"
LEAVE_OUT = ROOT / "Config/logos-leave-out.txt"
FOLDER = ROOT / "CompanyLogos"
# Pictures of the family's own, for the companies that never give one.
BY_HAND = ROOT / "LogosByHand"
# Who is missing and why, and which of them said no. Losing it only means they are asked once more.
MISSING = ROOT / "build/company-logos-missing.json"

# Says what is asking, and where its maker can be reached: the app's own public contact.
USER_AGENT = "Inglenook-logo-script/1 (https://github.com/thisnamespace/inglenook/issues)"
SIDE = 128
GOOD = 120
LEAST = 48
MOST_SIDE = 4_096
MOST_BYTES = {"picture": 2_000_000, "page": 2_000_000, "manifest": 300_000, "robots": 500_000}
ACCEPT = {
    "picture": "image/png, image/jpeg, image/webp, image/x-icon, image/svg+xml, image/*;q=0.8",
    "page": "text/html, application/xhtml+xml",
    "manifest": "application/manifest+json, application/json",
    "robots": "text/plain",
}
# What one site is asked for at most, redirects and robots.txt aside. More than the app's: this is one Mac, now and then.
MOST_STEPS = 12
MOST_REDIRECTS = 4
MOST_CHARACTERS = 2_000
PAUSE = 1.0
# A site may ask in its robots.txt for a longer pause, and gets it up to this.
LONGEST_PAUSE = 10.0
TIMEOUT = 20
# However slowly it comes, one answer takes about this long at most.
LONGEST = 60
# So many sites in a row with no answer at all, and it is the connection and not them.
GIVES_UP_AFTER = 8
REFUSALS = {401, 403, 407, 429, 451, 503, 999}
# Not now, rather than no: asked again on the next run.
BUSY = {429, 503}
# What a site's own words for a check for people look like, in the answer's headers.
CHECKS = {"cf-mitigated": "challenge", "x-amzn-waf-action": "challenge captcha"}
SECOND_LEVEL = {"co", "com", "org", "net", "gov", "ac", "edu", "ltd", "plc", "me", "or", "ne"}
SIGN_IN = {"login", "log-in", "signin", "sign-in", "account"}
CHECK_PAGES = {"captcha", "challenge"}
# A company may have moved between these. Any other ending could be anybody's.
ENDINGS = {"com", "co.uk", "uk", "eu"}
# Names that only mean something on a network at home or at work.
INDOORS = {"localhost", "local", "internal", "intranet", "lan", "home", "corp", "private", "arpa"}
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


def address(text, base):
    """The whole address, when it is a plain https one on the public internet, or None. "http" is asked for as https."""
    try:
        text = text.strip().replace(" ", "%20")
        if not text or len(text) > MOST_CHARACTERS:
            return None
        parts = urllib.parse.urlsplit(urllib.parse.urljoin(base, text))
        scheme, host, port = parts.scheme.lower(), (parts.hostname or "").lower(), parts.port
        if scheme == "http":
            scheme, port = "https", None if port == 80 else port
        if scheme != "https" or port not in (None, 443) or parts.username is not None or parts.password is not None:
            return None
        ending = host.rsplit(".", 1)[-1]
        # Never a number, which could be a machine on this network.
        if not NAME.fullmatch(host) or not ending[:1].isalpha() or ending in INDOORS:
            return None
        path = urllib.parse.quote(parts.path or "/", safe="/%:@!$&'()*+,;=~-._")
        query = urllib.parse.quote(parts.query, safe="/%:@!$&'()*+,;=~-._?")
        return urllib.parse.urlunsplit(("https", host, path, query, ""))
    except ValueError:
        return None


def host_of(url):
    return urllib.parse.urlsplit(url).netloc


def same_company(url, domain):
    """On the company's own site, or its own name with another usual ending."""
    site = site_of(host_of(url))
    if site == domain:
        return True
    (name, _, ending), (own_name, _, own_ending) = site.partition("."), domain.partition(".")
    return name == own_name and {ending, own_ending} <= ENDINGS


# --- What a site's robots.txt says

class Robots:
    """The rules for this script in a robots.txt, read as RFC 9309 says: the longest that fits, and Allow in a draw."""

    def __init__(self, text=""):
        groups, agents, listed = {}, [], False
        for line in text.splitlines():
            name, colon, value = line.split("#", 1)[0].partition(":")
            name, value = name.strip().lower(), value.strip()
            if not colon:
                continue
            if name == "user-agent":
                agents, listed = ([] if listed else agents) + [value.lower()], False
                groups.setdefault(value.lower(), [])
            elif name in ("allow", "disallow", "crawl-delay"):
                listed = True
                for agent in agents:
                    groups[agent].append((name, value))
        mine = groups.get(USER_AGENT.split("/")[0].lower(), groups.get("*", []))
        self.rules = [(urllib.parse.unquote(value), name == "allow") for name, value in mine if value and name != "crawl-delay"]
        waits = [float(value) for name, value in mine if name == "crawl-delay" and re.fullmatch(r"[0-9]{1,6}(\.[0-9]{1,3})?", value)]
        self.pause = min(max(waits, default=0.0), LONGEST_PAUSE)

    @staticmethod
    def fits(rule, path):
        ends = rule.endswith("$")
        first, *rest = (rule[:-1] if ends else rule).split("*")
        if not path.startswith(first):
            return False
        at = len(first)
        for number, piece in enumerate(rest, 1):
            if ends and number == len(rest):
                return len(path) - len(piece) >= at and path.endswith(piece)
            at = path.find(piece, at)
            if at < 0:
                return False
            at += len(piece)
        return not ends or at == len(path)

    def allows(self, url):
        parts = urllib.parse.urlsplit(url)
        path = urllib.parse.unquote(parts.path + ("?" + parts.query if parts.query else ""))
        found = [(len(rule), allowed) for rule, allowed in self.rules if self.fits(rule, path)]
        return max(found)[1] if found else True


# --- One request

class Refused(Exception):
    """The site doesn't want to be asked."""

    def __init__(self, why, busy=False):
        super().__init__(why)
        self.busy = busy


class NotThere(Exception):
    """Nothing there."""


class Moved(NotThere):
    """It leads to a site with another name."""


class NoAnswer(Exception):
    """No answer from that name."""

    def __init__(self, why=None, certificate=False):
        super().__init__(str(why or ""))
        self.certificate = certificate


class TimedOut(NoAnswer):
    pass


# How a phone network writes an old address as a new one: the old one is its last four bytes.
OLD_IN_NEW = ipaddress.ip_network("64:ff9b::/96")


def is_public(text):
    """Whether an address is a machine on the public internet, and not one at home or at work."""
    try:
        place = ipaddress.ip_address(text)
    except ValueError:
        return False
    if place.version == 6:
        place = place.ipv4_mapped or (ipaddress.ip_address(place.packed[-4:]) if place in OLD_IN_NEW else place)
    return place.is_global and not place.is_multicast


class Outside(http.client.HTTPSConnection):
    """A connection to the public internet and nowhere else. The name is looked up once, and what is checked is what is
    connected to."""

    def __init__(self, host, trusted):
        super().__init__(host, timeout=TIMEOUT, context=trusted)
        self.trusted = trusted

    def connect(self):
        found = []
        for *_, place in socket.getaddrinfo(self.host, self.port, type=socket.SOCK_STREAM):
            if place[0] not in found:
                found.append(place[0])
        if not found or not all(is_public(place) for place in found):
            raise OSError("not on the public internet")
        for number, place in enumerate(found, 1):
            try:
                plain = socket.create_connection((place, self.port), self.timeout)
                break
            except OSError:
                if number == len(found):
                    raise
        try:
            self.sock = self.trusted.wrap_socket(plain, server_hostname=self.host)
        except BaseException:
            plain.close()
            raise


class Web:
    """Asks for one address at a time. `connect` is given a host, and a test's leads to a server on this computer."""

    def __init__(self, connect=None, pause=PAUSE):
        trusted = ssl.create_default_context()
        self.connect = connect or (lambda host: Outside(host, trusted))
        self.pause = pause
        self.last = None
        # What each site's robots.txt said, read once in a run: its rules, or why it couldn't be read.
        self.robots = {}

    def get(self, url, want, domain, named=False):
        """(bytes, kind, where it was in the end, whether it was cut short). `named` is for an address that the company's
        own page gave, which may be on another host. Anything else stays with the company."""
        for _ in range(MOST_REDIRECTS + 1):
            # Checked at the last moment too, whoever made the address.
            if address(url, url) != url or not (named or same_company(url, domain)):
                raise NotThere()
            self.wait(self.permission(url, domain, named) if want != "robots" else 0.0)
            try:
                moved, answer = self.once(url, want)
            finally:
                self.last = time.monotonic()
            if moved is None:
                return answer
            after = address(moved, url)
            if after is None or after == url:
                raise NotThere()
            folders = {part.split(".")[0] for part in urllib.parse.urlsplit(after).path.lower().split("/")}
            if folders & CHECK_PAGES:
                raise Refused("it put up a check for people")
            if folders & SIGN_IN:
                raise NotThere()
            if not named and not same_company(after, domain):
                raise Moved(site_of(host_of(after)))
            url = after
        raise NotThere()

    def wait(self, least):
        if self.last is not None:
            time.sleep(max(0.0, self.last + max(self.pause, least) - time.monotonic()))

    def permission(self, url, domain, named):
        """The pause this address's robots.txt asks for. Raises when it says not to ask."""
        host = host_of(url)
        if host not in self.robots:
            self.robots[host] = self.read_robots(host, domain)
        said = self.robots[host]
        # A picture host with no robots.txt often answers "no" for it, as it does for any file that isn't there. The
        # picture's own answer decides. A company's site that won't show its robots.txt is taken at its word.
        if isinstance(said, Refused) and named and not said.busy:
            said = Robots()
        if isinstance(said, Exception):
            raise said
        if not said.allows(url):
            raise Refused("its robots.txt says not to")
        return said.pause

    def read_robots(self, host, domain):
        try:
            data = self.get("https://" + host + "/robots.txt", "robots", domain, named=not same_company("https://" + host + "/", domain))[0]
            return Robots(data.decode("utf-8", "replace").lstrip("\ufeff"))
        except NotThere:
            return Robots()
        except (Refused, NoAnswer) as error:
            return error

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
            if any((answer.getheader(name) or "-").lower() in words.split() for name, words in CHECKS.items()):
                raise Refused("it put up a check for people")
            if answer.status in REFUSALS:
                raise Refused("it said no ({})".format(answer.status), busy=answer.status in BUSY)
            if want == "robots" and answer.status >= 500:
                # It may have rules, so nothing is asked without them.
                raise TimedOut("its robots.txt couldn't be read")
            kind = (answer.getheader("Content-Type") or "").lower()
            # A page in place of a picture is a way of saying there isn't one, and isn't worth reading.
            if not 200 <= answer.status < 300 or (want == "picture" and "html" in kind):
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
            return None, (data, kind, url, cut)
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


def side_of(sizes, url, kind, otherwise):
    """How large an icon is, as far as can be told before it is asked for: as given, or as its file is named."""
    path = urllib.parse.urlsplit(url).path.lower()
    if "svg" in str(kind or "").lower() or path.endswith(".svg"):
        # Sharp at any size, but it has to be drawn, so a good picture comes first.
        return GOOD - 1
    said = re.findall(r"(?<![0-9])([0-9]{2,4})x\1(?![0-9])", path.rsplit("/", 1)[-1])
    return largest(sizes) or (int(said[-1]) if said else otherwise)


class Links(html.parser.HTMLParser):
    """The link tags of a page, where its addresses start from, and nothing else of it."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.found, self.base = [], None

    def handle_starttag(self, tag, attrs):
        given = {name: value or "" for name, value in attrs}
        if tag == "link":
            self.found.append(given)
        elif tag == "base" and self.base is None:
            self.base = given.get("href")


class Hunt:
    """Where to look for one company's icon. A step is (address, what is wanted, whether the company's page named it)."""
    GUESSES = ("/apple-touch-icon.png", "/apple-touch-icon-precomposed.png", "/apple-touch-icon-180x180.png",
               "/apple-touch-icon-152x152.png", "/apple-touch-icon-120x120.png", "/favicon.ico")

    def __init__(self, domain):
        self.domain = domain
        self.asked, self.steps, self.best = set(), 0, 0
        self.start("www." + domain)

    def start(self, host):
        self.host, self.closed = host, set()
        # The one small file first, then the page, which names the rest.
        self.waiting = [self.guess(self.GUESSES[0]), ("https://" + host + "/", "page", False)]
        self.guesses = list(self.GUESSES)

    def guess(self, path):
        return "https://" + self.host + path, "picture", False

    def next(self):
        """What to ask for next, or None when there is a good one or nowhere left to look."""
        while self.best < GOOD and self.steps < MOST_STEPS:
            if not self.waiting:
                if not self.guesses:
                    return None
                self.waiting = [self.guess(self.guesses.pop(0))]
            step = self.waiting.pop(0)
            if step[0] in self.asked or host_of(step[0]) in self.closed:
                continue
            self.asked.add(step[0])
            self.steps += 1
            return step
        return None

    def tries_without_www(self):
        if self.host != "www." + self.domain:
            return False
        self.start(self.domain)
        return True

    def read_page(self, data, at):
        # Where the site is in the end, after "www." or a country's own page.
        self.host = host_of(at)
        links = Links()
        try:
            links.feed(data.decode("utf-8", "replace"))
        except (AssertionError, ValueError):
            # A page no browser would mind. What was read before the slip still counts.
            pass
        base = address(links.base or "", at) or at
        icons, manifest = [], None
        for link in links.found:
            kinds, url = set(link.get("rel", "").lower().split()), address(link.get("href", ""), base)
            # The one for a dark screen would be light, and this goes on white.
            if url is None or "dark" in link.get("media", "").lower():
                continue
            if "manifest" in kinds:
                manifest = manifest or url
            elif kinds & {"apple-touch-icon", "apple-touch-icon-precomposed"}:
                # The size Apple asks for, where it isn't said.
                icons.append((url, side_of(link.get("sizes"), url, link.get("type"), 180)))
            elif "icon" in kinds:
                icons.append((url, side_of(link.get("sizes"), url, link.get("type"), LEAST)))
        self.waiting = [(manifest, "manifest", True)] if manifest else []
        self.add(icons)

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
            uses, url = str(icon.get("purpose") or "any").lower().split(), address(icon["src"], at)
            if url is None or not {"any", "maskable"} & set(uses):
                continue
            side = side_of(icon.get("sizes"), url, icon.get("type"), LEAST)
            # One made to be cut to a shape has a wide edge, so it comes after any other.
            icons.append((url, side if "any" in uses else min(side, LEAST)))
        self.add(icons)

    def add(self, icons):
        """The few most likely to do, first: the smallest that is large enough, then the largest."""
        usable = [icon for icon in icons if icon[1] >= LEAST and icon[1] > self.best and icon[0] not in self.asked]
        ordered = sorted((i for i in usable if i[1] >= GOOD), key=lambda i: i[1]) + sorted((i for i in usable if i[1] < GOOD), key=lambda i: -i[1])
        chosen = []
        for url, _ in ordered:
            if len(chosen) < 4 and (url, "picture", True) not in chosen:
                chosen.append((url, "picture", True))
        self.waiting = chosen + self.waiting


# --- An icon that is an SVG

SVG, LINKS = "{http://www.w3.org/2000/svg}", "{http://www.w3.org/1999/xlink}href"
SHAPES = {"svg", "g", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon", "defs", "symbol", "use", "style",
          "linearGradient", "radialGradient", "stop", "clipPath", "mask"}
WORDS = {"title", "desc", "metadata"}
FUNCTIONS = {"url", "rgb", "rgba", "hsl", "hsla", "var", "calc", "matrix", "translate", "translatex", "translatey", "scale",
             "scalex", "scaley", "rotate", "skewx", "skewy"}
DRAWN = 512


def looks_like_svg(data):
    start = data[:2_000].lstrip(b"\xef\xbb\xbf \t\r\n").lower()
    return start.startswith((b"<svg", b"<?xml", b"<!--", b"<!doctype svg")) and b"<svg" in data[:20_000].lower()


def plain(value):
    """Whether a value or a style only says how a shape looks, and points at nothing outside the picture."""
    if "\\" in value or "@" in value or "/*" in value or "javascript:" in value.lower():
        return False
    if not {name.lower() for name in re.findall(r"([A-Za-z0-9_-]+)\s*\(", value)} <= FUNCTIONS:
        return False
    return len(re.findall(r"url\s*\(", value, re.I)) == len(re.findall(r"url\s*\(\s*[\"']?#", value, re.I))


def plain_svg(data):
    """(an SVG written out afresh with shapes and colours only, its width, its height), or None when it has more in it than
    that. An SVG can hold scripts and addresses, so nothing is drawn from the bytes a site sent."""
    try:
        text = re.sub(r"<\?xml[^>]*\?>|<!DOCTYPE[^>\[]*>", "", data.decode("utf-8-sig"), flags=re.I)
        if "<!doctype" in text.lower() or "<!entity" in text.lower():
            return None
        top = ElementTree.fromstring(text.strip())
    except (ValueError, ElementTree.ParseError, RecursionError):
        return None
    if top.tag != SVG + "svg":
        return None
    count, uses = 0, 0

    def copied(given):
        nonlocal count, uses
        count, name = count + 1, given.tag[len(SVG):]
        uses += name == "use"
        # A few pointing at each other in turn could draw the same shape without end.
        if count > 5_000 or uses > 10:
            raise ValueError("too much")
        made = ElementTree.Element(SVG + name)
        for key, value in given.attrib.items():
            if key in ("href", LINKS):
                if not value.startswith("#"):
                    raise ValueError("leads outside")
                made.set(LINKS, value)
            elif "{" not in key and not key.lower().startswith(("on", "data-")):
                if not plain(value):
                    raise ValueError("more than a shape")
                made.set(key, value)
        if name == "style":
            # Without its changes for a dark screen.
            style = re.sub(r"/\*.*?\*/", "", given.text or "", flags=re.S)
            style = re.sub(r"@media[^{}]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}", "", style)
            if len(given) or not plain(style):
                raise ValueError("more than colours")
            made.text = style
            return made
        for inner in given:
            if not isinstance(inner.tag, str) or not inner.tag.startswith(SVG):
                # Notes, and what a drawing program left for itself.
                continue
            if inner.tag[len(SVG):] in SHAPES:
                made.append(copied(inner))
            elif inner.tag[len(SVG):] not in WORDS:
                raise ValueError("more than a shape")
        return made

    try:
        made = copied(top)
        box = [float(part) for part in re.split(r"[\s,]+", (top.get("viewBox") or "").strip()) if part]
        if len(box) != 4:
            sides = [re.fullmatch(r"\s*([0-9.]+)(px)?\s*", top.get(name) or "") for name in ("width", "height")]
            box = [0.0, 0.0] + [float(side.group(1)) for side in sides if side]
        # Written this way round, anything that isn't a number is out too.
        if len(box) != 4 or not (0 < box[2] < 1e6 and 0 < box[3] < 1e6):
            return None
        wide, high = (max(1, round(DRAWN * side / max(box[2:]))) for side in box[2:])
        made.set("viewBox", " ".join("{:g}".format(part) for part in box))
        made.set("width", str(wide))
        made.set("height", str(high))
        ElementTree.register_namespace("", SVG[1:-1])
        ElementTree.register_namespace("xlink", LINKS[1:-5])
        return ElementTree.tostring(made), wide, high
    except (ValueError, OverflowError, RecursionError):
        return None


# --- Drawing it again

def ending(data):
    """What kind of picture these bytes start as, or None. An SVG is made of instructions, so it isn't one of these."""
    if data.startswith(b"\xff\xd8\xff"):
        return "jpg"
    if data.startswith(PNG):
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[4:8] == b"ftyp" and data[8:12] in (b"avif", b"avis", b"mif1", b"heic", b"heix"):
        return "heic" if data[8:12].startswith(b"hei") else "avif"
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

    def __init__(self, command=("/usr/bin/sips",), quick_look=("/usr/bin/qlmanage",)):
        self.command, self.quick_look = list(command), list(quick_look)

    def run(self, *arguments, command=None):
        # Its status decides nothing: some versions fail with 0. What it made is looked at.
        return subprocess.run((command or self.command) + [str(a) for a in arguments], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              timeout=30, check=False).stdout.decode("utf-8", "replace")

    def size(self, path):
        said = self.run("-g", "pixelWidth", "-g", "pixelHeight", path)
        sides = [re.search(name + r":\s*([0-9]+)", said) for name in ("pixelWidth", "pixelHeight")]
        return tuple(int(side.group(1)) for side in sides) if all(sides) else None

    def draw(self, path):
        """An SVG as a PNG beside it, by Quick Look, which sips can't do. None when it made nothing."""
        self.run("-t", "-s", DRAWN, "-o", path.parent, path, command=self.quick_look)
        made = path.parent / (path.name + ".png")
        return made.read_bytes() if made.exists() and made.stat().st_size else None

    def small(self, path, into, shrinks):
        sizing = ["-Z", SIDE] if shrinks else []
        # In the screen's own colours first. Not every picture can be put into them.
        for colours in (["-m", self.PROFILE], []):
            self.run("-s", "format", "png", *sizing, *colours, path, "--out", into)
            if into.exists() and into.stat().st_size:
                return into.read_bytes()
        return None


class Unusable(Exception):
    """A picture came, and why it can't be a logo."""


def drawn_again(data, sips, widest=1.25):
    """(PNG, how large it came). `widest` is how many times as wide as it is high it may be, or the other way."""
    def fits(size):
        if min(size) < LEAST:
            raise Unusable("too small ({} by {})".format(*size))
        if max(size) > MOST_SIDE:
            raise Unusable("too large ({} by {})".format(*size))
        if max(size) > min(size) * widest:
            raise Unusable("too long and thin ({} by {})".format(*size))

    kind = ending(data)
    if kind == "ico":
        data = largest_icon(data) or b""
        kind = ending(data)
    if kind is None and not looks_like_svg(data):
        raise Unusable("not a kind of picture this can use")
    with tempfile.TemporaryDirectory() as folder:
        made = pathlib.Path(folder) / "made.png"
        try:
            if kind is None:
                redrawn = plain_svg(data)
                if redrawn is None:
                    raise Unusable("an SVG with more in it than shapes")
                fits(redrawn[1:])
                (pathlib.Path(folder) / "came.svg").write_bytes(redrawn[0])
                data, kind = sips.draw(pathlib.Path(folder) / "came.svg"), "png"
                if not data or ending(data) != "png":
                    raise Unusable("an SVG that Quick Look didn't draw")
            came = pathlib.Path(folder) / ("came." + kind)
            came.write_bytes(data)
            # Its size is read before it is drawn: large enough, about as wide as it is high, and not huge.
            size = sips.size(came)
            if size is None:
                raise Unusable("not a picture that can be read")
            fits(size)
            small = sips.small(came, made, max(size) > SIDE)
            drawn = on_white(*pixels(small)) if small else None
        except (ValueError, IndexError, struct.error, zlib.error, subprocess.TimeoutExpired):
            raise Unusable("not a picture that can be read") from None
    if not small:
        raise Unusable("not a picture that can be read")
    if not drawn:
        raise Unusable("white, with nothing behind it")
    return drawn, max(size)


# --- One company, and the list

# Why there is none, in the order the end lists them.
REASONS = [("refused", "Refused us"), ("none", "No icon found"), ("moved", "Site moved"), ("silent", "Timed out, or gave no answer"),
           ("waiting", "Not asked yet")]


class Ended:
    """How it went with one company: the logo, or which of the reasons above and a few words more."""

    def __init__(self, how, words="", png=None, stays=False, certificate=False):
        # `stays` is for a no that will be the same tomorrow.
        self.how, self.words, self.png, self.stays, self.certificate = how, words, png, stays, certificate


def find(domain, web, sips):
    hunt, best, end, slow = Hunt(domain), None, None, 0
    # What was wrong with what came, or that a picture was refused, for when nothing better turns up.
    wrong, refused = None, None
    noes = {}
    while end is None:
        step = hunt.next()
        if step is None:
            break
        url, want, named = step
        host = host_of(url)
        try:
            data, kind, at, cut = web.get(url, want, domain, named)
            if want == "page":
                if "html" in kind:
                    hunt.read_page(data, at)
            elif cut:
                wrong = wrong or "too large a file"
            elif want == "manifest":
                hunt.read_manifest(data, at)
            else:
                drawn = drawn_again(data, sips)
                if drawn[1] > hunt.best:
                    best, hunt.best = drawn
        except Unusable as error:
            wrong = str(error)
        except Refused as error:
            noes[host] = noes.get(host, 0) + 1
            if want == "page" or (error.busy and not named):
                end = Ended("refused", str(error), stays=not error.busy)
            elif noes[host] > 1 or error.busy:
                hunt.closed.add(host)
            # Some sites say no for a file that isn't there. So after one no the page is asked, and its word stands. After a
            # second, that host is asked nothing more.
            if named:
                refused = refused or error
        except Moved as error:
            # A picture may live anywhere. It is the page that says where the company went.
            if want == "page":
                end = Ended("moved", "to " + str(error))
        except NotThere:
            if want == "page" and hunt.tries_without_www():
                continue
        except NoAnswer as error:
            if named and host != hunt.host:
                hunt.closed.add(host)
                continue
            if not isinstance(error, TimedOut) and hunt.tries_without_www():
                continue
            slow += 1
            if slow > 1 or not isinstance(error, TimedOut):
                why = "timed out" if isinstance(error, TimedOut) else "no answer"
                end = Ended("silent", "its certificate can't be checked" if error.certificate else why, certificate=error.certificate)
    if best:
        return Ended("got", png=best)
    if end is None and refused is not None:
        end = Ended("refused", "its icon: " + str(refused), stays=not refused.busy)
    return end or Ended("none", "the one it has is " + wrong if wrong else "it names none this can use")


# --- Pictures of your own

def plain_name(text):
    """A name with nothing but its letters and numbers, so a file is found however it was typed."""
    text = unicodedata.normalize("NFKD", text.casefold().replace("&", "and"))
    return "".join(letter for letter in text if letter.isalnum())


def names_of(listed):
    """Each way a company may be named, and its id: its name on the list, its web address, and the start of that."""
    found = {}
    for way in (lambda name, place: name, lambda name, place: place, lambda name, place: place.split(".")[0]):
        for name, place in listed:
            found.setdefault(plain_name(way(name, place)), place)
    return found


def use_by_hand(listed, by_hand, folder, leave_out, sips, beside, say):
    """Puts in the pictures somebody saved. Gives back the ids that have one."""
    by_hand.mkdir(parents=True, exist_ok=True)
    names, used = names_of(listed), {}
    for file in sorted(by_hand.iterdir()):
        if file.name.startswith(".") or not file.is_file():
            continue
        # "tesco.com" has a dot of its own, so the whole name is looked for too.
        place = names.get(plain_name(file.stem)) or names.get(plain_name(file.name))
        if place is None:
            near = difflib.get_close_matches(plain_name(file.stem), list(names), 1)
            say("  yours   {}: nobody on the list has that name{}.".format(file.name, ", but {} is there".format(names[near[0]]) if near else ""))
        elif place in leave_out:
            say("  yours   {}: {} is in Config/logos-leave-out.txt.".format(file.name, place))
        elif place in used:
            say("  yours   {}: not used, as {} is there too.".format(file.name, used[place]))
        else:
            try:
                save(drawn_again(file.read_bytes(), sips, widest=4)[0], folder / (place + ".png"), beside)
                used[place] = file.name
                say("  yours   {} is used for {}.".format(file.name, place))
            except Unusable as error:
                say("  yours   {}: {}.".format(file.name, error))
            except OSError:
                say("  yours   {}: couldn't be opened.".format(file.name))
    return set(used)


# --- The list

def save(data, path, beside):
    """Whole or not at all: an app is never built with half a file."""
    beside.mkdir(parents=True, exist_ok=True)
    handle, part = tempfile.mkstemp(dir=beside, prefix="company-logo-")
    with os.fdopen(handle, "wb") as file:
        file.write(data)
    os.chmod(part, 0o644)
    os.replace(part, path)


def missing_in(path, known):
    """Who was missing last time, and why: id to [reason, words, whether it stays]."""
    try:
        given = json.loads(path.read_text(encoding="utf-8"))
        return {place: [str(why[0]), str(why[1]), why[2] is True] for place, why in given.items()
                if place in known and isinstance(why, list) and len(why) == 3}
    except (OSError, ValueError, AttributeError):
        return {}


def table(without, missing, say):
    """Who is missing, a reason at a time."""
    name_width, place_width = (max(len(line[n]) for line in without) + 2 for n in (0, 1))
    for how, title in REASONS:
        here = [(name, place, missing.get(place, ["waiting", ""])) for name, place in without]
        here = [(name, place, why[1]) for name, place, why in here if (why[0] if why[0] in dict(REASONS) else "waiting") == how]
        if not here:
            continue
        say("")
        say("{} ({})".format(title, len(here)))
        for name, place, words in here:
            say("  {}{}{}".format(name.ljust(name_width), place.ljust(place_width), words).rstrip())


def run(listed, folder, leave_out, missing_file, by_hand, web, sips, again=False, asks=True, say=print):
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
    yours = use_by_hand(listed, by_hand, folder, leave_out, sips, missing_file.parent, say)
    missing = missing_in(missing_file, known)
    wanted = [(name, place) for name, place in listed if place not in leave_out]
    asking = [(name, place) for name, place in wanted if asks and place not in yours
              and (again or (not (folder / (place + ".png")).exists() and not missing.get(place, ["", "", False])[2]))]
    if asks:
        say("Asking {} of {} companies, one at a time. Those with a logo already are kept.".format(len(asking), len(listed)))
    got, missed, silent, stopped = 0, 0, [], False
    try:
        for name, place in asking:
            end = find(place, web, sips)
            silent = silent + [end.certificate] if end.how == "silent" else []
            if end.how == "got":
                save(end.png, folder / (place + ".png"), missing_file.parent)
                missing.pop(place, None)
                got += 1
                say("  got     {} ({})".format(name, place))
                continue
            missing[place] = [end.how, end.words, end.stays]
            missed += 1
            say("  missed  {} ({}): {}".format(name, place, end.words))
            if len(silent) >= GIVES_UP_AFTER:
                stopped = True
                break
    except KeyboardInterrupt:
        stopped = True
        say("Stopped. What came is kept.")
    finally:
        save(json.dumps(missing, indent=1, sort_keys=True).encode(), missing_file, missing_file.parent)
    if len(silent) >= GIVES_UP_AFTER:
        say("{} sites in a row gave no answer, so the connection has probably gone. Run this again to carry on.".format(len(silent)))
        if all(silent):
            say("Or this Python can't check a site's certificate: try /usr/bin/python3.")
    if asks:
        say("Got {} this time and missed {}.".format(got, missed))
    without = [(name, place) for name, place in wanted if not (folder / (place + ".png")).exists()]
    notes = ["{} of them yours".format(len(yours))] if yours else []
    notes += ["{} left out".format(len(leave_out & known))] if leave_out & known else []
    say("{} of {} are in {}{}.".format(len(wanted) - len(without), len(listed), folder.name, " ({})".format(", ".join(notes)) if notes else ""))
    if without:
        say("")
        say("Missing, so they keep their tile: {}.".format(len(without)))
        table(without, missing, say)
        say("")
        say("For one that never comes, save a picture named after it, such as {}/{}.png,".format(by_hand.name, without[0][0]))
        say("and run this with --by-hand. Run it with --help to see how.")
    return 1 if stopped else 0


def main():
    reader = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    which = reader.add_mutually_exclusive_group()
    which.add_argument("--again", action="store_true", help="ask for the whole list again, and not only what is missing")
    which.add_argument("--by-hand", action="store_true", help="put in the pictures in LogosByHand/ and ask nobody")
    chosen = reader.parse_args()
    sips = Sips()
    if shutil.which(sips.command[0]) is None:
        sys.exit("This needs a Mac: macOS's sips draws the pictures.")
    ended = run(places(LIST.read_text(encoding="utf-8")), FOLDER, ids_in(LEAVE_OUT), MISSING, BY_HAND, Web(), sips,
                again=chosen.again, asks=not chosen.by_hand)
    print("Now build Inglenook. If an old logo still shows, use Product, Clean Build Folder first.")
    sys.exit(ended)


if __name__ == "__main__":
    main()
