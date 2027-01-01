#!/usr/bin/env python3
"""Tests scripts/ui_test_shards.py on invented tests, and on the ones in UITests.

  python3 scripts/tests/test_ui_test_shards.py
"""
import pathlib
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import ui_test_shards as shards  # noqa: E402


def names(job):
    return job["tests"].replace("-only-testing:InglenookUITests/", "").split()


class Shards(unittest.TestCase):
    def folder(self, text):
        made = tempfile.TemporaryDirectory()
        self.addCleanup(made.cleanup)
        pathlib.Path(made.name, "SomeTests.swift").write_text(text, encoding="utf-8")
        return made.name

    def test_every_test_is_dealt_once(self):
        costs = {f"FlowTests/test{n}": n for n in range(50)}
        hands = shards.deal(costs, 3)
        self.assertEqual(sorted(sum(hands, [])), sorted(costs))
        totals = [sum(costs[name] + 8 for name in hand) for hand in hands]
        self.assertLess(max(totals) - min(totals), 20)

    def test_an_extension_belongs_to_its_class(self):
        found = shards.tests(self.folder(
            "extension FlowTests {\n    @MainActor\n    func testOne() throws {\n        tap()\n    }\n\n"
            "    @MainActor func testTwo() {\n    }\n}\nfinal class MailFlowTests: FlowTestCase {\n    func testThree() {\n    }\n}\n"))
        self.assertEqual(set(found), {"FlowTests/testOne", "FlowTests/testTwo", "MailFlowTests/testThree"})

    def test_a_test_it_cannot_place_stops_it(self):
        with self.assertRaises(SystemExit):
            shards.tests(self.folder("class A: XCTestCase {\n    class B {\n        func testDeep() {\n        }\n    }\n}\n"))

    def test_a_missed_or_repeated_test_stops_it(self):
        job = {"device": "iphone", "tests": shards.only(["A/testOne"])}
        shards.check({"A/testOne": 1}, [job, {**job, "device": "ipad"}])
        for every, jobs in [({"A/testOne": 1, "A/testTwo": 1}, [job]), ({"A/testOne": 1}, [job, job]), ({}, [job])]:
            with self.assertRaises(SystemExit):
                shards.check(every, jobs)

    def test_the_jobs_ci_runs(self):
        dealt, every = shards.jobs(), shards.tests()
        self.assertEqual([len(dealt["audit"]), len(dealt["flows"])], [8, 5])
        reports = [job["report"] for job in dealt["audit"] + dealt["flows"]]
        self.assertEqual(len(reports), len(set(reports)))
        audits = {name for name in every if name.startswith(shards.AUDIT + "/")}
        on = {device: [name for job in dealt["audit"] if job["device"] == device for name in names(job)] for device in ("iphone", "ipad")}
        self.assertEqual(sorted(on["ipad"]), sorted(audits))
        self.assertEqual(sorted(on["iphone"]), sorted(audits - {shards.IPAD_ONLY}))

    def test_only_the_tests_asked_for(self):
        every = shards.tests()
        audits = [name for name in sorted(every) if name.startswith(shards.AUDIT + "/")][:20]
        flow = next(name for name in sorted(every) if name.startswith("FlowTests/"))
        device = next(name for name in sorted(every) if name.startswith("DeviceFlowTests/"))
        jobs = shards.these(" ".join([f"ipad:{name}" for name in audits] + [f"iphone:{flow}", f"iphone:{device}"]))
        self.assertEqual(sorted(name for job in jobs if job["device"] == "ipad" for name in names(job)), audits)
        self.assertTrue(all(len(names(job)) <= shards.MOST_AUDITS for job in jobs))
        self.assertEqual([names(job) for job in jobs if job.get("photos")], [[device]])
        self.assertEqual([names(job) for job in jobs if job["device"] == "iphone" and not job.get("photos")], [[flow]])
        for asked in ["iphone:FlowTests/testThatIsNotThere", flow, "watch:" + flow]:
            with self.assertRaises(SystemExit):
                shards.these(asked)


if __name__ == "__main__":
    unittest.main()
