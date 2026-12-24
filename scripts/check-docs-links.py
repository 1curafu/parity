#!/usr/bin/env python3
"""Validates that every local Markdown link and HTML img/src path in repo documentation exists."""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MD_FILES = sorted(
    p for p in ROOT.rglob("*.md")
    if ".git" not in p.parts and ".build" not in p.parts
)

LINK_RE = re.compile(r'!?\[[^\]]*\]\(([^)]+)\)')
HTML_SRC_RE = re.compile(r'(?:src|href)=["\']([^"\']+)["\']')


def is_external(target: str) -> bool:
    t = target.strip()
    return (
        not t
        or t.startswith("#")
        or t.startswith("http://")
        or t.startswith("https://")
        or t.startswith("mailto:")
        or t.startswith("parity://")
    )


def main() -> int:
    errors: list[str] = []
    checked = 0

    for md_path in MD_FILES:
        text = md_path.read_text(encoding="utf-8")
        # Strip fenced code blocks so sample snippets don't count as links.
        text_no_code = re.sub(r"```.*?```", "", text, flags=re.DOTALL)
        targets = LINK_RE.findall(text_no_code) + HTML_SRC_RE.findall(text_no_code)

        for raw in targets:
            target = raw.strip().split()[0]
            if is_external(target):
                continue
            rel = target.split("#", 1)[0].split("?", 1)[0]
            if not rel:
                continue
            resolved = (md_path.parent / rel).resolve()
            checked += 1
            if not resolved.exists():
                errors.append(f"{md_path.relative_to(ROOT)}: broken local link '{target}'")

    if errors:
        for err in errors:
            print(f"error: {err}", file=sys.stderr)
        return 1

    print(f"✓ Verified {checked} local documentation links across {len(MD_FILES)} Markdown files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
