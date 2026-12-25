"""Turns a recording of motion.yml into one contact sheet per step.

Usage: python -I motion_sheets.py <folder with video.mp4, start.txt, steps.txt> <output folder> [lag]
The simulator's video can run behind the clock: lag is by how many seconds.
Only frames that differ visibly from the previous one are kept, so sheets show the motion itself.
Needs ffmpeg, numpy and Pillow.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

WIDTH, HEIGHT = 726, 500
COLUMNS, ROWS = 3, 5


def main(source: Path, target: Path, lag: float = 0) -> None:
    video = str(source / "video.mp4")
    offset = float((source / "start.txt").read_text()) - lag
    steps = [line.split() for line in (source / "steps.txt").read_text().splitlines()]
    steps = [(name, float(a) - offset, float(b) - offset) for name, a, b in steps]
    times = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "frame=pts_time", "-of", "csv=p=0", video],
        capture_output=True, text=True, check=True).stdout.split()
    # Frames are stored in portrait; some videos carry a wrong rotation tag on top.
    reader = subprocess.Popen(
        ["ffmpeg", "-v", "quiet", "-noautorotate", "-i", video, "-vf", f"transpose=2,scale={WIDTH}:{HEIGHT}",
         "-fps_mode", "passthrough", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"], stdout=subprocess.PIPE)
    kept = {name: [] for name, _, _ in steps}
    previous = None
    for time in times:
        data = reader.stdout.read(WIDTH * HEIGHT * 3)
        if len(data) < WIDTH * HEIGHT * 3:
            break
        frame = np.frombuffer(data, np.uint8).reshape(HEIGHT, WIDTH, 3)
        time = float(time.strip(","))
        # The status bar's clock is not motion.
        changed = previous is None or (np.abs(frame[20:].astype(int) - previous[20:]).max(2) > 24).sum() > 60
        for name, start, end in steps:
            if start <= time <= end and (changed or not kept[name]):
                kept[name].append((time - start, frame))
                previous = frame
    target.mkdir(parents=True, exist_ok=True)
    for name, frames in kept.items():
        if not frames:
            print(name, "no motion")
            continue
        count = min(len(frames), COLUMNS * ROWS)
        chosen = [frames[i] for i in np.linspace(0, len(frames) - 1, count).round().astype(int)]
        rows = -(-count // COLUMNS)
        sheet = Image.new("RGB", (COLUMNS * (WIDTH + 6), rows * (HEIGHT + 6)), "red")
        for i, (time, frame) in enumerate(chosen):
            image = Image.fromarray(frame)
            ImageDraw.Draw(image).text((8, HEIGHT - 16), f"{time:.2f}s", fill="red")
            sheet.paste(image, (i % COLUMNS * (WIDTH + 6), i // COLUMNS * (HEIGHT + 6)))
        sheet.save(target / f"{name}.jpg", quality=88)
        print(name, len(frames), "frames")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]), float(sys.argv[3]) if len(sys.argv) > 3 else 0)
