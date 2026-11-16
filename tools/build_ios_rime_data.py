#!/usr/bin/env python3
"""从本机 wanxiang 活配置组装 iOS 设备数据（与 mac 端完全一致，词库全量）。

排除项：build/（重编）、用户词典、语法模型 407MB（键盘内存扛不住）、
cn_dicts（wanxiang 链路不引用）、未启用方案。拷完用同源 rime_deployer
重编译（prism 格式与 iOS 库严格一致——brew 的 4.0 会被拒收）。

运行：python3 tools/build_ios_rime_data.py [--src ~/Library/Rime] [--out build/ios-rime-data]
随后：build/librime-ios/host/bin/rime_deployer --build <out> <out>
"""
from __future__ import annotations

import argparse
import shutil
from pathlib import Path

SRC_DEFAULT = Path.home() / "Library" / "Rime"

EXCLUDE_DIRS = {"build", "cn_dicts", "__pycache__"}
EXCLUDE_FILES = {
    "installation.yaml", "user.yaml", "recipe.yaml", "squirrel.yaml",
    "rime_ice.dict.yaml", "rime_ice.schema.yaml",
}
EXCLUDE_SUFFIX = (".userdb", ".userdb.old", ".gram", ".userdb.zip")


def excluded(p: Path) -> bool:
    if p.name in EXCLUDE_DIRS or p.name in EXCLUDE_FILES:
        return True
    if p.name.endswith(EXCLUDE_SUFFIX):
        return True
    return False


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=str(SRC_DEFAULT))
    ap.add_argument("--out", default="build/ios-rime-data")
    args = ap.parse_args()

    src = Path(args.src).expanduser()
    out = Path(args.out)
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    total = 0
    files = 0
    for item in sorted(src.iterdir()):
        if item.is_dir():
            if item.name in EXCLUDE_DIRS:
                continue
            shutil.copytree(item, out / item.name,
                            ignore=shutil.ignore_patterns("*.userdb*", "*.old"))
            continue
        if excluded(item):
            print(f"排除: {item.name}")
            continue
        shutil.copy2(item, out / item.name)
        total += item.stat().st_size
        files += 1

    # 目录递归里也套排除规则（userdb 目录、隐藏产物）
    for p in list(out.rglob("*")):
        if p.is_dir() and (p.name.endswith(".userdb") or p.name.endswith(".userdb.old")):
            shutil.rmtree(p)
        elif p.is_file() and p.name.endswith((".userdb.zip", ".old")):
            p.unlink()

    # 九键方案进 schema_list：键盘切九键时 select_schema 直接用
    # （wanxiang_t9 复用 wanxiang 主词库，无需单独词典）
    device_default = out / "default.yaml"
    if device_default.exists():
        lines = device_default.read_text(encoding="utf-8").splitlines()
        out_lines = []
        inserted = False
        for line in lines:
            out_lines.append(line)
            if not inserted and line.strip().startswith("- schema: wanxiang"):
                indent = line[: len(line) - len(line.lstrip())]
                out_lines.append(f"{indent}- schema: wanxiang_t9")
                inserted = True
        device_default.write_text("\n".join(out_lines), encoding="utf-8")
        print("schema_list 已加入 wanxiang_t9")

    size = sum(f.stat().st_size for f in out.rglob("*") if f.is_file())
    print(f"拷贝完成: {files} 个根文件 → {out}")
    print(f"数据目录总大小: {size / 1e6:.1f} MB")
    print("下一步: build/librime-ios/host/bin/rime_deployer --build <out> <out>")


if __name__ == "__main__":
    main()
