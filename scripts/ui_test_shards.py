#!/usr/bin/env python3
"""Deals the UI tests out to CI's jobs, from the tests in UITests, for the weekly run and a run someone asked for (.github/workflows/ci.yml).

  python3 scripts/ui_test_shards.py            each job, how many tests it has, and whether any test is in none
  python3 scripts/ui_test_shards.py matrix audit
                                               the jobs as CI reads them: everything, flows or audit
  python3 scripts/ui_test_shards.py these "iphone:FlowTests/testA ipad:AccessibilityAuditTests/testB"
                                               jobs for only these tests, such as the ones that failed

A test added to UITests is in a job from then on, with nothing to change here. The run stops before it starts if a test is in
no job, or twice in the jobs for one device.
"""
import json
import pathlib
import re
import sys

UI_TESTS = pathlib.Path(__file__).resolve().parent.parent / "UITests"
AUDIT = "AccessibilityAuditTests"
# Each has a job of its own: a scripted brain, and photos added to the simulator.
OWN_JOB = {"BrainFlowTests", "DeviceFlowTests"}
# The iPhone audits each screen on its own, and the iPad every tab as well.
IPAD_ONLY = f"{AUDIT}/testEveryTabPassesTheAudit"
# A shard's tests may take this long, in minutes, and its job this long with the simulator's start before them.
MINUTES, LIMIT = 110, 170
# The most audits, and the most flows, in a job of chosen ones. On a slow runner 16 audits took all of the 110 minutes (1 Jan 2027).
MOST_AUDITS, MOST_FLOWS = 14, 40


def tests(folder=UI_TESTS):
    """Every test, as "Class/test", with a guess at how long it takes beside the others."""
    found, seen = {}, 0
    for path in sorted(pathlib.Path(folder).glob("*.swift")):
        owner = name = None
        for line in path.read_text(encoding="utf-8").splitlines():
            seen += bool(re.match(r"\s*(@\w+ )*func test\w*\(\)", line))
            if opened := re.match(r"(?:final )?(?:class|extension) (\w+)", line):
                owner, name = opened[1], None
            elif started := re.match(r" {4}(?:@\w+ )*func (test\w*)\(\)", line):
                name = f"{owner}/{started[1]}"
                if name in found:
                    raise SystemExit(f"{name} is in UITests twice.")
                found[name] = 0
            elif re.match(r" {4}(///|@|private |static |func )|\}", line):
                name = None
            if name:
                # An audit takes as long as the screens it lists, and a flow as long as its steps, about one a line.
                found[name] += 4 * len(re.findall(r'\(\[?"|\(\[', line)) if owner == AUDIT else 1
    if seen != len(found) or any(name.startswith("None/") for name in found):
        raise SystemExit(f"UITests has {seen} tests and {len(found)} were read. Is one outside a class, or set in further?")
    return found


def deal(costs, shards):
    """The tests in this many hands, the longest first and each to the hand with the least so far."""
    hands = [[] for _ in range(shards)]
    totals = [0] * shards
    for name in sorted(costs, key=lambda name: (-costs[name], name)):
        # One more for each test: the app starts again whatever is in it.
        least = min(range(shards), key=lambda hand: (totals[hand], len(hands[hand])))
        hands[least].append(name)
        totals[least] += costs[name] + 8
    return [sorted(hand) for hand in hands]


def only(names):
    return " ".join(f"-only-testing:InglenookUITests/{name}" for name in names)


def jobs(folder=UI_TESTS):
    """The audit's jobs and the flows', by the choice in ci.yml that runs them."""
    every = tests(folder)
    audits = {name: cost for name, cost in every.items() if name.startswith(AUDIT + "/")}
    flows = {name: cost for name, cost in every.items() if name not in audits and name.split("/")[0] not in OWN_JOB}

    def shards(costs, count, name, device, report):
        return [{"name": f"{name} {n} of {count}", "device": device, "report": f"{report}-{n}", "minutes": MINUTES, "limit": LIMIT,
                 "tests": only(hand)} for n, hand in enumerate(deal(costs, count), 1)]

    dealt = {
        "audit": shards({name: cost for name, cost in audits.items() if name != IPAD_ONLY}, 4, "iPhone accessibility audit", "iphone", "iphone-audit")
        + shards(audits, 4, "iPad accessibility audit", "ipad", "ipad"),
        "flows": shards(flows, 3, "iPhone flows", "iphone", "iphone-flows") + [
            {"name": "iPhone brain flows", "device": "iphone", "report": "iphone-brain-flows", "minutes": MINUTES, "limit": LIMIT, "tests": only(["BrainFlowTests"])},
            {"name": "iPhone device flows", "device": "iphone", "report": "iphone-device-flows", "minutes": 45, "photos": True,
             "tests": only(["DeviceFlowTests"])},
        ],
    }
    check(every, dealt["audit"] + dealt["flows"])
    return dealt


def these(asked, folder=UI_TESTS):
    """Jobs for only the tests asked for, each as "device:Class/test", with few enough in each to finish in its time."""
    every, wanted = tests(folder), {"iphone": {}, "ipad": {}}
    for each in asked.split():
        device, _, name = each.partition(":")
        if device not in wanted or name not in every:
            raise SystemExit(f"There is no such test: {each}")
        wanted[device][name] = every[name]
    jobs = []
    for device, costs in wanted.items():
        photos = {name: cost for name, cost in costs.items() if name.startswith("DeviceFlowTests/")}
        audits = {name: cost for name, cost in costs.items() if name.startswith(AUDIT + "/")}
        flows = {name: cost for name, cost in costs.items() if name not in photos and name not in audits}
        hands = [hand for chosen, most in [(audits, MOST_AUDITS), (flows, MOST_FLOWS)] if chosen
                 for hand in deal(chosen, -(-len(chosen) // most))]
        label = {"iphone": "iPhone", "ipad": "iPad"}[device]
        for n, hand in enumerate(hands, 1):
            jobs.append({"name": f"{label} chosen tests {n} of {len(hands)}", "device": device, "report": f"{device}-chosen-{n}",
                         "minutes": MINUTES, "limit": LIMIT, "tests": only(hand)})
        if photos:
            jobs.append({"name": f"{label} chosen device flows", "device": device, "report": f"{device}-chosen-device", "minutes": MINUTES,
                         "limit": LIMIT, "photos": True, "tests": only(sorted(photos))})
    return jobs


def check(every, all_jobs):
    """Stops when a test is in no job, is in two for one device, or is asked for and isn't there."""
    given = {}
    for job in all_jobs:
        for asked in job["tests"].replace("-only-testing:InglenookUITests/", "").split():
            names = [asked] if "/" in asked else [name for name in every if name.startswith(asked + "/")]
            for name in names or [asked]:
                given.setdefault(name, []).append(job["device"])
    missed = sorted(set(every) - set(given))
    unknown = sorted(set(given) - set(every))
    twice = sorted(name for name, devices in given.items() if len(devices) != len(set(devices)))
    for problem, names in [("in no job", missed), ("not in UITests", unknown), ("twice on one device", twice)]:
        if names:
            raise SystemExit(f"UI tests {problem}: {', '.join(names)}")


def main(arguments):
    if arguments[:1] == ["these"]:
        print(json.dumps(these(" ".join(arguments[1:]))))
        return
    dealt = jobs()
    if arguments[:1] == ["matrix"]:
        choice = arguments[1] if len(arguments) > 1 else "everything"
        print(json.dumps(dealt.get(choice, dealt["audit"] + dealt["flows"])))
        return
    for job in dealt["audit"] + dealt["flows"]:
        print(f"{job['name']}: {len(job['tests'].split())}")
    print(f"{len(tests())} tests, each in a job.")


if __name__ == "__main__":
    main(sys.argv[1:])
