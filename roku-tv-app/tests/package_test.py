#!/usr/bin/env python3
"""Build a ZIP-shaped Roku package in memory and verify archive-root layout."""
from pathlib import Path
from io import BytesIO
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
REQUIRED = {
    "manifest",
    "source/main.brs",
    "components/RokuDraftScene.xml",
    "components/RokuDraftScene.brs",
    "content/demo-playlist.json",
    "images/channel-icon-hd.png",
    "images/channel-icon-fhd.png",
    "images/splash-hd.png",
    "images/splash-sd.png",
    "images/splash-fhd.png",
}


def main() -> None:
    archive = BytesIO()
    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as package:
        for path in sorted(ROOT.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts:
                continue
            package.write(path, path.relative_to(ROOT).as_posix())
    with ZipFile(BytesIO(archive.getvalue())) as package:
        names = set(package.namelist())
        missing = REQUIRED - names
        if missing:
            raise SystemExit(f"FAIL: package misses {sorted(missing)}")
        if any(name.startswith("roku-tv-app/") for name in names):
            raise SystemExit("FAIL: archive must contain channel files at archive root")
        if "manifest" not in names or any("../" in name for name in names):
            raise SystemExit("FAIL: invalid package root path")
    print(f"PASS: root-layout ZIP created and checked ({len(names)} entries, {len(archive.getvalue())} bytes)")


if __name__ == "__main__":
    main()
