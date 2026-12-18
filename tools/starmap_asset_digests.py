"""Refresh fallback SHA-256 values for exported projects without source files."""
from hashlib import sha256
from pathlib import Path
import json

root = Path(__file__).resolve().parents[1]
files = [p for prefix in ("resource/shader/space", "scene/vfx", "resource/shader/ui", "scripts/vfx",
                          "scripts/ui/component/well_preview_renderer.gd", "scripts/rpg/well_bodies.gd",
                          "scripts/rpg/well_snapshot.gd", "scripts/rpg/planet_appearance.gd", "scripts/rpg/well_star_def.gd",
                          "scene/ui/component/starmap/well_preview_renderer.tscn", "resource/sprite/station/station_twin_tower.png",
                          "resource/sprite/station/station_cross.png", "resource/sprite/station/station_trident.png",
                          "resource/sprite/station/station_qiming_port.png", "resource/sprite/station/station_qiming_port_artwork.tres")
         for base in [root / prefix] for p in ([base] if base.is_file() else sorted(base.glob("*")))
         if p.is_file() and p.suffix in {".gdshader", ".tres", ".tscn", ".gd", ".gdshaderinc", ".png"}]
hashes = {"res://" + p.relative_to(root).as_posix(): sha256(p.read_bytes()).hexdigest() for p in files}
content = json.dumps(hashes, sort_keys=True, indent="\t")
digest = sha256(content.encode()).hexdigest()
(root / "resource/rpg/well_visuals/asset_digests.gd").write_text(
    "extends RefCounted\n\n# 由 tools/starmap_asset_digests.py 生成。\nconst PIPELINE := " + json.dumps(digest)
    + "\nconst HASHES := " + content + "\n")
