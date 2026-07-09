# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""
Converts random image (if no parameter is specified) or specified image to a 4-bit color to be loaded as initial memory (generated with claude)
To run:
uv run image_process/fetch_image.py [url-or-path]
"""

import io
import sys
import urllib.request
from pathlib import Path

from PIL import Image

WIDTH, HEIGHT = 640, 480
HERE = Path(__file__).resolve().parent
MEM_FILE = HERE / "image.mem"
SOURCE_COPY = HERE / "source.png"
DEFAULT_URL = f"https://picsum.photos/{WIDTH}/{HEIGHT}"


def load_image(source: str) -> Image.Image:
    if Path(source).is_file():
        return Image.open(source)
    req = urllib.request.Request(source, headers={"User-Agent": "framebuf-loader"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return Image.open(io.BytesIO(resp.read()))


def main() -> None:
    source = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_URL
    print(f"fetching {source}")
    img = load_image(source).convert("RGB")

    if img.size != (WIDTH, HEIGHT):
        print(f"resizing {img.size[0]}x{img.size[1]} -> {WIDTH}x{HEIGHT}")
        img = img.resize((WIDTH, HEIGHT), Image.LANCZOS)

    img.save(SOURCE_COPY)

    rgb = img.tobytes()
    with open(MEM_FILE, "w", newline="\n") as f:
        for i in range(0, len(rgb), 3):
            r, g, b = rgb[i], rgb[i + 1], rgb[i + 2]
            # 8-bit -> 4-bit per channel, rounded
            word = (
                ((r * 15 + 127) // 255 << 8)
                | ((g * 15 + 127) // 255 << 4)
                | ((b * 15 + 127) // 255)
            )
            f.write(f"{word:03x}\n")

    print(f"wrote {MEM_FILE} ({WIDTH * HEIGHT} words), preview saved to {SOURCE_COPY}")


if __name__ == "__main__":
    main()
