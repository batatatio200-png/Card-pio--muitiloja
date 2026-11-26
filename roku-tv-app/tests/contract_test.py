#!/usr/bin/env python3
"""Static and fixture contracts for the isolated Roku SceneGraph demo."""
from pathlib import Path
import json
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
REQUIRED_MANIFEST = {
    "title", "major_version", "minor_version", "build_version",
    "mm_icon_focus_hd", "mm_icon_focus_fhd", "splash_screen_hd",
    "splash_screen_sd", "splash_screen_fhd", "ui_resolutions",
}


def fail(message: str) -> None:
    raise SystemExit(f"FAIL: {message}")


def main() -> None:
    manifest_path = ROOT / "manifest"
    if not manifest_path.is_file() or not manifest_path.read_bytes().endswith(b"\n"):
        fail("Roku manifest is missing or has no final newline")
    attrs = {}
    for number, raw in enumerate(manifest_path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            fail(f"manifest line {number} is not name=value")
        key, value = line.split("=", 1)
        if key in attrs or not value:
            fail(f"duplicate or empty manifest entry: {key}")
        attrs[key] = value
    missing = REQUIRED_MANIFEST - attrs.keys()
    if missing:
        fail(f"manifest missing required keys: {sorted(missing)}")
    for key in ("major_version", "minor_version", "build_version"):
        if not re.fullmatch(r"\d+", attrs[key]):
            fail(f"{key} must be numeric")
    for key in ("mm_icon_focus_hd", "mm_icon_focus_fhd", "splash_screen_hd", "splash_screen_sd", "splash_screen_fhd"):
        value = attrs[key]
        if not value.startswith("pkg:/images/") or not (ROOT / value.removeprefix("pkg:/")).is_file():
            fail(f"{key} must refer to an existing local asset")

    scene_path = ROOT / "components" / "RokuDraftScene.xml"
    try:
        scene = ET.parse(scene_path).getroot()
    except (ET.ParseError, OSError) as exc:
        fail(f"SceneGraph XML is invalid or missing: {exc}")
    if scene.tag != "component" or scene.attrib.get("name") != "RokuDraftScene" or scene.attrib.get("extends") != "Scene":
        fail("scene must define RokuDraftScene extending Scene")
    ids = {node.attrib.get("id") for node in scene.iter()}
    required_nodes = {"titleLabel", "descriptionLabel", "positionLabel", "statusLabel", "slideTimer", "pausedLabel"}
    if not required_nodes.issubset(ids):
        fail(f"scene misses player nodes: {sorted(required_nodes - ids)}")

    scene_brs = ROOT / "components" / "RokuDraftScene.brs"
    main_brs = ROOT / "source" / "main.brs"
    for path in (scene_brs, main_brs):
        if not path.is_file():
            fail(f"BrightScript source missing: {path.relative_to(ROOT)}")
    behavior = scene_brs.read_text(encoding="utf-8")
    for token in ('function onKeyEvent', '"right"', '"left"', '"up"', '"down"', '"OK"', '"options"', 'observeField("fire"', 'timer.control = "start"', '"pkg:/content/demo-playlist.json"'):
        if token not in behavior:
            fail(f"native local-player contract missing {token}")
    if "roUrlTransfer" in behavior or "roUrlTransfer" in main_brs.read_text(encoding="utf-8"):
        fail("network transfer code is not permitted in this isolated local demo")

    fixture_path = ROOT / "content" / "demo-playlist.json"
    try:
        fixture = json.loads(fixture_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        fail(f"local playlist fixture is invalid: {exc}")
    if not isinstance(fixture, list) or len(fixture) < 2:
        fail("local demo playlist needs at least two items")
    for index, item in enumerate(fixture):
        if not isinstance(item, dict) or not isinstance(item.get("title"), str) or not item["title"].strip():
            fail(f"fixture item {index} must have a title")
        if not isinstance(item.get("description"), str):
            fail(f"fixture item {index} must have a description")
        if not isinstance(item.get("durationSeconds"), int) or not 5 <= item["durationSeconds"] <= 300:
            fail(f"fixture item {index} duration must be 5–300 seconds")

    # Executable/package data remains offline-only. URLs in README are documentation.
    code_paths = [manifest_path, scene_path, scene_brs, main_brs, fixture_path]
    forbidden = re.compile(r"https?://|wss?://|\b(api[_-]?key|access[_-]?token|service[_-]?role|secret)\b", re.I)
    for path in code_paths:
        if forbidden.search(path.read_text(encoding="utf-8")):
            fail(f"endpoint or credential-like marker in {path.relative_to(ROOT)}")
    if 'CreateScene("RokuDraftScene")' not in main_brs.read_text(encoding="utf-8"):
        fail("BrightScript entry point does not launch the SceneGraph player")
    print("PASS: manifest/assets, SceneGraph player controls, local playlist fixture, and offline-only package contract")


if __name__ == "__main__":
    main()
