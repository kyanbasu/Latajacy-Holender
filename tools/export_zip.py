#!/usr/bin/env python3
"""Expand a packwiz .mrpack into a plain zip of jars and configs.

packwiz itself only exports metadata archives (`.mrpack` and the CurseForge
zip). Some servers want a conventional archive that can be extracted straight
into the server directory. This tool:

  1. reads `modrinth.index.json` from the .mrpack,
  2. downloads every file required by the requested side,
  3. verifies the manifest hashes,
  4. copies `overrides/` (configs, bundled jars, docs), and
  5. writes a normal .zip with `mods/`, `config/`, etc. at the root.

Usage:
  python3 tools/export_zip.py pack.mrpack -o server.zip --role server

The wrapper scripts (tools/export.sh / tools/export.bat) call this
automatically when given `--zip`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

try:  # Python 3.11+
    import tomllib
except ModuleNotFoundError:  # pragma: no cover
    tomllib = None

USER_AGENT = "Latajacy-Holender-export/1.0"


def hash_file(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_hashes(path: Path, hashes: dict[str, str]) -> bool:
    for algorithm in ("sha512", "sha1"):
        expected = hashes.get(algorithm)
        if expected:
            return hash_file(path, algorithm) == expected
    return True


def load_mod_sides(pack_dir: Path) -> dict[str, str]:
    """Map `mods/*.pw.toml` filenames to their packwiz side."""
    sides: dict[str, str] = {}
    for meta in (pack_dir / "mods").glob("*.pw.toml"):
        text = meta.read_text(encoding="utf-8", errors="replace")
        filename = None
        side = "both"
        if tomllib is not None:
            try:
                data = tomllib.loads(text)
                filename = data.get("filename")
                side = data.get("side", "both")
            except Exception:
                filename = None
        if not filename:
            match = re.search(r'^\s*filename\s*=\s*"([^"]+)"', text, re.MULTILINE)
            if match:
                filename = match.group(1)
            match = re.search(r'^\s*side\s*=\s*"([^"]+)"', text, re.MULTILINE)
            if match:
                side = match.group(1)
        if filename:
            sides[filename] = side
    return sides


def download_file(entry: dict, destination: Path, cache_dir: Path) -> str:
    hashes = entry.get("hashes") or {}
    key = hashes.get("sha512") or hashes.get("sha1")
    destination.parent.mkdir(parents=True, exist_ok=True)

    if key:
        cached = cache_dir / key
        if cached.is_file() and verify_hashes(cached, hashes):
            shutil.copyfile(cached, destination)
            return "cache"

    urls = entry.get("downloads") or []
    if not urls:
        raise RuntimeError("no download URLs in manifest")

    errors: list[str] = []
    for url in urls:
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(request, timeout=120) as response:
                with destination.open("wb") as handle:
                    shutil.copyfileobj(response, handle)
            if not verify_hashes(destination, hashes):
                destination.unlink(missing_ok=True)
                errors.append(f"{url}: hash mismatch")
                continue
            if key:
                cache_dir.mkdir(parents=True, exist_ok=True)
                partial = cache_dir / (key + ".part")
                shutil.copyfile(destination, partial)
                partial.replace(cache_dir / key)
            return url
        except (urllib.error.URLError, OSError, TimeoutError) as error:
            destination.unlink(missing_ok=True)
            errors.append(f"{url}: {error}")

    raise RuntimeError("; ".join(errors))


def safe_relative(path: str) -> Path:
    candidate = Path(path)
    if candidate.is_absolute() or not candidate.parts or ".." in candidate.parts:
        raise RuntimeError(f"unsafe path in manifest: {path!r}")
    return candidate


def expand(mrpack: Path, output: Path, role: str, cache_dir: Path, pack_dir: Path, jobs: int) -> None:
    work_dir = Path(tempfile.mkdtemp(prefix="holender-plain-"))
    try:
        with zipfile.ZipFile(mrpack) as archive:
            archive.extractall(work_dir)

        manifest = json.loads((work_dir / "modrinth.index.json").read_text(encoding="utf-8"))
        entries = []
        for entry in manifest.get("files", []):
            env = entry.get("env") or {}
            if env.get(role, "required") == "unsupported":
                continue
            entries.append(entry)

        staging = work_dir / "staging"
        staging.mkdir()

        print(f"Downloading {len(entries)} files for the {role} side...")
        failures: list[str] = []
        completed = 0

        def fetch(entry: dict) -> None:
            relative = safe_relative(entry["path"])
            download_file(entry, staging / relative, cache_dir)

        with ThreadPoolExecutor(max_workers=jobs) as pool:
            futures = {pool.submit(fetch, entry): entry for entry in entries}
            for future in as_completed(futures):
                completed += 1
                entry = futures[future]
                try:
                    future.result()
                except Exception as error:
                    failures.append(f"{entry.get('path')}: {error}")
                if completed % 20 == 0 or completed == len(entries):
                    print(f"  {completed}/{len(entries)}")

        if failures:
            print("Failed downloads:", file=sys.stderr)
            for failure in failures:
                print(f"  {failure}", file=sys.stderr)
            raise SystemExit(1)

        overrides = work_dir / "overrides"
        sides = load_mod_sides(pack_dir)
        copied = 0
        if overrides.is_dir():
            for source in overrides.rglob("*"):
                if source.is_dir():
                    continue
                relative = source.relative_to(overrides)
                if relative.parts[:1] == ("mods",) and source.suffix.lower() == ".jar":
                    side = sides.get(source.name)
                    if side == "client" and role == "server":
                        continue
                    if side == "server" and role == "client":
                        continue
                destination = staging / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, destination)
                copied += 1

        output.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for path in sorted(staging.rglob("*")):
                if path.is_file():
                    archive.write(path, path.relative_to(staging).as_posix())

        size_mb = output.stat().st_size / (1024 * 1024)
        print(f"Wrote {output} ({size_mb:.1f} MiB: {len(entries)} downloads, {copied} override files)")
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mrpack", type=Path, help=".mrpack to expand")
    parser.add_argument("-o", "--output", type=Path, required=True, help="plain .zip to write")
    parser.add_argument("--role", choices=("server", "client"), default="server", help="side to include (default: server)")
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache" / "holender-plain", help="download cache")
    parser.add_argument("--pack-dir", type=Path, default=Path(__file__).resolve().parents[1], help="packwiz pack root")
    parser.add_argument("--jobs", type=int, default=6, help="parallel downloads (default: 6)")
    args = parser.parse_args()

    if not args.mrpack.is_file():
        raise SystemExit(f"mrpack not found: {args.mrpack}")

    expand(args.mrpack, args.output, args.role, args.cache, args.pack_dir, args.jobs)


if __name__ == "__main__":
    main()
