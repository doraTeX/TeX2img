#!/usr/bin/env python3
"""The settings a new user starts with, read from the sources (the app is not launched): what matched braces enclose is
highlighted for new users, and an earlier user's profile without the value keeps it off, as before (TeXShop 54f7d1546).
--mutations changes key parts and the test must fail."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
CONTROLLER = ROOT / "Sources/Controllers/ControllerG.swift"
SETTINGS = ROOT / "Sources/Settings/ControllerG+Settings.swift"


def check(controller, settings):
    failures = []
    start = controller.find("        if !loadLastProfileSuccess {\n")
    end = controller.find("\n        }\n", start)
    branch = controller[start:end] if start >= 0 and end > start else ""
    if "            profileController.initProfiles()\n" not in branch:
        failures.append("the branch of a new user is found")
    if not re.search(r"^\s*highlightContentCheckBox\.state = \.on$", branch, re.M):
        failures.append("a new user has the highlight of what matched braces enclose on")
    # The switch is off until a profile or the branch of a new user sets it, and a profile without the value has it off.
    if "        highlightContentCheckBox.state = aProfile.boolForKey(HighlightContentKey) ? .on : .off\n" not in controller:
        failures.append("a profile without the value has the highlight off")
    if "        highlightContentCheckBox = makeSwitch(refresh)\n" not in settings:
        failures.append("the switch is made off")
    if "            currentProfile[HighlightContentKey] = highlightContentCheckBox.state.rawValue\n" not in controller:
        failures.append("the value is saved in the profile")
    # The branch of a new user comes after the profile is read, so an earlier user's value is never replaced.
    if controller.find("loadLastProfileSuccess = adoptProfileDuringLauching()") > start:
        failures.append("the profile is read before the branch of a new user")
    return failures


MUTATIONS = [
    ("            highlightContentCheckBox.state = .on\n", "", "new users have it off"),
    ("aProfile.boolForKey(HighlightContentKey) ? .on : .off", "(aProfile[HighlightContentKey] == nil || aProfile.boolForKey(HighlightContentKey)) ? .on : .off",
     "earlier users without the value have it on"),
]


def main():
    controller, settings = CONTROLLER.read_text(encoding="utf-8"), SETTINGS.read_text(encoding="utf-8")
    failures = check(controller, settings)
    for f in failures:
        print("FAIL: " + f, file=sys.stderr)
    if failures:
        return 1
    print("PASS: new users highlight what matched braces enclose, earlier users keep their value")
    if "--mutations" in sys.argv:
        for old, new, label in MUTATIONS:
            assert controller.count(old) == 1, label
            if not check(controller.replace(old, new), settings):
                print(f"FAIL: the mutation went unnoticed: {label}")
                return 1
            print(f"DETECTED {label}")
        moved = controller.replace("            highlightContentCheckBox.state = .on\n", "").replace(
            "        let completionPath = ", "        highlightContentCheckBox.state = .on\n        let completionPath = ", 1)
        if not check(moved, settings):
            print("FAIL: the mutation went unnoticed: the highlight turned on for every user")
            return 1
        print("DETECTED the highlight turned on for every user")
    return 0


if __name__ == "__main__":
    sys.exit(main())
