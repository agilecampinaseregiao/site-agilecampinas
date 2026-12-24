#!/usr/bin/env python3
"""Remove a solid light page-background from a logo image.

Keeps any enclosed white/light design element intact (e.g. a card or
text box that is part of the logo's own art), because only the
background region *connected to the image's outer border* is made
transparent (flood fill), not every light pixel in the image. Trims
the result to the tight bounding box of what's left.

Dev-only tool, not part of the site's runtime. Needs:
    pip install pillow numpy scipy

Usage:
    python3 scripts/process-logo.py SOURCE.png public/logo.png
    python3 scripts/process-logo.py SOURCE.png public/logo.png --threshold 240 --pad 10
"""

import argparse

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", help="input image (png/jpg), any size")
    parser.add_argument("dest", help="output path, e.g. public/logo.png")
    parser.add_argument(
        "--threshold",
        type=int,
        default=245,
        help="0-255; a pixel counts as background-colored above this on every channel (default: 245)",
    )
    parser.add_argument(
        "--pad", type=int, default=6, help="pixels of padding to keep around the trimmed content"
    )
    parser.add_argument(
        "--feather",
        type=float,
        default=1.2,
        help="gaussian blur radius applied to the alpha mask, to soften jagged edges",
    )
    args = parser.parse_args()

    src = Image.open(args.source).convert("RGB")
    arr = np.array(src)

    near_light = (
        (arr[:, :, 0] > args.threshold)
        & (arr[:, :, 1] > args.threshold)
        & (arr[:, :, 2] > args.threshold)
    )

    labeled, _ = ndimage.label(near_light, structure=np.ones((3, 3)))
    h, w = near_light.shape
    border_labels = (
        set(labeled[0, :].tolist())
        | set(labeled[-1, :].tolist())
        | set(labeled[:, 0].tolist())
        | set(labeled[:, -1].tolist())
    )
    border_labels.discard(0)
    background_mask = np.isin(labeled, list(border_labels))

    alpha = np.where(background_mask, 0, 255).astype(np.uint8)
    alpha_img = Image.fromarray(alpha, mode="L").filter(ImageFilter.GaussianBlur(radius=args.feather))
    alpha = np.array(alpha_img)

    rgba = np.dstack([arr, alpha])
    out = Image.fromarray(rgba, mode="RGBA")

    content = alpha > 10
    rows = np.any(content, axis=1)
    cols = np.any(content, axis=0)
    if not rows.any():
        raise SystemExit("Nothing but background detected — try a lower --threshold.")

    y0, y1 = np.where(rows)[0][[0, -1]]
    x0, x1 = np.where(cols)[0][[0, -1]]
    y0 = max(0, y0 - args.pad)
    x0 = max(0, x0 - args.pad)
    y1 = min(h - 1, y1 + args.pad)
    x1 = min(w - 1, x1 + args.pad)

    cropped = out.crop((x0, y0, x1 + 1, y1 + 1))
    cropped.save(args.dest)
    print(f"saved {args.dest} ({cropped.width}x{cropped.height}, transparent background)")


if __name__ == "__main__":
    main()
