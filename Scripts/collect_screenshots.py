"""Turns test result bundles into small, clearly named JPEGs.

Usage: collect_screenshots.py <output folder> <result.xcresult>...
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

output, bundles = Path(sys.argv[1]), sys.argv[2:]
output.mkdir(parents=True, exist_ok=True)
for old in output.glob("*.jpg"):
    old.unlink()

for bundle in bundles:
    with tempfile.TemporaryDirectory() as raw:
        subprocess.run(
            ["xcrun", "xcresulttool", "export", "attachments", "--path", bundle, "--output-path", raw], check=True
        )
        for test in json.loads((Path(raw) / "manifest.json").read_text()):
            for item in test["attachments"]:
                # Xcode names them "<our name>_0_<id>.png"; anything else is Xcode's own extra.
                name, marker, _ = item["suggestedHumanReadableName"].partition("_0_")
                if not marker or "-" not in name or " " in name:
                    continue
                source, target = Path(raw) / item["exportedFileName"], output / f"{name}.jpg"
                subprocess.run(
                    ["sips", "-s", "format", "jpeg", "-s", "formatOptions", "80", "-Z", "1600", source, "--out", target],
                    check=True, stdout=subprocess.DEVNULL,
                )
                print(target)

if not list(output.glob("*.jpg")):
    sys.exit("No screenshots were found in the test results")
