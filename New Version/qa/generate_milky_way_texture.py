"""Tone-map the ESA Gaia DR4 Cartesian PNG to a small transparent survey layer.

Usage: python qa/generate_milky_way_texture.py input.png assets/sky_milky_way_gaia.png
Dependencies: Pillow 13.0.0, NumPy 2.3.5.
"""
import hashlib
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageFilter, PngImagePlugin

SOURCE_SHA256 = "9ea21832d4f3b2bf5ed4b71a9ed5175528c013d656f69d130b64c628c2f98b02"
WIDTH, HEIGHT = 1024, 512


def convert(src, dst):
    src = Path(src)
    if hashlib.sha256(src.read_bytes()).hexdigest() != SOURCE_SHA256:
        raise ValueError("Expected the ESA Gaia DR4 Cartesian 2000x1000 source PNG")
    with Image.open(src) as source:
        luminance = np.asarray(source.convert("L"))
    # Smooth sub-degree stellar detail without blurring across the longitude
    # seam incorrectly. The app uses separately plotted stars for point sources.
    padding = 18
    padded = np.pad(luminance, ((0, 0), (padding, padding)), mode="wrap")
    blurred = Image.fromarray(padded).filter(ImageFilter.GaussianBlur(4))
    intensity = np.asarray(
        blurred.crop((padding, 0, padding + 2000, 1000)).resize(
            (WIDTH, HEIGHT), Image.Resampling.LANCZOS
        )
    ).astype(np.float64) / 255
    # Illustrative alpha mapping, not calibrated physical surface brightness.
    opacity = np.clip((intensity - 0.095) / 0.785, 0, 1) ** 1.24
    abs_latitudes = np.abs(90 - (np.arange(HEIGHT) + 0.5) * (180 / HEIGHT))
    fade = np.clip((88 - abs_latitudes) / 15, 0, 1)
    fade = fade * fade * (3 - 2 * fade)
    alpha = np.rint(255 * 0.34 * opacity * fade[:, None]).astype(np.uint8)
    result = Image.new("LA", (WIDTH, HEIGHT), 255)
    result.putalpha(Image.fromarray(alpha))
    metadata = PngImagePlugin.PngInfo()
    metadata.add_text("Source", "ESA/Gaia/DPAC, Gaia DR4; Acknowledgements: Sandro Moreira, Andre Moitinho, Gaia Archive Visualisation Service")
    metadata.add_text("License", "CC BY-SA 3.0 IGO; https://creativecommons.org/licenses/by-sa/3.0/igo/")
    metadata.add_text("Changes", "Celestify: grayscale, blur, downsample, alpha tone map and polar taper")
    result.save(dst, optimize=True, pnginfo=metadata)


if __name__ == "__main__":
    convert(*sys.argv[1:])
