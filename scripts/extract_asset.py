#!/usr/bin/env python3
"""Search the PGR-datadump asset index and extract matching TextAssets/textures from a local PGR install."""
from __future__ import annotations

import argparse
import gzip
import sys
from io import BytesIO
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_INDEX = ROOT / "manifests" / "all_assets.tsv.gz"


def cmd_search(args: argparse.Namespace) -> None:
    needle = args.query.lower()
    hits = 0
    with gzip.open(args.index, "rt", encoding="utf-8") as fh:
        next(fh, None)
        for line in fh:
            if needle in line.lower():
                print(line.rstrip("\n"))
                hits += 1
                if hits >= args.limit:
                    break
    print(f"# {hits} match(es) shown (limit {args.limit})", file=sys.stderr)


def cmd_extract_bundle(args: argparse.Namespace) -> None:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import pgr_bundles
    import UnityPy

    bundle_path = Path(args.bundle)
    raw = bundle_path.read_bytes()
    env = UnityPy.load(BytesIO(pgr_bundles.strip_prefix(raw)))
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    exported = 0
    for obj in env.objects:
        tname = obj.type.name
        if tname == "TextAsset":
            ta = obj.read()
            data = ta.m_Script
            if isinstance(data, str):
                data = data.encode("utf-8", "surrogateescape")
            dest = out / f"{ta.m_Name}.bytes"
            dest.write_bytes(data)
            exported += 1
        elif tname in ("Texture2D", "Sprite") and args.images:
            img = obj.read()
            if hasattr(img, "image") and img.image is not None:
                dest = out / f"{img.m_Name}.png"
                img.image.save(dest)
                exported += 1
    print(f"Exported {exported} asset(s) -> {out}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    ps = sub.add_parser("search", help="search manifests/all_assets.tsv.gz")
    ps.add_argument("query")
    ps.add_argument("--index", type=Path, default=DEFAULT_INDEX)
    ps.add_argument("--limit", type=int, default=50)
    ps.set_defaults(fn=cmd_search)

    pe = sub.add_parser("extract", help="extract TextAssets (and optionally images) from a local .uab bundle")
    pe.add_argument("bundle")
    pe.add_argument("--out", default="./extracted")
    pe.add_argument("--images", action="store_true")
    pe.set_defaults(fn=cmd_extract_bundle)

    args = parser.parse_args()
    args.fn(args)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
