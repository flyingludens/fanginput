#!/usr/bin/env python3
"""把本机 Rime 词库（~/Library/Rime 的 rime-ice/万象 dict.yaml）编译成 iOS 键盘用的 TSV。

输入：dict.yaml 的正文 TSV（词 \t 拼音 \t 权重），头尾是 --- ... ...。
输出：ios/Resources/lexicon.tsv，按权重降序、去重、限量。
iOS 端 PinyinEngine 只认这个文件的格式，别改列序。

运行：python3 tools/build_ios_lexicon.py [--rime-dir ~/Library/Rime] [--cap 80000]
"""

from __future__ import annotations

import argparse
import glob
import os
import re
import sys
from pathlib import Path

SYLLABLE_RE = re.compile(r"^[a-z]+$")


def parse_dict_file(path: Path, out: dict[tuple[str, str], int]) -> int:
    # dict.yaml 的结构：--- 打开 YAML 头（name/version/sort 等），... 关闭，
    # 词条正文在 ... 之后。所以要先跳过整个头，从 ... 后开始解析；
    # 没有标记行的文件退化为「长得像 TSV 的行都收」。
    lines = open(path, encoding="utf-8").read().splitlines()
    body_start = 0
    for i, line in enumerate(lines):
        if line.strip() == "...":
            body_start = i + 1
    count = 0
    for raw in lines[body_start:]:
        t = raw.strip()
        if not t or t.startswith("#"):
            continue
        parts = t.split("\t")
        if len(parts) < 2:
            continue
        word, pinyin = parts[0].strip(), parts[1].strip().lower()
        weight = 0
        if len(parts) >= 3:
            try:
                weight = int(parts[2].strip())
            except ValueError:
                weight = 0
        if not word or not pinyin:
            continue
        # 拼音列只允许小写字母和空格（音节序列），带别的记号的一律丢弃
        if not re.fullmatch(r"[a-z ]+", pinyin):
            continue
        sylls = pinyin.split()
        if not all(SYLLABLE_RE.fullmatch(s) for s in sylls):
            continue
        if len(sylls) > 8:
            continue
        key = (word, pinyin)
        if weight > out.get(key, -1):
            out[key] = weight
        count += 1
    return count


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rime-dir", default=os.path.expanduser("~/Library/Rime"))
    ap.add_argument("--cap", type=int, default=80000)
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "ios" / "Resources" / "lexicon.tsv"))
    args = ap.parse_args()

    rime = Path(args.rime_dir)
    sources = sorted(glob.glob(str(rime / "cn_dicts" / "*.dict.yaml"))) + sorted(
        glob.glob(str(rime / "dicts" / "*.dict.yaml"))
    )
    if not sources:
        sys.exit(f"错误：{rime} 下没找到 dict.yaml（cn_dicts/ dicts/）")

    entries: dict[tuple[str, str], int] = {}
    for src in sources:
        n = parse_dict_file(Path(src), entries)
        print(f"{Path(src).name}: {n} 行")
    print(f"去重后词条: {len(entries)}")

    ranked = sorted(entries.items(), key=lambda kv: -kv[1])[: args.cap]
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        for (word, pinyin), weight in ranked:
            f.write(f"{word}\t{pinyin}\t{weight}\n")
    print(f"输出 {len(ranked)} 条 → {out}（{out.stat().st_size / 1e6:.1f} MB）")


if __name__ == "__main__":
    main()
