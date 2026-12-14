#!/usr/bin/env python3
"""Add the git-sourced Intempt pod to an app Podfile's target block.

CocoaPods trunk is read-only, so intempt-swift is consumed from its git tag. The tag is derived
from the same pin in IntemptReactNative.podspec that `s.dependency 'Intempt', ...` uses, so CI and
a consumer resolve one version. Usage: add-intempt-pod.py <Podfile>
"""

import re
import sys
from pathlib import Path

URL = "https://github.com/intempt/intempt-swift.git"
POD_LINE = "pod 'Intempt', :git => '%s', :tag => 'v%%s'" % URL


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: add-intempt-pod.py <Podfile>")
    podfile_path = Path(sys.argv[1])
    root = Path(__file__).resolve().parent.parent
    podspec = (root / "IntemptReactNative.podspec").read_text()
    match = re.search(r"s\.dependency\s+'Intempt',\s*'([^']+)'", podspec)
    if not match:
        sys.exit("could not read the Intempt pin out of IntemptReactNative.podspec")

    line = POD_LINE % match.group(1)
    podfile = podfile_path.read_text()
    if "pod 'Intempt'" in podfile:
        print(f"already present: {line}")
        return

    lines = podfile.splitlines()
    for index, text in enumerate(lines):
        if re.match(r"^\s*target\s+['\"].*['\"]\s+do\s*$", text):
            indent = re.match(r"^(\s*)", text).group(1) + "  "
            lines.insert(index + 1, indent + line)
            podfile_path.write_text("\n".join(lines) + "\n")
            print(f"added: {line}")
            return
    sys.exit(f"no app target block found in {podfile_path}")


if __name__ == "__main__":
    main()
