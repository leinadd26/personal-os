"""Copies screenshots exported by `xcresulttool export attachments` to readable names.

Usage: collect_screenshots.py <export folder> <output folder>
"""
import json
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

# XCTest appends "_<index>_<UUID>" to the attachment name.
SUFFIX = re.compile(r"_\d+_[0-9A-Fa-f-]{36}$")
OURS = re.compile(r"^(empty|filled|overview|interaction|planner|library|iphone|settings|progress|times|onboarding|island|lock|todos|routines|pc)-")


def png_size(path: Path) -> tuple:
    return struct.unpack(">II", path.read_bytes()[16:24])


def turn_upright(path: Path) -> None:
    """The simulator records landscape rotated clockwise in a portrait frame."""
    width, height = png_size(path)
    is_upright = "-portrait-" in path.name or path.name.startswith("todos-iphone-") or path.name.startswith("pc-") and "-landscape-" not in path.name
    if not is_upright and height > width:
        subprocess.run(["sips", "-r", "270", str(path)], check=True, stdout=subprocess.DEVNULL)


def main(source: Path, target: Path) -> int:
    target.mkdir(parents=True, exist_ok=True)
    count = 0
    for test in json.loads((source / "manifest.json").read_text()):
        for attachment in test.get("attachments", []):
            name = Path(attachment["suggestedHumanReadableName"])
            stem = SUFFIX.sub("", name.stem)
            if not OURS.match(stem):
                continue
            exported = Path(attachment["exportedFileName"])
            copy = target / f"{stem}{exported.suffix}"
            shutil.copy(source / exported, copy)
            turn_upright(copy)
            count += 1
    print(f"{count} screenshots")
    return 0 if count else 1


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2])))
