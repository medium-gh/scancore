#!/usr/bin/env python3
"""Generate structured Markdown release notes and SHA256SUMS.txt.

Zero third-party dependencies required (Python 3 stdlib only).
"""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import os
import pathlib
import re
import subprocess
import sys
from collections import defaultdict


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def human_size(size: int) -> str:
    value = float(size)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024.0 or unit == "GiB":
            if unit == "B":
                return f"{int(value)} B"
            return f"{value:.1f} {unit}"
        value /= 1024.0
    return f"{size} B"


def extract_changelog_section(changelog_path: pathlib.Path, version: str) -> tuple[str, str]:
    """Return (heading, section_body) for `version` (or base version without suffix)."""
    if not changelog_path.is_file():
        return "", ""
    lines = changelog_path.read_text(encoding="utf-8").splitlines()
    candidates = [version]
    base = version.split("-", 1)[0]
    if base != version:
        candidates.append(base)

    for cand in candidates:
        heading_re = re.compile(rf"^##\s+{re.escape(cand)}(?:\s+|$)")
        start = None
        heading = ""
        for idx, line in enumerate(lines):
            if heading_re.match(line):
                start = idx + 1
                heading = line[3:].strip()
                break
        if start is None:
            continue
        end = len(lines)
        for idx in range(start, len(lines)):
            if lines[idx].startswith("## "):
                end = idx
                break
        body = "\n".join(lines[start:end]).strip()
        return heading, body
    return "", ""


def git_grouped_commits(repo_root: pathlib.Path) -> str:
    """Fallback changelog from git log since the latest reachable tag."""
    try:
        tag_proc = subprocess.run(
            ["git", "-C", str(repo_root), "describe", "--tags", "--abbrev=0"],
            capture_output=True,
            text=True,
            check=False,
        )
        rng = f"{tag_proc.stdout.strip()}..HEAD" if tag_proc.returncode == 0 and tag_proc.stdout.strip() else "HEAD~20..HEAD"
        log_proc = subprocess.run(
            ["git", "-C", str(repo_root), "log", "--no-merges", "--pretty=format:%h %s", rng],
            capture_output=True,
            text=True,
            check=False,
        )
        if log_proc.returncode != 0 or not log_proc.stdout.strip():
            return "_No changelog entries found._"
    except OSError:
        return "_No changelog entries found._"

    groups: dict[str, list[str]] = defaultdict(list)
    for line in log_proc.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split(" ", 1)
        if len(parts) != 2:
            continue
        short_sha, subject = parts
        low = subject.lower()
        if low.startswith(("feat", "add")):
            groups["Features"].append(f"- {subject} (`{short_sha}`)")
        elif low.startswith(("fix", "bug")):
            groups["Fixes"].append(f"- {subject} (`{short_sha}`)")
        elif low.startswith(("ci", "build", "chore", "release")):
            groups["Build & CI"].append(f"- {subject} (`{short_sha}`)")
        else:
            groups["Other Changes"].append(f"- {subject} (`{short_sha}`)")

    sections: list[str] = []
    for title in ("Features", "Fixes", "Build & CI", "Other Changes"):
        if groups[title]:
            sections.append(f"### {title}\n" + "\n".join(groups[title]))
    return "\n\n".join(sections) if sections else "_No changelog entries found._"


def signing_badge(mode: str) -> str:
    if mode == "signed":
        return (
            "> **Signing status:** Detached Ed25519 updater signatures (`.sig`) attached when generated. "
            "Android APK keystore signing is indicated by the APK filename (`-unsigned.apk` / `-debug.apk` vs release `.apk`)."
        )
    if mode == "debug":
        return "> **Signing status:** Debug-signed build (no release keystore configured). Do not use as an in-place upgrade over an officially signed release."
    return "> **Signing status:** Unsigned build (no signing key configured). Intended for testing, sideloading, or fork builds."


def heading_anchor(heading: str) -> str:
    cleaned = re.sub(r"[^a-z0-9 -]", "", heading.lower())
    return cleaned.replace(" ", "-")


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate SCANCORE release notes and SHA256SUMS.txt.")
    parser.add_argument("--version", required=True, help="Release version (e.g. 4.3.0 or 4.3.0-abc1234)")
    parser.add_argument("--artifacts-dir", type=pathlib.Path, default=None, help="Directory with release artifacts")
    parser.add_argument(
        "--pattern",
        action="append",
        default=None,
        help="Only include artifact filenames matching this glob (repeatable; default: '*')",
    )
    parser.add_argument(
        "--signing-mode",
        choices=("signed", "unsigned", "debug"),
        default="unsigned",
        help="Signing status reported in release notes",
    )
    parser.add_argument("--output-notes", type=pathlib.Path, required=True, help="Path to write Markdown release notes")
    parser.add_argument("--output-sums", type=pathlib.Path, required=True, help="Path to write SHA256SUMS.txt")
    parser.add_argument("--changelog", type=pathlib.Path, default=pathlib.Path("CHANGELOG.md"), help="Path to CHANGELOG.md")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "medium-gh/scancore"), help="owner/repo")
    parser.add_argument("--tag", default="", help="Git release tag (default: v<version>)")
    parser.add_argument("--prerelease", action="store_true", help="Include pre-release notice")
    args = parser.parse_args()

    version: str = args.version
    tag: str = args.tag or f"v{version}"
    patterns: list[str] = args.pattern or ["*"]
    repo_root = pathlib.Path(__file__).resolve().parents[2]

    # Collect artifacts and compute SHA-256 checksums.
    artifacts: list[tuple[str, int, str]] = []
    has_sig = False
    if args.artifacts_dir is not None and args.artifacts_dir.is_dir():
        resolved_sums = args.output_sums.resolve()
        resolved_notes = args.output_notes.resolve()
        for entry in sorted(args.artifacts_dir.iterdir(), key=lambda p: p.name):
            if not entry.is_file():
                continue
            resolved_entry = entry.resolve()
            if (
                resolved_entry == resolved_sums
                or resolved_entry == resolved_notes
                or entry.name == "SHA256SUMS.txt"
            ):
                continue
            if not any(fnmatch.fnmatchcase(entry.name, pat) for pat in patterns):
                continue
            if entry.name.endswith(".sig"):
                has_sig = True
            artifacts.append((entry.name, entry.stat().st_size, sha256_file(entry)))

    args.output_sums.parent.mkdir(parents=True, exist_ok=True)
    sums_lines = [f"{digest}  {name}" for name, _, digest in artifacts]
    args.output_sums.write_text("\n".join(sums_lines) + ("\n" if sums_lines else ""), encoding="utf-8")

    # Release notes content
    heading, body = extract_changelog_section(args.changelog, version)
    parts: list[str] = [f"# SCANCORE {version}", ""]

    if args.prerelease:
        parts.append(
            "**Pre-release for testing.** Installed copies do not update to it automatically. "
            "Export a backup first (Settings → Storage → Back up everything)."
        )
        parts.append("")

    parts.append(signing_badge(args.signing_mode))
    parts.append("")

    parts.append("## Highlights")
    parts.append("")
    if body:
        parts.append(body)
        if heading:
            anchor = heading_anchor(heading)
            parts.append("")
            parts.append(f"[Full changelog](https://github.com/{args.repo}/blob/{tag}/CHANGELOG.md#{anchor})")
    else:
        parts.append(git_grouped_commits(repo_root))
    parts.append("")

    parts.append("## Downloads")
    parts.append("")
    if artifacts:
        parts.append("| File | Size | SHA-256 |")
        parts.append("| --- | ---: | --- |")
        for name, size, digest in artifacts:
            parts.append(f"| `{name}` | {human_size(size)} | `{digest}` |")
    else:
        parts.append("_No artifacts attached._")
    parts.append("")

    parts.append("## Verification")
    parts.append("")
    parts.append("Verify downloaded files against `SHA256SUMS.txt`:")
    parts.append("")
    parts.append("```sh")
    parts.append("sha256sum -c SHA256SUMS.txt --ignore-missing")
    parts.append("```")
    parts.append("")
    parts.append("On Windows (PowerShell):")
    parts.append("")
    parts.append("```powershell")
    parts.append("Get-FileHash <filename> -Algorithm SHA256")
    parts.append("```")
    if has_sig:
        parts.append("")
        parts.append("Detached Ed25519 signatures (`*.sig`, base64-encoded) are included for updater verification.")
    parts.append("")

    args.output_notes.parent.mkdir(parents=True, exist_ok=True)
    args.output_notes.write_text("\n".join(parts), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
