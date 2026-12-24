#!/usr/bin/env python3
"""Build a circular favicon from a logo image.

Favicons are tiny, so a wide wordmark ("User Group / City") reads as
noise at 16-32px — only the icon mark (symbol only, no small text)
belongs here. Figure out that crop box visually first (open the logo,
note the pixel coordinates of just the symbol), then run this.

Dev-only tool, not part of the site's runtime. Needs:
    pip install pillow

Usage:
    # whole image, no cropping:
    python3 scripts/make-favicon.py public/logo.png public/favicon.png

    # crop to just the icon mark first (left top right bottom, in source pixels):
    python3 scripts/make-favicon.py public/logo.png public/favicon.png --crop 18 21 354 179
"""

import argparse

from PIL import Image, ImageDraw


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source")
    parser.add_argument("dest")
    parser.add_argument(
        "--crop",
        type=int,
        nargs=4,
        metavar=("LEFT", "TOP", "RIGHT", "BOTTOM"),
        help="pixel box in the source image to use (default: the whole image)",
    )
    parser.add_argument("--size", type=int, default=512, help="output canvas size in px")
    parser.add_argument(
        "--fill",
        default="#ffffff",
        help="circle background color, shown in any padding around the mark (default: white)",
    )
    parser.add_argument(
        "--content-ratio",
        type=float,
        default=0.8,
        help="how much of the circle's width the mark should fill (0-1, default 0.8)",
    )
    args = parser.parse_args()

    src = Image.open(args.source).convert("RGBA")
    mark = src.crop(tuple(args.crop)) if args.crop else src

    canvas = Image.new("RGBA", (args.size, args.size), args.fill)

    target_w = int(args.size * args.content_ratio)
    scale = target_w / mark.width
    target_h = int(mark.height * scale)
    mark_resized = mark.resize((target_w, target_h), Image.LANCZOS)

    x = (args.size - target_w) // 2
    y = (args.size - target_h) // 2
    canvas.paste(mark_resized, (x, y), mark_resized)

    mask = Image.new("L", (args.size, args.size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, args.size - 1, args.size - 1), fill=255)

    out = Image.new("RGBA", (args.size, args.size), (0, 0, 0, 0))
    out.paste(canvas, (0, 0), mask)
    out.save(args.dest)
    print(f"saved {args.dest} ({args.size}x{args.size}, circular, transparent corners)")


if __name__ == "__main__":
    main()
