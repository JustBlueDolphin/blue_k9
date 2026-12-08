"""Prepare opaque GTA pouch textures from the registered training-item artwork."""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter, ImageOps

import narc_back
import weed_back


def prepare(icon_path, output_path):
    """Preserve the photographed faces at full size and fill UV gutters."""
    icon_path = Path(icon_path)
    source = Image.open(icon_path).convert("RGBA")
    if source.width != source.height:
        raise ValueError("Training icon must be a registered square image")
    size = source.width
    rgba = np.asarray(source)
    colors = rgba[:, :, :3].copy()
    valid = rgba[:, :, 3] >= 190
    # The antialiased outline against white makes bright seams at the mip levels.
    # Extend the adjacent opaque fabric colors beyond the silhouette.
    for _ in range(max(8, size // 48)):
        sums = np.zeros(colors.shape, dtype=np.int32)
        weights = np.zeros(valid.shape, dtype=np.int32)
        for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
            neighbor = np.roll(valid, step, axis)
            sums += np.roll(colors, step, axis).astype(np.int32) * neighbor[..., None]
            weights += neighbor
        grow = ~valid & (weights > 0)
        colors[grow] = sums[grow] // weights[grow, None]
        valid |= grow
    colors[~valid] = (36, 36, 35)
    reference = Image.fromarray(colors)
    atlas = Image.new("RGB",source.size)
    atlas.paste(reference,(-round(size*36/256),0))
    weed = "weed" in icon_path.stem.lower()
    samples = [
        (93, 30, 167, 89) if weed else (65, 164, 138, 211),
        (105, 112, 127, 139) if weed else (119, 133, 148, 148),
        (62, 61, 69, 86) if weed else (120, 28, 142, 45),
        (174, 190, 175, 191) if weed else (191, 113, 193, 119),
    ]
    scale = size / 256
    rect = lambda bounds: tuple(round(n * scale) for n in bounds)
    for i, sample in enumerate(samples):
        swatch = reference.crop(rect(sample))
        if i < 3:
            # Remove the studio lighting gradient so stitching repeats without
            # large banners of dark/light fabric on the reverse of the pouch.
            rgb = np.asarray(swatch).astype(float)
            low = np.asarray(swatch.filter(ImageFilter.GaussianBlur(3.2*scale))).astype(float)
            mean = np.median(rgb.reshape(-1,3),axis=0)
            strength = .69 if i == 0 else .85
            weave = np.clip(mean*.90 + strength*(rgb-low),0,255)
            swatch = Image.fromarray(weave.astype("uint8"))
            swatch = swatch.resize((max(1,round(swatch.width*.49)), max(1,round(swatch.height*.74))),
                                   Image.Resampling.LANCZOS)
        else:
            swatch = Image.new("RGB",(8,8),(92,90,85) if weed else (95,96,96))
        # Reflected repeats keep the seams continuous on the unphotographed faces.
        target = rect([(184,0,256,161),(184,161,256,214),(184,214,220,256),
                       (220,214,256,256)][i])
        w, h = target[2] - target[0], target[3] - target[1]
        patch = Image.new("RGB", (w, h))
        for row, y in enumerate(range(0, h, swatch.height)):
            for col, x in enumerate(range(0, w, swatch.width)):
                piece = ImageOps.mirror(swatch) if col % 2 else swatch
                patch.paste(ImageOps.flip(piece) if row % 2 else piece, (x, y))
        atlas.paste(patch, target[:2])
    back = weed_back if weed else narc_back
    back.bake(atlas).save(output_path)
