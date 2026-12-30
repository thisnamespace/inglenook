#!/usr/bin/env python3
"""Tests scripts/fetch-company-logos.py against a pretend server on this computer, with invented companies.

  python3 scripts/tests/test_company_logos.py

Nothing real is asked: every request goes to 127.0.0.1, whatever its address says. The pictures are drawn here.
"""
import gzip
import http.client
import http.server
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
import unittest.mock
import zlib

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
from fake_sips import logos, png  # noqa: E402

INK, NOTHING, WHITE = b"\x14\x28\x3c\xff", b"\0\0\0\0", b"\xff\xff\xff\xff"


def drawing(side=180, ink=INK, back=NOTHING, high=None, extra=b""):
    """A square of ink in the middle of nothing."""
    high = high or side
    middle = range(side // 4, side * 3 // 4)
    row = b"".join(ink if x in middle else back for x in range(side))
    return png(side, high, b"".join(row if high // 4 <= y < high * 3 // 4 else back * side for y in range(high)), extra)


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


class Pretend(http.server.BaseHTTPRequestHandler):
    pages, asked = {}, []

    def do_GET(self):
        address = self.headers["Host"] + self.path
        Pretend.asked.append((address, dict(self.headers)))
        status, headers, body = Pretend.pages.get(address, (404, {}, b""))
        if status == "hang up":
            self.close_connection = True
            return
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name, value)
        if "Content-Length" not in headers:
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            # The script had enough and hung up.
            pass

    def log_message(self, *_):
        pass


def picture(data):
    return 200, {"Content-Type": "image/png"}, data


def page(html):
    return 200, {"Content-Type": "text/html; charset=utf-8"}, html.encode()


def moved(place):
    return 302, {"Location": place}, b""


class LogoTests(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Pretend)
        threading.Thread(target=self.server.serve_forever, args=(0.05,), daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        Pretend.pages, Pretend.asked = {}, []
        port = self.server.server_address[1]
        self.web = logos.Web(connect=lambda host: http.client.HTTPConnection("127.0.0.1", port, timeout=5), pause=0)
        fake = [sys.executable, str(HERE / "fake_sips.py")]
        self.sips = logos.Sips(fake, fake)
        self.top = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.top)
        self.folder, self.by_hand = self.top / "CompanyLogos", self.top / "LogosByHand"
        self.missing, self.said = self.top / "build/missing.json", []

    def find(self, domain="quayside.example"):
        """How it ended, as a new run would have it."""
        self.web.robots = {}
        return logos.find(domain, self.web, self.sips)

    def how(self, domain="quayside.example"):
        return self.find(domain).how

    def addresses(self):
        """What was asked for, without each site's robots.txt."""
        return [address for address, _ in Pretend.asked if not address.endswith("/robots.txt")]

    def run_list(self, listed, leave_out=(), again=False, asks=True):
        self.web.robots, self.said = {}, []
        return logos.run(listed, self.folder, set(leave_out), self.missing, self.by_hand, self.web, self.sips, again, asks, self.said.append)

    def files(self):
        return sorted(file.name for file in self.folder.iterdir())

    # One company

    def test_the_home_screen_icon_is_drawn_again_with_nothing_else_in_it(self):
        extra = chunk(b"tEXt", b"Comment\0CANARY") + chunk(b"eXIf", b"MM CANARY")
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(drawing(extra=extra))
        end = self.find()
        made = end.png
        self.assertEqual(end.how, "got")
        self.assertNotIn(b"CANARY", made)
        kinds, at = [], 8
        while at < len(made):
            length, kind = struct.unpack(">I4s", made[at:at + 8])
            kinds.append(kind)
            at += 12 + length
        self.assertEqual(kinds, [b"IHDR", b"IDAT", b"IEND"])
        width, height, rgba = logos.pixels(made)
        self.assertEqual((width, height), (128, 128))
        # What was clear is white, so a dark logo shows whatever is behind it.
        self.assertEqual(rgba[:4], WHITE)
        self.assertEqual(rgba[(64 * 128 + 64) * 4:][:4], INK)
        self.assertEqual([a for a, _ in Pretend.asked], ["www.quayside.example/robots.txt", "www.quayside.example/apple-touch-icon.png"])

    def test_it_says_what_is_asking_and_nothing_more(self):
        self.find()
        self.assertTrue(Pretend.asked)
        for _, headers in Pretend.asked:
            self.assertEqual(headers["User-Agent"], logos.USER_AGENT)
            self.assertIn("Inglenook-logo-script", headers["User-Agent"])
            self.assertFalse({"Cookie", "Referer", "Authorization"} & set(headers))

    def test_the_page_names_a_better_one(self):
        Pretend.pages["www.quayside.example/"] = page(
            '<link rel="icon" type="image/svg+xml" href="/a.svg"><link rel=icon sizes="16x16" href="/small.png">'
            '<link rel="icon" sizes="192x192 512x512" href="/big.png"><link rel="apple-touch-icon" href="http://static.quayside.example/touch icon.png">')
        Pretend.pages["static.quayside.example/touch%20icon.png"] = picture(drawing())
        self.assertEqual(self.how(), "got")
        self.assertEqual(self.addresses()[-1], "static.quayside.example/touch%20icon.png")

    def test_the_manifest_is_read(self):
        Pretend.pages["www.quayside.example/"] = page('<link rel="manifest" href="/site.json">')
        Pretend.pages["www.quayside.example/site.json"] = (200, {"Content-Type": "application/json"},
            b'{"icons":[{"src":"/cut.png","sizes":"512x512","purpose":"maskable"},{"src":"/line.png","sizes":"512x512","purpose":"monochrome"},'
            b'{"src":7},"x",{"src":"/whole.png","sizes":"192x192"}]}')
        Pretend.pages["www.quayside.example/whole.png"] = picture(drawing(192))
        self.assertEqual(self.how(), "got")
        self.assertNotIn("www.quayside.example/cut.png", self.addresses())
        # One made to be cut to a shape will do when there is no other.
        del Pretend.pages["www.quayside.example/whole.png"]
        Pretend.pages["www.quayside.example/cut.png"] = picture(drawing(192))
        self.assertEqual(self.how(), "got")
        self.assertNotIn("www.quayside.example/line.png", self.addresses())

    def test_a_page_that_is_packed_is_read(self):
        packed = gzip.compress(b'<link rel="apple-touch-icon" href="/x.png">')
        Pretend.pages["www.quayside.example/"] = (200, {"Content-Type": "text/html", "Content-Encoding": "gzip"}, packed)
        Pretend.pages["www.quayside.example/x.png"] = picture(drawing())
        self.assertEqual(self.how(), "got")

    def test_an_icon_on_the_host_the_page_names_is_fetched(self):
        for place in ["https://img.quaypictures.example/a/icon-180x180.png?v=2", "//img.quaypictures.example/a/icon-180x180.png?v=2"]:
            Pretend.pages["www.quayside.example/"] = page('<link rel="icon" href="/tiny-32x32.png"><link rel="shortcut icon" href="%s">' % place)
            Pretend.pages["img.quaypictures.example/a/icon-180x180.png?v=2"] = moved("https://edge.quaypictures.example/i.png")
            Pretend.pages["edge.quaypictures.example/i.png"], Pretend.asked = picture(drawing()), []
            self.assertEqual(self.how(), "got")
            self.assertEqual(self.addresses()[2:], ["img.quaypictures.example/a/icon-180x180.png?v=2", "edge.quaypictures.example/i.png"])
        # A picture host often says no for a robots.txt it hasn't got. What it does have is followed.
        Pretend.pages["edge.quaypictures.example/robots.txt"] = (403, {}, b"")
        self.assertEqual(self.how(), "got")
        Pretend.pages["edge.quaypictures.example/robots.txt"], Pretend.asked = (200, {}, b"User-agent: *\nDisallow: /"), []
        end = self.find()
        self.assertEqual((end.how, end.words), ("refused", "its icon: its robots.txt says not to"))
        self.assertNotIn("edge.quaypictures.example/i.png", self.addresses())

    def test_a_manifest_on_another_host_gives_icons_beside_it(self):
        Pretend.pages["www.quayside.example/"] = page('<base href="https://files.quaypictures.example/web/"><link rel="manifest" href="app.json">')
        Pretend.pages["files.quaypictures.example/web/app.json"] = (200, {"Content-Type": "application/json"}, b'{"icons":[{"src":"i.png","sizes":"any 256x256"}]}')
        Pretend.pages["files.quaypictures.example/web/i.png"] = picture(drawing(256))
        self.assertEqual(self.how(), "got")

    def test_an_address_that_isnt_a_plain_public_one_is_never_asked(self):
        Pretend.pages["www.quayside.example/"] = page("".join('<link rel="apple-touch-icon" href="%s">' % place for place in [
            "https://127.0.0.1/d.png", "https://localhost/d.png", "https://printer.local/d.png", "https://0x7f.1/d.png", "https://me:pw@www.quayside.example/e.png",
            "https://www.quayside.example:8443/f.png", "file:///etc/hosts", "data:image/png;base64,AA", "http://[bad"]))
        self.assertEqual(self.how(), "none")
        self.assertEqual({address.split("/")[0] for address in self.addresses()}, {"www.quayside.example"})

    def test_only_the_public_internet_is_connected_to(self):
        for place in ["192.168.1.10", "10.0.0.5", "127.0.0.1", "169.254.1.1", "100.64.0.9", "224.0.0.251", "::1", "fe80::1", "fd00::5", "::ffff:192.168.1.10",
                      "64:ff9b::c0a8:10a", "nonsense"]:
            self.assertFalse(logos.is_public(place), place)
        for place in ["8.8.8.8", "2606:4700:4700::1111", "64:ff9b::808:808"]:
            self.assertTrue(logos.is_public(place), place)

        def reached(*places):
            """Where a connection was opened to, for a name that leads to these."""
            opened = []

            def opens(place, timeout):
                opened.append(place)
                raise ConnectionRefusedError()

            found = [(None, None, None, "", (place, 443)) for place in places]
            with unittest.mock.patch.object(logos.socket, "getaddrinfo", lambda *_, **__: found), \
                    unittest.mock.patch.object(logos.socket, "create_connection", opens):
                with self.assertRaises(logos.NoAnswer):
                    logos.Web(pause=0).once("https://icons.quaypictures.example/i.png", "picture")
            return opened

        self.assertEqual(reached("192.168.1.10"), [])
        # One of several is enough to leave it alone.
        self.assertEqual(reached("8.8.8.8", "10.0.0.5"), [])
        self.assertEqual(reached(), [])
        # What was checked is what is connected to, each in turn, and never the name again.
        self.assertEqual(reached("8.8.8.8", "8.8.4.4"), [("8.8.8.8", 443), ("8.8.4.4", 443)])

    def test_the_best_of_several_is_taken(self):
        Pretend.pages["www.quayside.example/"] = page(
            '<link rel="icon" sizes="16x16" href="/16.png"><link rel="icon" sizes="64x64" href="/64.png"><link rel="icon" sizes="512x512" href="/512.png">'
            '<link rel="icon" sizes="192x192" href="/192.png"><link rel="icon" sizes="256x256" href="/dark.png" media="(prefers-color-scheme: dark)">')
        Pretend.pages["www.quayside.example/64.png"] = picture(drawing(64))
        self.assertEqual(self.how(), "got")
        self.assertEqual([a.split("/")[1] for a in self.addresses()[2:5]], ["192.png", "512.png", "64.png"])
        self.assertFalse({"www.quayside.example/16.png", "www.quayside.example/dark.png"} & set(self.addresses()))
        Pretend.pages["www.quayside.example/192.png"], Pretend.asked = picture(drawing(192)), []
        self.assertEqual(self.how(), "got")
        self.assertEqual(self.addresses()[-1], "www.quayside.example/192.png")

    def test_the_usual_addresses_are_tried_last(self):
        Pretend.pages["www.quayside.example/"] = page("<p>Nothing named")
        Pretend.pages["www.quayside.example/apple-touch-icon-152x152.png"] = picture(drawing(152))
        self.assertEqual(self.how(), "got")
        Pretend.pages, Pretend.asked = {}, []
        self.assertEqual((self.how(), len(self.addresses()) <= logos.MOST_STEPS), ("none", True))

    def test_a_redirect_is_followed_only_with_the_same_company(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("//shop.quayside.example/i.png")
        Pretend.pages["shop.quayside.example/i.png"] = picture(drawing())
        self.assertEqual(self.how(), "got")
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("/login/i.png")
        Pretend.pages["www.quayside.example/"] = moved("/")
        self.assertEqual(self.how(), "none")
        # Round and round stops.
        for number in range(20):
            Pretend.pages["www.harbour.example/%s" % (number or "apple-touch-icon.png")] = moved("/%d" % (number + 1))
        Pretend.pages["www.harbour.example/"] = (403, {}, b"")
        Pretend.asked = []
        self.assertEqual(self.how("harbour.example"), "refused")
        self.assertEqual(len([a for a in self.addresses() if a != "www.harbour.example/"]), logos.MOST_REDIRECTS + 1)

    def test_a_companys_own_name_with_another_ending_is_the_same_company(self):
        Pretend.pages["www.quayside-gifts.co.uk/"] = moved("https://www.quayside-gifts.com/en-gb/")
        Pretend.pages["www.quayside-gifts.com/en-gb/"] = page("")
        Pretend.pages["www.quayside-gifts.com/apple-touch-icon.png"] = picture(drawing())
        self.assertEqual(self.how("quayside-gifts.co.uk"), "got")
        for url, same in [("https://a.quayside.com/", True), ("https://quayside.co.uk/", True), ("https://quayside.shop/", False), ("https://quayside.com.evil.com/", False),
                          ("https://notquayside.com/", False)]:
            self.assertEqual(logos.same_company(url, "quayside.com"), same, url)

    def test_a_site_that_moved_gives_no_picture_and_says_where_it_went(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("https://www.newowner.example/apple-touch-icon.png")
        Pretend.pages["www.quayside.example/"] = moved("https://www.newowner.example/")
        Pretend.pages["www.newowner.example/apple-touch-icon.png"] = picture(drawing())
        end = self.find()
        self.assertEqual((end.how, end.words, end.png), ("moved", "to newowner.example", None))
        self.assertFalse([a for a, _ in Pretend.asked if "newowner" in a])

    def test_a_site_that_says_no_is_asked_nothing_more(self):
        icon, home = "www.quayside.example/apple-touch-icon.png", "www.quayside.example/"
        for status in logos.REFUSALS:
            # A no for the first guess may only mean there is no such file. The page's own answer is the site's.
            Pretend.pages, Pretend.asked = {icon: (status, {}, b""), home: (status, {}, b"")}, []
            end = self.find()
            self.assertEqual((end.how, end.stays), ("refused", status not in logos.BUSY))
            self.assertEqual(self.addresses(), [icon] if status in logos.BUSY else [icon, home])
            # And one for robots.txt is a no to all of it.
            Pretend.pages, Pretend.asked = {"www.quayside.example/robots.txt": (status, {}, b"")}, []
            self.assertEqual((self.how(), len(Pretend.asked)), ("refused", 1))
        Pretend.pages = {icon: (403, {}, b""), home: page('<link rel="icon" sizes="192x192" href="/i.png">'), "www.quayside.example/i.png": picture(drawing(192))}
        self.assertEqual(self.how(), "got")
        # Two are enough for any one host.
        Pretend.pages["www.quayside.example/i.png"], Pretend.asked = (403, {}, b""), []
        self.assertEqual((self.how(), len(self.addresses())), ("refused", 3))

    def test_a_check_for_people_is_a_no(self):
        for answer in [(202, {"x-amzn-waf-action": "challenge", "Content-Type": "text/html"}, b""), (200, {"cf-mitigated": "challenge"}, b""), moved("/captcha?from=home")]:
            Pretend.pages, Pretend.asked = {"www.quayside.example/": answer}, []
            end = self.find()
            self.assertEqual((end.how, end.words, len(self.addresses())), ("refused", "it put up a check for people", 2))

    def test_robots_txt_is_read_once_and_followed(self):
        Pretend.pages["www.quayside.example/robots.txt"] = (200, {}, b"User-agent: *\nDisallow: /")
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(drawing())
        end = self.find()
        self.assertEqual((end.how, end.words, end.stays, len(Pretend.asked)), ("refused", "its robots.txt says not to", True, 1))
        # One that is broken may hold rules, so nothing is asked without them.
        Pretend.pages["www.quayside.example/robots.txt"], Pretend.asked = (500, {}, b""), []
        self.assertEqual((self.how(), len(Pretend.asked)), ("silent", 1))
        for text, path, allowed in [
                ("", "/a.png", True), ("User-agent: *\nDisallow:", "/a.png", True), ("User-agent: other\nDisallow: /", "/a.png", True),
                ("User-agent: *\nDisallow: /\n\nUser-agent: Inglenook-Logo-Script\nDisallow: /private", "/a.png", True),
                ("User-agent: other\nUser-agent: inglenook-logo-script\nDisallow: /", "/a.png", False),
                ("User-agent: *\nDisallow: /\nAllow: /a.png # the icon", "/a.png", True), ("User-agent: *\nDisallow: /*.png$", "/a.png", False),
                ("User-agent: *\nDisallow: /*.png$", "/a.png?v=1", True), ("User-agent: *\nDisallow: /*?", "/a.png?v=1", False),
                ("User-agent: *\nDisallow: /a*b*c", "/a.png", True), ("User-agent: *\nDisallow: /a b", "/a%20b", False),
                ("User-agent: *\nDisallow: /a$", "/a.png", True), ("User-agent: *\nDisallow: /p\nAllow: /p", "/p", True), ("<html>User: /", "/", True)]:
            self.assertEqual(logos.Robots(text).allows("https://www.quayside.example" + path), allowed, (text, path))
        self.assertEqual([logos.Robots("User-agent: *\nCrawl-delay: " + wait).pause for wait in ["3", "900", "x", "inf"]], [3.0, logos.LONGEST_PAUSE, 0.0, 0.0])

    def test_an_svg_is_written_out_afresh_before_it_is_drawn(self):
        top = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 32 32" width="16" onload="x()">'
        Pretend.pages["www.quayside.example/"] = page('<link rel="icon" type="image/svg+xml" href="/i.svg">')
        good = ('<?xml version="1.0"?><!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">' + top
                + '<title>CANARY</title><style>/* x */.a{fill:#123}@media (prefers-color-scheme:dark){.a{fill:#fff}}</style><defs><linearGradient id="g"/></defs>'
                '<path class="a" d="M0 0h9v9z" fill="url(#g)" transform="rotate(4)"/><use xlink:href="#g"/></svg>')
        Pretend.pages["www.quayside.example/i.svg"] = (200, {"Content-Type": "image/svg+xml"}, good.encode())
        self.assertEqual(self.how(), "got")
        made, wide, high = logos.plain_svg(good.encode())
        self.assertEqual((wide, high), (512, 512))
        for word in [b"CANARY", b"onload", b"media", b"DOCTYPE"]:
            self.assertNotIn(word, made)
        self.assertIn(b"url(#g)", made)
        for more in ['<script>x()</script>', '<image href="https://x.example/a.png"/>', '<foreignObject/>', '<use href="https://x.example/a.svg#b"/>', '<text>Hello</text>',
                     '<path fill="url(https://x.example/a)"/>', '<path style="fill:\\75rl(x)"/>', '<style>@import "x.css";</style>', '<style>a{background:image-set("x" 1x)}</style>',
                     '<use href="#a"/>' * 11, '<g>']:
            self.assertIsNone(logos.plain_svg((top + more + "</svg>").encode()), more)
        self.assertIsNone(logos.plain_svg(b'<!DOCTYPE svg [<!ENTITY a "b">]>' + (top + "</svg>").encode()))
        for box in ["0 0 0 9", "0 0 nan 9", "0 0 inf 9", "a b c d"]:
            self.assertIsNone(logos.plain_svg(('<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s"/>' % box).encode()), box)

    def test_what_isnt_a_logo_is_passed_over(self):
        for data in [b"<svg xmlns='http://www.w3.org/2000/svg'/>", b"<svg", b"<html>", logos.PNG + b"\0" * 60, b"", drawing(32), drawing(180, high=60),
                     drawing(ink=WHITE), b"\xff\xd8\xff" + b"\xff" * logos.MOST_BYTES["picture"], drawing()[:200]]:
            Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(data)
            end = self.find()
            self.assertEqual((end.how, end.words.startswith("the one it has is ")), ("none", True), data[:20])

    def test_the_bare_name_is_tried_when_nothing_answers_at_www(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = ("hang up", {}, b"")
        Pretend.pages["quayside.example/apple-touch-icon.png"] = picture(drawing())
        self.assertEqual(self.how(), "got")
        # Only part of a picture is no answer.
        Pretend.pages["quayside.example/apple-touch-icon.png"] = (200, {"Content-Length": "9000"}, drawing()[:300])
        self.assertEqual(self.how(), "silent")

    def test_the_largest_in_an_icon_file(self):
        small, large = drawing(16), drawing(64)
        entries, at = b"", 6 + 32
        for side, data in [(16, small), (64, large)]:
            entries += struct.pack("<BBBBHHII", side, side, 0, 0, 1, 32, len(data), at)
            at += len(data)
        self.assertEqual(logos.largest_icon(struct.pack("<HHH", 0, 1, 2) + entries + small + large), large)
        for broken in [b"\0\0\1\0", b"\0\0\1\0\xff\xff" + b"\xff" * 40]:
            with self.assertRaises(logos.Unusable):
                logos.drawn_again(broken, self.sips)
        # One that isn't a PNG goes on by itself, in a file with one entry that points at it.
        alone = logos.largest_icon(struct.pack("<HHH", 0, 1, 1) + struct.pack("<BBBBHHII", 64, 64, 0, 0, 1, 32, 5, 22) + b"PLAIN")
        self.assertEqual((alone[4:6], alone[22:]), (b"\1\0", b"PLAIN"))

    def test_each_way_a_png_is_written_is_read(self):
        def made(colour, depth, line, extra=b"", height=2):
            return logos.PNG + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, height, depth, colour, 0, 0, 0)) + extra + chunk(b"IDAT", zlib.compress(line)) + chunk(b"IEND", b"")
        cases = [(made(0, 8, b"\0\0\xff\0\0\xff"), b"\0\0\0\xff\xff\xff\xff\xff"), (made(0, 1, b"\0\x40\0\x40"), b"\0\0\0\xff\xff\xff\xff\xff"),
                 (made(3, 4, b"\0\x10\0\x10", chunk(b"PLTE", b"\1\2\3\4\5\6") + chunk(b"tRNS", b"\7")), b"\4\5\6\xff\1\2\3\7"),
                 (made(4, 8, b"\0\5\6\7\x08" * 2), b"\5\5\5\6\7\7\7\x08"), (made(2, 16, (b"\0" + b"\1\0\2\0\3\0" * 2) * 2), b"\1\2\3\xff" * 2),
                 # Each row said as the difference from the pixel before, and the next as the same again.
                 (made(2, 8, b"\1\1\2\3\1\1\1\2\0\0\0\0\0\0"), b"\1\2\3\xff\2\3\4\xff"), (made(2, 8, b"\4\1\2\3\1\1\1\4\0\0\0\0\0\0"), b"\1\2\3\xff\2\3\4\xff")]
        for data, row in cases:
            self.assertEqual(logos.pixels(data), (2, 2, row * 2))

    # The list

    LIST = [("Quayside Gifts", "quayside.example"), ("Harbour Cinema", "harbour.example"), ("Coffee Cart", "cart.example")]

    def test_a_run_says_what_it_got_and_asks_again_only_for_what_is_missing(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(drawing())
        Pretend.pages["www.harbour.example/"] = (403, {}, b"")
        self.assertEqual(self.run_list(self.LIST), 0)
        self.assertEqual(self.files(), ["quayside.example.png"])
        said = "\n".join(self.said)
        for words in ["got     Quayside Gifts", "Harbour Cinema (harbour.example): it said no", "Coffee Cart (cart.example): it names none", "Got 1 this time and missed 2.",
                      "1 of 3 are in CompanyLogos.", "Missing, so they keep their tile: 2.", "LogosByHand/Harbour Cinema.png"]:
            self.assertIn(words, said)
        self.assertIn("\nRefused us (1)\n  Harbour Cinema  harbour.example  it said no (403)\n\nNo icon found (1)\n  Coffee Cart     cart.example     it names none", said)
        # Neither the one it has nor the one that said no.
        Pretend.asked = []
        Pretend.pages["www.cart.example/apple-touch-icon.png"] = picture(drawing())
        self.assertEqual(self.run_list(self.LIST), 0)
        self.assertEqual(self.addresses(), ["www.cart.example/apple-touch-icon.png"])
        self.assertEqual(self.files(), ["cart.example.png", "quayside.example.png"])
        self.assertIn("  Harbour Cinema  harbour.example  it said no (403)", self.said)
        # All of them, when told to, and an old one stays where nothing better comes.
        Pretend.pages, Pretend.asked = {}, []
        self.run_list(self.LIST, again=True)
        self.assertEqual({a.split("/")[0].replace("www.", "") for a in self.addresses()}, {"quayside.example", "harbour.example", "cart.example"})
        self.assertEqual(self.files(), ["cart.example.png", "quayside.example.png"])

    def test_one_left_out_is_never_asked_and_its_file_goes(self):
        self.folder.mkdir()
        for name in ["quayside.example.png", "gone.example.png", ".keep"]:
            (self.folder / name).write_bytes(b"x")
        notes = self.top / "leave-out.txt"
        notes.write_text("# Ugly\nQuayside.example  # wrong one\n\nnobody.example\n")
        self.run_list(self.LIST[:2], logos.ids_in(notes))
        self.assertEqual(self.files(), [".keep"])
        self.assertFalse([a for a in self.addresses() if "quayside" in a])
        self.assertIn("Not on the list, so it can't be left out: nobody.example", self.said)

    def test_a_lost_connection_stops_the_run(self):
        listed = [("Shop %d" % number, "shop%d.example" % number) for number in range(20)]
        for _, place in listed:
            for host in [place, "www." + place]:
                Pretend.pages[host + "/robots.txt"] = ("hang up", {}, b"")
        self.assertEqual(self.run_list(listed), 1)
        self.assertEqual(len({a.split("/")[0].replace("www.", "") for a, _ in Pretend.asked}), logos.GIVES_UP_AFTER)
        self.assertIn("Timed out, or gave no answer (8)", self.said)
        self.assertIn("Not asked yet (12)", self.said)

    def test_what_is_kept_about_last_time_may_be_missing_or_broken(self):
        self.missing.parent.mkdir()
        for text in ["", "[]", "{", '{"cart.example": 3, "harbour.example": ["refused", "no", "yes"], "x.example": ["refused", "", true]}']:
            self.missing.write_text(text)
            self.run_list(self.LIST, asks=False)
            self.assertFalse(Pretend.asked)

    # Pictures of your own

    def test_a_picture_saved_by_hand_is_used_and_its_company_isnt_asked(self):
        self.by_hand.mkdir()
        for name, data in [("quayside gifts.PNG", drawing(300)), ("harbour.example.png", drawing(400, high=120)), ("Coffee-Cart.png", drawing(20)), ("Cofee Cart.png", drawing()),
                           ("Quayside.png", drawing()), (".DS_Store", b"x"), ("Zebra.png", drawing())]:
            (self.by_hand / name).write_bytes(data)
        self.assertEqual(self.run_list(self.LIST, asks=False), 0)
        self.assertFalse(Pretend.asked)
        self.assertEqual(self.files(), ["harbour.example.png", "quayside.example.png"])
        for name in self.files():
            self.assertEqual(logos.pixels((self.folder / name).read_bytes())[:2], (128, 128))
        said = "\n".join(self.said)
        for words in ["too small (20 by 20)", "Cofee Cart.png: nobody on the list has that name, but cart.example is there.", "Zebra.png: nobody on the list has that name.",
                      "2 of 3 are in CompanyLogos (2 of them yours).", "Not asked yet (1)", "not used, as "]:
            self.assertIn(words, said)
        # It stays when the rest are asked, even for the whole list again.
        before = (self.folder / "quayside.example.png").read_bytes()
        self.run_list(self.LIST, again=True)
        self.assertEqual({a.split("/")[0].replace("www.", "") for a in self.addresses()}, {"cart.example"})
        self.assertEqual((self.folder / "quayside.example.png").read_bytes(), before)
        # One left out stays out.
        self.run_list(self.LIST, ["quayside.example"], asks=False)
        self.assertEqual(self.files(), ["harbour.example.png"])

    def test_every_company_can_be_named_by_its_name_or_its_address(self):
        listed = logos.places(logos.LIST.read_text(encoding="utf-8"))
        names = logos.names_of(listed)
        for name, place in listed:
            self.assertEqual((names[logos.plain_name(name)], names[logos.plain_name(place)]), (place, place), name)
        self.assertEqual([names.get(logos.plain_name(name)) for name in ["Sainsbury\u2019s", "sainsburys", "MARKS and spencer", "Caffe\u0300 Nero", "Disney", "john-lewis", "sky"]],
                         ["sainsburys.co.uk", "sainsburys.co.uk", "marksandspencer.com", "caffenero.com", "disneyplus.com", "johnlewis.com", "sky.com"])

    def test_requests_are_spaced_out_and_only_https_is_built_in(self):
        waits, web = [], logos.Web(connect=self.web.connect, pause=1.0)
        original, logos.time.sleep = logos.time.sleep, waits.append
        try:
            logos.find("quayside.example", web, self.sips)
        finally:
            logos.time.sleep = original
        self.assertTrue(waits and all(0.5 < wait <= 1.0 for wait in waits), waits)
        self.assertIsInstance(logos.Web().connect("quayside.example"), http.client.HTTPSConnection)

    def test_the_apps_own_list_is_read_whole(self):
        text = logos.LIST.read_text(encoding="utf-8")
        listed = logos.places(text)
        self.assertEqual(len(listed), len([line for line in text.split('"""')[1].splitlines() if line.strip()]))
        self.assertTrue(all(logos.site_of("www." + place) == place for _, place in listed))

    # The check before a release

    def test_the_check_and_remove(self):
        script = self.top / "scripts/company-logos.sh"
        script.parent.mkdir()
        shutil.copy(HERE.parent / "company-logos.sh", script)

        def go(*arguments):
            return subprocess.run(["/bin/sh", str(script), *map(str, arguments)], capture_output=True, env={"PATH": "/usr/bin:/bin", "HOME": str(self.top),
                                  "COMPANY_LOGOS_BUILDS": str(self.top / "builds")}, check=False).returncode
        self.folder.mkdir()
        (self.folder / ".keep").write_text("")
        self.assertEqual(go(), 0)
        (self.folder / "quayside.example.png").write_bytes(b"x")
        self.assertEqual(go(), 1)
        apps = [self.top / "builds/A/Inglenook.app/CompanyLogos", self.top / "builds/B/Inglenook.app/Contents/Resources/CompanyLogos"]
        for app in apps:
            app.mkdir(parents=True)
            (app / "quayside.example.png").write_bytes(b"x")
            self.assertEqual(go("check", app.parent), 1)
        self.assertEqual(go("remove"), 0)
        self.assertEqual((self.files(), [app.exists() for app in apps]), ([".keep"], [False, False]))
        self.assertEqual((go(), go("check", self.top / "builds"), go("check", self.top / "nowhere"), go("what")), (0, 0, 0, 2))


if __name__ == "__main__":
    unittest.main()
