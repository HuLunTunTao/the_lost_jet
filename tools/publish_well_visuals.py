"""Stage a reviewed bake in a chosen Godot res:// directory; no network or git writes."""
import argparse, hashlib, json, shutil
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("source", type=Path)
ap.add_argument("--target", type=Path, default=Path("resource/rpg/well_visuals"))
args = ap.parse_args()
root = Path(__file__).resolve().parents[1]
target = (root / args.target).resolve()
target.relative_to(root)
manifest = json.loads((args.source / "baked.json").read_text())
rows = []
for key, row in sorted(manifest.items()):
    if len(key) != 64 or any(c not in "0123456789abcdef" for c in key) or row["file"] != key + ".png":
        raise ValueError(f"Invalid entry {key}")
    source = args.source / row["file"]
    if hashlib.sha256(source.read_bytes()).hexdigest() != row["sha256"]:
        raise ValueError(f"Digest mismatch {key}")
    rows.append((key, source))
target.mkdir(parents=True, exist_ok=True)
lines = ['[gd_resource type="Resource" format=3]', '', '[ext_resource type="Script" path="res://scripts/rpg/well_visual_manifest.gd" id="script"]']
images = []
for i, (key, source) in enumerate(rows):
    file = target / source.name
    shutil.copyfile(source, file)
    lines.append(f'[ext_resource type="Texture2D" path="res://{file.relative_to(root).as_posix()}" id="i{i}"]')
    images.append(f'"{key}": ExtResource("i{i}")')
lines += ['', '[resource]', 'script = ExtResource("script")', 'images = {' + ', '.join(images) + '}', '']
(target / 'manifest.tres').write_text(chr(10).join(lines))
