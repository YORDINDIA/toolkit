#!/usr/bin/env python3
"""Generate one 256x256 WebP icon per tool id with the Agnes image API.

Usage:
  python3 scripts/gen_art.py --category images
  python3 scripts/gen_art.py --category developer --limit 10
  python3 scripts/gen_art.py --ids photo-editor,color-tools,unit-converter
  python3 scripts/gen_art.py --manifest /tmp/my-slice.json
  python3 scripts/gen_art.py --category utilities --dry-run

Reads the default manifest at scripts/icon-manifest.json unless --manifest
points at a slice file (JSON array of {id, name, category, subject}).
Calls ~/.claude/skills/agnes-ai/scripts/agnes.py via subprocess (that script
reads AGNES_AI_API_KEY itself; this script never touches the key).
Resumable: existing public/icons/<id>.webp files are skipped unless --force.
Ids in scripts/icon-fallbacks.json are skipped unless --include-fallbacks.
Writes /tmp/gen-results-<label>.json with ok / generated / skipped / failed.
Stdlib only, plus the cwebp binary (fallback: PIL, then sips).
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
DEFAULT_MANIFEST = REPO / "scripts" / "icon-manifest.json"
DEFAULT_FALLBACKS = REPO / "scripts" / "icon-fallbacks.json"
CATEGORY_META = REPO / "src" / "ui" / "lib" / "categoryMeta.ts"
DEFAULT_OUT_DIR = REPO / "public" / "icons"
DEFAULT_AGNES = Path.home() / ".claude" / "skills" / "agnes-ai" / "scripts" / "agnes.py"
SIZE_LIMIT = 25 * 1024  # 25 KB target per icon
TARGET = 256

# Per-category palettes from src/ui/lib/categoryMeta.ts (CATEGORY_VISUALS):
# bg tint + deep accent (light-theme accent). Parsed from categoryMeta.ts at
# runtime; FALLBACK_PALETTES below is the hardcoded map used if parsing fails.
FALLBACK_PALETTES = {
    "images":    {"tint": "#fff1eb", "accent": "#a5360b"},
    "pdf":       {"tint": "#fdecef", "accent": "#9e2a3b"},
    "data":      {"tint": "#e5f5f5", "accent": "#175861"},
    "developer": {"tint": "#e9f1fd", "accent": "#24528a"},
    "text":      {"tint": "#f1ecfd", "accent": "#5b3a9e"},
    "design":    {"tint": "#fbf1df", "accent": "#85520d"},
    "career":    {"tint": "#efeeeb", "accent": "#5e5b55"},
    "files":     {"tint": "#ecefef", "accent": "#2f5d5d"},
    "utilities": {"tint": "#e7f4eb", "accent": "#1e6b3a"},
    "business":  {"tint": "#fdf0e5", "accent": "#99470d"},
    "social":    {"tint": "#fdecf4", "accent": "#942b5e"},
    "security":  {"tint": "#fbeae8", "accent": "#9e2e24"},
    "media":     {"tint": "#ebeafb", "accent": "#433e9e"},
}
DEFAULT_PALETTE = FALLBACK_PALETTES["utilities"]


def load_palettes():
    """Parse per-category accent/tint hexes from categoryMeta.ts.

    Falls back to FALLBACK_PALETTES if the file is unreadable or the parse
    does not cover exactly the hardcoded category set.
    """
    try:
        source = CATEGORY_META.read_text()
    except OSError:
        return dict(FALLBACK_PALETTES)
    parsed = {}
    pattern = re.compile(
        r'(\w+):\s*\{\s*accent:\s*"(#[0-9a-fA-F]{6})"[^}]*?tint:\s*"(#[0-9a-fA-F]{6})"'
    )
    for match in pattern.finditer(source):
        parsed[match.group(1)] = {"tint": match.group(3), "accent": match.group(2)}
    if set(parsed) == set(FALLBACK_PALETTES):
        return parsed
    return dict(FALLBACK_PALETTES)


PALETTES = load_palettes()
if "utilities" in PALETTES:
    DEFAULT_PALETTE = PALETTES["utilities"]


def load_fallback_ids():
    """Tool ids that render the lucide tile and must not get a generated icon.

    Read from scripts/icon-fallbacks.json (repo-root relative to this script,
    robust to cwd). Returns an empty set with a warning if unreadable/malformed.
    """
    try:
        parsed = json.loads(DEFAULT_FALLBACKS.read_text())
    except (OSError, ValueError) as exc:
        print(f"warning: cannot read {DEFAULT_FALLBACKS}: {exc}", file=sys.stderr)
        return set()
    if not isinstance(parsed, list):
        print(f"warning: {DEFAULT_FALLBACKS} is not a JSON array", file=sys.stderr)
        return set()
    return {item for item in parsed if isinstance(item, str)}

PROMPT_TEMPLATE = (
    "Flat spot illustration app icon, centered single subject on a solid pale "
    "background {tint}: {subject}. Depict one concrete physical object or "
    "scene, never an abstract symbol, glyph, character, hashtag, or "
    "mathematical sign. Main shapes in deep accent {accent} with "
    "simple complementary flat colors, bold clean silhouette, generous margin "
    "around the subject, legible at 48 pixels. absolutely no text, no letters, "
    "no numbers, no words, no alphabet characters, no logo, no watermark, "
    "no signature, no UI screenshot, no border frame."
)


def build_prompt(entry):
    pal = PALETTES.get(entry.get("category", ""), DEFAULT_PALETTE)
    subject = (entry.get("subject") or entry.get("name") or entry["id"]).strip()
    return PROMPT_TEMPLATE.format(tint=pal["tint"], accent=pal["accent"], subject=subject)


def convert_to_webp(png_path, webp_path):
    """PNG -> 256x256 WebP, re-encoding at lower quality until <= SIZE_LIMIT."""
    webp_path.parent.mkdir(parents=True, exist_ok=True)
    cwebp = shutil.which("cwebp")
    if cwebp:
        last_err = ""
        for quality in (82, 72, 62, 52, 42):
            try:
                r = subprocess.run(
                    [cwebp, "-q", str(quality), "-resize", str(TARGET), str(TARGET),
                     str(png_path), "-o", str(webp_path)],
                    capture_output=True, text=True, timeout=180,
                )
            except subprocess.TimeoutExpired:
                last_err = "cwebp timed out after 180s"
                continue
            if r.returncode != 0 or not webp_path.exists() or webp_path.stat().st_size == 0:
                last_err = (r.stderr or r.stdout or "cwebp failed")[-500:]
                continue
            if webp_path.stat().st_size <= SIZE_LIMIT or quality == 42:
                return webp_path.stat().st_size
        raise RuntimeError(f"cwebp failed: {last_err}")
    # Fallback: PIL if importable.
    try:
        from PIL import Image
    except ImportError:
        Image = None
    if Image is not None:
        im = Image.open(png_path).convert("RGB")
        side = min(im.size)
        left, top = (im.width - side) // 2, (im.height - side) // 2
        im = im.crop((left, top, left + side, top + side)).resize(
            (TARGET, TARGET), Image.LANCZOS)
        for quality in (82, 72, 62, 52, 42):
            im.save(webp_path, "WEBP", quality=quality, method=6)
            if webp_path.stat().st_size <= SIZE_LIMIT or quality == 42:
                return webp_path.stat().st_size
    # Last resort: sips (WebP output is unsupported on some macOS versions).
    sips = shutil.which("sips")
    if sips:
        try:
            r = subprocess.run(
                [sips, "-s", "format", "webp", "-z", str(TARGET), str(TARGET),
                 str(png_path), "--out", str(webp_path)],
                capture_output=True, text=True, timeout=180,
            )
        except subprocess.TimeoutExpired:
            raise RuntimeError("no working converter (sips timed out after 180s)")
        if r.returncode == 0 and webp_path.exists() and webp_path.stat().st_size > 0:
            return webp_path.stat().st_size
        raise RuntimeError(f"no working converter (sips: {(r.stderr or '')[-300:]})")
    raise RuntimeError("no working converter found (need cwebp, PIL, or sips)")


def generate_one(entry, out_dir, agnes_path, force):
    """Return (status, size_or_error). status: generated|skipped|failed.

    Conversion writes to a temp file in the destination directory and is
    moved onto the target with os.replace only on success, so a failure
    never deletes or corrupts an existing good icon.
    """
    tid = entry["id"]
    webp_path = out_dir / f"{tid}.webp"
    # Zero-byte files count as missing and are regenerated.
    if webp_path.exists() and webp_path.stat().st_size > 0 and not force:
        return "skipped", webp_path.stat().st_size
    prompt = build_prompt(entry)
    last_err = "unknown error"
    out_dir.mkdir(parents=True, exist_ok=True)
    for _attempt in range(2):  # initial try + one retry
        with tempfile.TemporaryDirectory(prefix="gen-art-") as td:
            png_path = Path(td) / f"{tid}.png"
            try:
                r = subprocess.run(
                    [sys.executable, str(agnes_path), "image", prompt,
                     "--size", "1K", "--ratio", "1:1", "-o", str(png_path)],
                    capture_output=True, text=True, timeout=180,
                )
            except subprocess.TimeoutExpired:
                last_err = "agnes timed out after 180s"
                continue
            if r.returncode != 0 or not png_path.exists() or png_path.stat().st_size == 0:
                tail = ((r.stderr or "") + (r.stdout or ""))[-500:].strip()
                last_err = f"agnes exit {r.returncode}: {tail}"
                continue
            fd, tmp_name = tempfile.mkstemp(
                prefix=f".{tid}-", suffix=".webp", dir=str(out_dir))
            os.close(fd)
            tmp_path = Path(tmp_name)
            try:
                size = convert_to_webp(png_path, tmp_path)
                os.replace(tmp_path, webp_path)
                return "generated", size
            except Exception as exc:  # converter failure: retry whole generation once
                last_err = f"convert: {exc}"
                continue
            finally:
                if tmp_path.exists():
                    tmp_path.unlink()
    # On failure remove only the temp file (handled above); never delete
    # or corrupt the existing destination file.
    return "failed", last_err


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--category", help="only entries in this category")
    ap.add_argument("--ids", help="comma-separated tool ids")
    ap.add_argument("--manifest", help="slice manifest JSON (default: scripts/icon-manifest.json)")
    ap.add_argument("--out-dir", default=str(DEFAULT_OUT_DIR))
    ap.add_argument("--agnes-path", default=str(DEFAULT_AGNES))
    ap.add_argument("--limit", type=int, default=0, help="stop after N entries (0 = all)")
    ap.add_argument("--force", action="store_true", help="regenerate existing icons")
    ap.add_argument("--include-fallbacks", action="store_true",
                    help="also generate icons for ids in scripts/icon-fallbacks.json (skipped by default)")
    ap.add_argument("--dry-run", action="store_true", help="print plan + prompts, call no API")
    args = ap.parse_args()

    manifest_path = Path(args.manifest) if args.manifest else DEFAULT_MANIFEST
    entries = json.loads(manifest_path.read_text())
    if args.category:
        entries = [e for e in entries if e.get("category") == args.category]
    if args.ids:
        wanted = [i.strip() for i in args.ids.split(",") if i.strip()]
        by_id = {e["id"]: e for e in entries}
        missing = [i for i in wanted if i not in by_id]
        if missing:
            print(f"unknown ids (not in manifest slice): {', '.join(missing)}", file=sys.stderr)
            return 2
        entries = [by_id[i] for i in wanted]
    if args.limit:
        entries = entries[: args.limit]

    fallback_ids = set() if args.include_fallbacks else load_fallback_ids()
    skipped_fallbacks = [e["id"] for e in entries if e.get("id") in fallback_ids]
    if skipped_fallbacks:
        entries = [e for e in entries if e.get("id") not in fallback_ids]
        print(f"skipping {len(skipped_fallbacks)} fallback id(s) "
              f"(scripts/icon-fallbacks.json; pass --include-fallbacks to generate): "
              f"{', '.join(skipped_fallbacks)}")
    if not entries:
        print("no entries selected", file=sys.stderr)
        return 2

    label = args.category or (Path(args.manifest).stem if args.manifest else "ids")
    out_dir = Path(args.out_dir)
    results = {
        "label": label, "manifest": str(manifest_path), "out_dir": str(out_dir),
        "total_selected": len(entries),
        "ok": [], "generated": [], "skipped": [], "failed": [], "sizes": {},
        "skipped_fallbacks": skipped_fallbacks, "warnings": [],
    }
    print(f"{len(entries)} icon(s) selected (label={label}), out={out_dir}")
    for i, entry in enumerate(entries, 1):
        tid = entry["id"]
        if args.dry_run:
            print(f"[{i}/{len(entries)}] {tid} ({entry.get('category')}): {build_prompt(entry)}")
            results["ok"].append(tid)
            continue
        status, info = generate_one(entry, out_dir, Path(args.agnes_path), args.force)
        if status == "failed":
            results["failed"].append({"id": tid, "error": str(info)[:500]})
            print(f"[{i}/{len(entries)}] {tid}: FAILED {str(info)[:200]}")
        else:
            results["ok"].append(tid)
            results[status].append(tid)
            results["sizes"][tid] = info
            print(f"[{i}/{len(entries)}] {tid}: {status} {info} bytes")
            if isinstance(info, int) and info > SIZE_LIMIT:
                warning = f"output {info} bytes exceeds SIZE_LIMIT {SIZE_LIMIT} bytes (25 KB)"
                results["warnings"].append({"id": tid, "size": info, "warning": warning})
                print(f"[{i}/{len(entries)}] {tid}: WARNING {warning}")
    results_path = Path(f"/tmp/gen-results-{label}.json")
    if not args.dry_run:
        results_path.write_text(json.dumps(results, indent=2) + "\n")
        print(f"results: {results_path} "
              f"(ok={len(results['ok'])} generated={len(results['generated'])} "
              f"skipped={len(results['skipped'])} failed={len(results['failed'])})")
    return 1 if results["failed"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
