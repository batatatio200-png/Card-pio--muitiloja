#!/usr/bin/env python3
"""Static contract checks for the Roku-only draft shell; uses Python stdlib."""
from pathlib import Path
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
    if not manifest_path.is_file():
        fail("Roku manifest is missing")

    attrs = {}
    lines = manifest_path.read_text(encoding="utf-8").splitlines()
    if not lines or not manifest_path.read_bytes().endswith(b"\n"):
        fail("manifest must end with newline")
    for number, line in enumerate(lines, 1):
        line = line.strip()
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
    if not re.fullmatch(r"\d+", attrs["major_version"]):
        fail("major_version must be numeric")
    if not re.fullmatch(r"\d+", attrs["minor_version"]):
        fail("minor_version must be numeric")
    if not re.fullmatch(r"\d+", attrs["build_version"]):
        fail("build_version must be numeric")
    for key in ("mm_icon_focus_hd", "mm_icon_focus_fhd", "splash_screen_hd", "splash_screen_sd", "splash_screen_fhd"):
        value = attrs[key]
        if not value.startswith("pkg:/images/"):
            fail(f"{key} must point to a local pkg:/images asset")
        asset = ROOT / value.removeprefix("pkg:/")
        if not asset.is_file():
            fail(f"manifest asset does not exist: {value}")

    scene_path = ROOT / "components" / "RokuDraftScene.xml"
    try:
        scene = ET.parse(scene_path).getroot()
    except (ET.ParseError, OSError) as exc:
        fail(f"SceneGraph XML is invalid or missing: {exc}")
    if scene.tag != "component" or scene.attrib.get("name") != "RokuDraftScene" or scene.attrib.get("extends") != "Scene":
        fail("scene must define RokuDraftScene extending Scene")
    buttons = {node.attrib.get("id") for node in scene.iter("Button")}
    if not {"statusButton", "pairingButton"}.issubset(buttons):
        fail("scene must contain the two D-pad focus targets")
    scene_brs = ROOT / "components" / "RokuDraftScene.brs"
    main_brs = ROOT / "source" / "main.brs"
    for path in (scene_brs, main_brs):
        if not path.is_file():
            fail(f"BrightScript source missing: {path.relative_to(ROOT)}")
    behavior = scene_brs.read_text(encoding="utf-8")
    for token in ('function onKeyEvent', 'SetFocus(true)', '"right"', '"left"', '"up"', '"down"', '"OK"'):
        if token not in behavior:
            fail(f"remote focus contract missing {token}")

    # Source and manifest must remain local-only; links in README are documentation.
    code_paths = [manifest_path, scene_path, scene_brs, main_brs]
    forbidden = re.compile(r"https?://|wss?://|\b(api[_-]?key|access[_-]?token|service[_-]?role|secret)\b", re.I)
    for path in code_paths:
        if forbidden.search(path.read_text(encoding="utf-8")):
            fail(f"network endpoint or credential-like marker in {path.relative_to(ROOT)}")

    main_text = main_brs.read_text(encoding="utf-8")
    if "CreateScene(\"RokuDraftScene\")" not in main_text:
        fail("BrightScript entry point does not launch the draft scene")
    if "HTTP" in main_text.upper() or "roUrlTransfer" in main_text:
        fail("network behavior is prohibited in this placeholder shell")
    print("PASS: manifest, local assets, SceneGraph XML, BrightScript entrypoint, D-pad focus, and local-only contract")


if __name__ == "__main__":
    main()
