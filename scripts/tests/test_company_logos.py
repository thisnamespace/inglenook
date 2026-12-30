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
        self.sips = logos.Sips([sys.executable, str(HERE / "fake_sips.py")])
        self.top = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.top)
        self.folder, self.refused, self.said = self.top / "CompanyLogos", self.top / "build/refused.txt", []

    def find(self, domain="quayside.example"):
        return logos.find(domain, self.web, self.sips)

    def addresses(self):
        return [address for address, _ in Pretend.asked]

    def run_list(self, listed, leave_out=(), again=False):
        return logos.run(listed, self.folder, set(leave_out), self.refused, self.web, self.sips, again, self.said.append)

    def files(self):
        return sorted(file.name for file in self.folder.iterdir())

    # One company

    def test_the_home_screen_icon_is_drawn_again_with_nothing_else_in_it(self):
        extra = chunk(b"tEXt", b"Comment\0CANARY") + chunk(b"eXIf", b"MM CANARY")
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(drawing(extra=extra))
        end, made = self.find()
        self.assertEqual(end, "got")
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
        self.assertEqual(self.addresses(), ["www.quayside.example/apple-touch-icon.png"])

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
        self.assertEqual(self.find()[0], "got")
        self.assertEqual(self.addresses()[-1], "static.quayside.example/touch%20icon.png")

    def test_the_manifest_is_read(self):
        Pretend.pages["www.quayside.example/"] = page('<link rel="manifest" href="/site.json">')
        Pretend.pages["www.quayside.example/site.json"] = (200, {"Content-Type": "application/json"},
            b'{"icons":[{"src":"/cut.png","sizes":"512x512","purpose":"maskable"},{"src":7},"x",{"src":"/whole.png","sizes":"192x192"}]}')
        Pretend.pages["www.quayside.example/whole.png"] = picture(drawing(192))
        self.assertEqual(self.find()[0], "got")
        self.assertNotIn("www.quayside.example/cut.png", self.addresses())

    def test_a_page_that_is_packed_is_read(self):
        packed = gzip.compress(b'<link rel="apple-touch-icon" href="/x.png">')
        Pretend.pages["www.quayside.example/"] = (200, {"Content-Type": "text/html", "Content-Encoding": "gzip"}, packed)
        Pretend.pages["www.quayside.example/x.png"] = picture(drawing())
        self.assertEqual(self.find()[0], "got")

    def test_nothing_off_the_companys_own_site_is_asked(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("https://cdn.example/icon.png")
        Pretend.pages["www.quayside.example/"] = page("".join('<link rel="apple-touch-icon" href="%s">' % place for place in [
            "https://cdn.example/a.png", "//quayside.example.evil.example/b.png", "https://notquayside.example/c.png", "https://127.0.0.1/d.png",
            "https://me:pw@www.quayside.example/e.png", "https://www.quayside.example:8443/f.png", "file:///etc/hosts", "data:image/png;base64,AA", "http://[bad"]))
        self.assertEqual(self.find(), ("none",))
        self.assertEqual({address.split("/")[0] for address in self.addresses()}, {"www.quayside.example"})
        self.assertEqual(len(self.addresses()), 3)

    def test_a_redirect_is_followed_only_on_the_same_site(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("//shop.quayside.example/i.png")
        Pretend.pages["shop.quayside.example/i.png"] = picture(drawing())
        self.assertEqual(self.find()[0], "got")
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = moved("/login/i.png")
        Pretend.pages["www.quayside.example/"] = moved("/")
        self.assertEqual(self.find(), ("none",))
        # Round and round stops.
        for number in range(20):
            Pretend.pages["www.harbour.example/%s" % (number or "apple-touch-icon.png")] = moved("/%d" % (number + 1))
        Pretend.asked = []
        self.assertEqual(self.find("harbour.example"), ("none",))
        self.assertEqual(len([a for a in self.addresses() if a != "www.harbour.example/"]), logos.MOST_REDIRECTS + 1)

    def test_a_site_that_says_no_is_asked_nothing_more(self):
        for status in logos.REFUSALS:
            Pretend.pages["www.quayside.example/apple-touch-icon.png"], Pretend.asked = (status, {}, b""), []
            self.assertEqual(self.find(), ("refused",))
            self.assertEqual(len(Pretend.asked), 1)

    def test_what_isnt_a_logo_is_passed_over(self):
        for data in [b"<svg xmlns='http://www.w3.org/2000/svg'/>", b"<html>", logos.PNG + b"\0" * 60, b"", drawing(32), drawing(180, high=60),
                     drawing(ink=WHITE), b"\xff\xd8\xff" + b"\xff" * logos.MOST_BYTES["picture"], drawing()[:200]]:
            Pretend.pages["www.quayside.example/apple-touch-icon.png"] = picture(data)
            self.assertEqual(self.find(), ("none",), data[:20])

    def test_the_bare_name_is_tried_when_nothing_answers_at_www(self):
        Pretend.pages["www.quayside.example/apple-touch-icon.png"] = ("hang up", {}, b"")
        Pretend.pages["quayside.example/apple-touch-icon.png"] = picture(drawing())
        self.assertEqual(self.find()[0], "got")
        # Only part of a picture is no answer.
        Pretend.pages["quayside.example/apple-touch-icon.png"] = (200, {"Content-Length": "9000"}, drawing()[:300])
        self.assertEqual(self.find()[0], "silent")

    def test_the_largest_in_an_icon_file(self):
        small, large = drawing(16), drawing(64)
        entries, at = b"", 6 + 32
        for side, data in [(16, small), (64, large)]:
            entries += struct.pack("<BBBBHHII", side, side, 0, 0, 1, 32, len(data), at)
            at += len(data)
        self.assertEqual(logos.largest_icon(struct.pack("<HHH", 0, 1, 2) + entries + small + large), large)
        for broken in [b"\0\0\1\0", b"\0\0\1\0\xff\xff" + b"\xff" * 40]:
            self.assertIsNone(logos.logo(broken, self.sips))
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
        Pretend.pages["www.harbour.example/apple-touch-icon.png"] = (403, {}, b"")
        self.assertEqual(self.run_list(self.LIST), 0)
        self.assertEqual(self.files(), ["quayside.example.png"])
        said = "\n".join(self.said)
        for words in ["got     Quayside Gifts", "Harbour Cinema (harbour.example): it said no", "Coffee Cart (cart.example): no icon", "Got 1 this time and missed 2.",
                      "1 of 3 are in CompanyLogos.", "keep their tile: harbour.example, cart.example"]:
            self.assertIn(words, said)
        # Neither the one it has nor the one that said no.
        Pretend.asked = []
        Pretend.pages["www.cart.example/apple-touch-icon.png"] = picture(drawing())
        self.assertEqual(self.run_list(self.LIST), 0)
        self.assertEqual(self.addresses(), ["www.cart.example/apple-touch-icon.png"])
        self.assertEqual(self.files(), ["cart.example.png", "quayside.example.png"])
        # All of them, when told to, and an old one stays where nothing better comes.
        Pretend.pages, Pretend.asked = {}, []
        self.run_list(self.LIST, again=True)
        self.assertEqual({a.split("/")[0] for a in self.addresses()}, {"www.quayside.example", "www.harbour.example", "www.cart.example"})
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
                Pretend.pages[host + "/apple-touch-icon.png"] = ("hang up", {}, b"")
        self.assertEqual(self.run_list(listed), 1)
        self.assertEqual(len({a.split("/")[0].replace("www.", "") for a in self.addresses()}), logos.GIVES_UP_AFTER)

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
