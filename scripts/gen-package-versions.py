#!/usr/bin/env python3
"""Sinh bảng version package từ index APT thật trong dists/.

Không hardcode version ở bất kỳ đâu. Mọi con số đọc từ chính repo này:
  dists/<codename>/main/binary-amd64/Packages

Nguồn dữ liệu này là bản đã publish thật, nên luôn khớp với thứ người dùng
cài được — khác với đọc `debian/changelog` trong submodule, vốn có thể đang
ở version chưa publish.

Cách dùng:
  python3 scripts/gen-package-versions.py            # in bảng markdown
  python3 scripts/gen-package-versions.py --check    # kiểm tài liệu có khớp
  python3 scripts/gen-package-versions.py --write    # ghi vào docs

`--check` dùng trong CI để chặn tài liệu bị lệch version.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DISTS = ROOT / "dists"

# Thứ tự hiển thị mong muốn. Codename không có trong danh sách này vẫn được
# xử lý, chỉ là xếp sau.
CODENAME_ORDER = [
    "buster", "bullseye", "bookworm", "trixie",
    "bionic", "focal", "jammy", "noble", "oracular", "plucky",
]

START = "<!-- BEGIN AUTO-GENERATED PACKAGE VERSIONS -->"
END = "<!-- END AUTO-GENERATED PACKAGE VERSIONS -->"


def parse_index(path: Path) -> dict[str, dict[str, str]]:
    """Trả về {package: {version, source, arch}} từ một file Packages."""
    pkgs: dict[str, dict[str, str]] = {}
    current: dict[str, str] | None = None
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not raw.strip():
            current = None
            continue
        key, _, value = raw.partition(":")
        value = value.strip()
        if key == "Package":
            current = {"package": value}
            pkgs[value] = current
        elif current is not None:
            current[key] = value
    return pkgs


def collect() -> dict[str, dict[str, dict[str, str]]]:
    """{codename: {package: info}} cho mọi codename có index amd64."""
    result: dict[str, dict[str, dict[str, str]]] = {}
    for dist in sorted(DISTS.iterdir()) if DISTS.is_dir() else []:
        if not dist.is_dir():
            continue
        index = dist / "main" / "binary-amd64" / "Packages"
        if index.is_file():
            result[dist.name] = parse_index(index)
    return result


def base_version(version: str) -> str:
    """'5.13.1+ubuntu~24.04' -> '5.13.1'. Bỏ epoch và hậu tố distro."""
    v = version.split(":", 1)[-1]      # bỏ epoch '1:'
    return v.split("+", 1)[0]


def sort_key(codename: str) -> tuple[int, str]:
    try:
        return (CODENAME_ORDER.index(codename), codename)
    except ValueError:
        return (len(CODENAME_ORDER), codename)


def build_table(data: dict[str, dict[str, dict[str, str]]]) -> str:
    """Bảng markdown: mỗi dòng một source package, mỗi cột một codename."""
    # Gộp theo Source (fallback về tên package khi thiếu trường Source).
    families: dict[str, dict[str, set[str]]] = defaultdict(lambda: defaultdict(set))
    for codename, pkgs in data.items():
        for name, info in pkgs.items():
            family = info.get("Source") or name
            families[family][codename].add(base_version(info.get("Version", "")))

    codenames = sorted(data.keys(), key=sort_key)
    lines = [
        "| Source package | " + " | ".join(f"`{c}`" for c in codenames) + " |",
        "|---|" + "---|" * len(codenames),
    ]
    for family in sorted(families):
        cells = []
        for c in codenames:
            versions = families[family].get(c)
            if not versions:
                cells.append("–")
            elif len(versions) == 1:
                cells.append(f"`{next(iter(versions))}`")
            else:
                # Nhiều version trong cùng codename: hiếm, nêu rõ để không giấu.
                cells.append("`" + "`, `".join(sorted(versions)) + "`")
        lines.append(f"| **{family}** | " + " | ".join(cells) + " |")
    lines.append("")
    lines.append(
        "_Sinh tự động từ `dists/*/main/binary-amd64/Packages` bằng "
        "`scripts/gen-package-versions.py`. Không sửa tay._"
    )
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true",
                    help="kiểm docs/Packages.md có khớp index không")
    ap.add_argument("--write", action="store_true",
                    help="ghi bảng vào docs/Packages.md giữa 2 marker")
    ap.add_argument("--target", default="docs/Packages.md")
    args = ap.parse_args()

    data = collect()
    if not data:
        print(f"error: không tìm thấy index nào dưới {DISTS}", file=sys.stderr)
        return 2

    table = build_table(data)

    if args.write or args.check:
        target = ROOT / args.target
        text = target.read_text(encoding="utf-8")
        if START not in text or END not in text:
            print(f"error: {args.target} thiếu marker:\n  {START}\n  {END}",
                  file=sys.stderr)
            return 2
        head, _, rest = text.partition(START)
        _, _, tail = rest.partition(END)
        new_text = f"{head}{START}\n{table}\n{END}{tail}"

        if args.check:
            if new_text != text:
                print(f"error: {args.target} lệch version so với index thật.",
                      file=sys.stderr)
                print("Chạy: python3 scripts/gen-package-versions.py --write",
                      file=sys.stderr)
                return 1
            print(f"ok: {args.target} khớp index")
            return 0

        target.write_text(new_text, encoding="utf-8")
        print(f"đã ghi {args.target}")
        return 0

    print(table)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
