#!/usr/bin/env python3
"""Vendor the community Tree-sitter grammars into `modules/lang_treesitter`.

WHY THE GRAMMARS ARE VENDORED
-----------------------------
The grammar packages as published in the registry do not compile with the
pinned toolchain: their `binding.mbt` calls `e.to_string()` on a
`CompactError` that carries only a `Show` impl, and moonc 1.0-rc1 does not
promote a trait method into a method call. The registry verifies a published
package by building it from source with the dependencies as published, and
that build has no patch step. Vendoring the patched tables is therefore the
only way `moon publish --dry-run` can stay green.

WHAT IS KEPT
------------
  binding.mbt            the `language*()` entry points, with the patch applied
  language*_tables.mbt   the embedded parser tables those entry points decode
  LICENSE                the upstream licence, verbatim
  moon.pkg               exact runtime imports (scanners only when needed)
  README.md              provenance and regeneration instructions

What is dropped: node types, highlight/tags/injections queries, corpus tests
and the upstream manifest. The adapter asks a grammar for its `language*()`
and nothing else.

Usage:
    python3 scripts/vendor_grammars.py            # re-vendor from .repos/.mooncakes
    python3 scripts/vendor_grammars.py --check    # verify what is committed
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOONCAKES = ROOT / ".mooncakes" / "moonbit-community"
REPOS = ROOT / ".repos" / "moonbit-community"
VENDOR_ROOT = ROOT / "modules" / "lang_treesitter" / "grammars"

BROKEN = "e.to_string()"
FIXED = "Show::to_string(e)"

# (registry module, registry version, local directory)
GRAMMARS = [
    ("tree-sitter-typescript", "0.23.2", "typescript"),
    ("tree-sitter-python", "0.23.6", "python"),
    ("tree-sitter-rust", "0.24.0", "rust"),
    ("tree-sitter-javascript", "0.25.0", "javascript"),
    ("tree-sitter-json", "0.24.8", "json"),
]

MOON_PKG_BASE = """import {
  "moonbit-community/treesitter",
  "moonbit-community/treesitter/language",
}
"""

MOON_PKG_SCANNERS = """import {
  "moonbit-community/treesitter",
  "moonbit-community/treesitter/language",
  "moonbit-community/treesitter/scanners",
}
"""

README = """# Vendored `{module}@{version}`

Upstream Mooncakes package `{module}`, trimmed to the files the adapter uses:

  binding.mbt            the `language*()` entry points
  language*_tables.mbt   the embedded parser tables they decode
  LICENSE                the upstream licence, verbatim

and patched: upstream writes `e.to_string()` on a `CompactError` that carries
only a `Show` impl, and moonc 1.0-rc1 does not promote a trait method into a
method call. The line is now `Show::to_string(e)`.

This is vendored because the registry builds a published package from source
with its dependencies as published, and that build has no patch step.

Regenerate with:

    python3 scripts/vendor_grammars.py

Upstream licence: `LICENSE` in this directory.
"""


def patch_binding(text: str) -> str:
    """The one-line compatibility patch, applied idempotently."""
    return text.replace(BROKEN, FIXED)


def source_dir(module: str, version: str) -> Path | None:
    for candidate in (MOONCAKES / module, REPOS / module / version):
        if candidate.is_dir():
            return candidate
    return None


def keep_files(source: Path) -> list[Path]:
    out = [source / "binding.mbt"]
    out.extend(sorted(source.glob("language*_tables.mbt")))
    license_file = source / "LICENSE"
    if license_file.is_file():
        out.append(license_file)
    return out


def expected_pkg(source: Path) -> str:
    binding = (source / "binding.mbt").read_text(encoding="utf-8")
    return MOON_PKG_SCANNERS if "@scanners" in binding else MOON_PKG_BASE


def vendor(module: str, version: str, name: str, check: bool) -> list[str]:
    problems: list[str] = []
    source = source_dir(module, version)
    target = VENDOR_ROOT / name

    if check:
        binding = target / "binding.mbt"
        if not binding.is_file():
            return [f"{name}: missing binding.mbt"]
        text = binding.read_text(encoding="utf-8")
        if BROKEN in text:
            problems.append(f"{name}: binding.mbt still contains `{BROKEN}`")
        if FIXED not in text:
            problems.append(f"{name}: binding.mbt is missing `{FIXED}`")
        if not any(target.glob("language*_tables.mbt")):
            problems.append(f"{name}: missing language*_tables.mbt")
        if module != "tree-sitter-typescript" and not (target / "LICENSE").is_file():
            problems.append(f"{name}: missing upstream LICENSE")
        if not (target / "LICENSE").is_file():
            problems.append(f"{name}: missing upstream LICENSE")
        pkg = target / "moon.pkg"
        if not pkg.is_file():
            problems.append(f"{name}: missing moon.pkg")
        elif source is not None:
            if pkg.read_text(encoding="utf-8") != expected_pkg(source):
                problems.append(f"{name}: moon.pkg differs from the expected imports")
        elif "@scanners" in text and "treesitter/scanners" not in pkg.read_text(
            encoding="utf-8"
        ):
            problems.append(f"{name}: moon.pkg is missing treesitter/scanners")
        readme = target / "README.md"
        body = README.format(module=module, version=version)
        if not readme.is_file():
            problems.append(f"{name}: missing README.md")
        elif readme.read_text(encoding="utf-8") != body:
            problems.append(f"{name}: README.md differs from the expected provenance")
        return problems

    if source is None:
        return [
            f"{module}@{version}: not fetched (run `moon fetch "
            f"moonbit-community/{module}@{version}`)"
        ]
    if not (source / "binding.mbt").is_file():
        return [f"{module}: no binding.mbt at {source}"]

    target.mkdir(parents=True, exist_ok=True)
    for path in keep_files(source):
        raw = path.read_bytes()
        if path.name == "binding.mbt":
            text = patch_binding(raw.decode("utf-8"))
            if BROKEN in text:
                problems.append(f"{module}: the patch did not apply")
            raw = text.encode("utf-8")
        (target / path.name).write_bytes(raw)

    (target / "moon.pkg").write_text(
        expected_pkg(source), encoding="utf-8", newline="\n"
    )
    (target / "README.md").write_text(
        README.format(module=module, version=version), encoding="utf-8", newline="\n"
    )
    return problems


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--check",
        action="store_true",
        help="verify what is committed instead of writing it",
    )
    args = ap.parse_args()

    problems: list[str] = []
    total = 0
    for module, version, name in GRAMMARS:
        problems.extend(vendor(module, version, name, args.check))
        target = VENDOR_ROOT / name
        if target.is_dir():
            size = sum(p.stat().st_size for p in target.iterdir() if p.is_file())
            total += size
            print(f"  {name:<12} {module}@{version}  {size:>9,} B")

    if problems:
        print("\nFAILED:", file=sys.stderr)
        for p in problems:
            print(f"  - {p}", file=sys.stderr)
        return 1

    mode = "CHECK" if args.check else "VENDORED"
    print(f"OK: {len(GRAMMARS)} grammar(s) {mode} ({total:,} B)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
