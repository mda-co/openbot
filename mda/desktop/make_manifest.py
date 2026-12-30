#!/usr/bin/env python3
"""Write the MDA & Co OpenBot desktop release manifest."""

import argparse
import hashlib
import json
import pathlib


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--dist", required=True)
    args = parser.parse_args()

    dist = pathlib.Path(args.dist)
    assets = {}
    required = {
        "linux-x86_64": f"OpenBot-MDA-{args.version}-x86_64.AppImage",
        "windows-x64": f"OpenBot-MDA-{args.version}-x64-Setup.exe",
    }
    optional = {
        "macos-arm64": f"OpenBot-MDA-{args.version}-macOS-arm64.zip",
        "macos-x64": f"OpenBot-MDA-{args.version}-macOS-x64.zip",
    }
    targets = {**required, **optional}
    for target, name in targets.items():
        path = dist / name
        if not path.is_file():
            if target in required:
                raise SystemExit(f"missing expected asset: {path}")
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        sidecar = dist / f"{name}.sha256"
        if sidecar.is_file():
            sidecar_digest = sidecar.read_text().split()[0].strip()
            if sidecar_digest != digest:
                raise SystemExit(f"checksum sidecar mismatch for {name}")
        assets[target] = {
            "file": name,
            "size": path.stat().st_size,
            "sha256": digest,
            "url": f"https://github.com/{args.repository}/releases/download/{args.tag}/{name}",
        }

    manifest = {
        "version": args.version,
        "tag": args.tag,
        "assets": assets,
        "missing": [target for target in optional if target not in assets],
    }
    output = dist / "manifest.json"
    output.write_text(json.dumps(manifest, indent=2) + "\n")
    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
