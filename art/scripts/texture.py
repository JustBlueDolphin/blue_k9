"""Prepare per-prop atlases from the original inventory artwork."""
from pathlib import Path
import pouch_texture
import rigid_textures

ROOT = Path(__file__).resolve().parents[1]
references = ROOT / "references"
work = ROOT / "work"
work.mkdir(exist_ok=True)
for suffix in ("weed", "narcotics"):
    pouch_texture.prepare(references / f"k9_training_{suffix}.webp", work / f"blue_k9_{suffix}_atlas.png")
rigid_textures.make_textures(references, work)
