#!/usr/bin/env python3
"""Static checks for SCANCORE QML files and GitHub Actions workflows.

Zero third-party dependencies required (Python 3 stdlib only).
Checks performed:
  1. Duplicate `.qml` basenames under `src/qml/` (mirrors tests/qml/run.cmake's
     flat copy into Scancore/).
  2. Every `pragma Singleton` QML file is registered in `src/CMakeLists.txt`
     under `QT_QML_SINGLETON_TYPE TRUE`.
  3. Basic balanced brace/paren/string syntax sanity check for every `.qml` file
     (ignoring comments, string literals, template literals, and regex literals).
  4. YAML parse check for `.github/workflows/*.yml` when PyYAML is available
     (skips gracefully with a warning if PyYAML is not installed).
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
from collections import defaultdict
from dataclasses import asdict, dataclass


@dataclass
class Issue:
    check: str
    severity: str  # "error" | "warning"
    path: str
    message: str
    line: int | None = None
    column: int | None = None


PRAGMA_SINGLETON_RE = re.compile(r"^\s*pragma\s+Singleton\b", re.MULTILINE)
SINGLETON_BLOCK_RE = re.compile(
    r"set_source_files_properties\s*\(([^)]*?)PROPERTIES\s+QT_QML_SINGLETON_TYPE\s+TRUE\s*\)",
    re.DOTALL,
)

# Characters after which a `/` token begins a regex literal in JS/QML.
_REGEX_PREV_KEYWORDS = {
    "return",
    "case",
    "throw",
    "delete",
    "void",
    "typeof",
    "in",
    "instanceof",
    "of",
    "new",
    "else",
    "do",
    "yield",
    "await",
}
_REGEX_PREV_CHARS = set("(=,:;[!&|?+-*/%^~{<>")


def _strip_comments_for_pragma(text: str) -> str:
    """Replace comments with spaces/newlines while preserving line layout."""
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if ch == "/" and nxt == "/":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
        elif ch == "/" and nxt == "*":
            i += 2
            while i < n and not (text[i] == "*" and i + 1 < n and text[i + 1] == "/"):
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            i += 2
        elif ch in ('"', "'"):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = text[i]
                out.append(c)
                if c == "\\" and i + 1 < n:
                    out.append(text[i + 1])
                    i += 2
                    continue
                if c == quote:
                    i += 1
                    break
                i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def check_syntax_balance(path: pathlib.Path, rel: str, text: str) -> list[Issue]:
    """Check balanced {}, (), and terminated strings/comments in a QML file."""
    issues: list[Issue] = []
    stack: list[tuple[str, int, int]] = []
    # Stack of template-expression brace depths so `}` returns to template mode.
    template_brace_depths: list[int] = []

    line = 1
    col = 1
    i = 0
    n = len(text)

    # Track last non-whitespace token kind to disambiguate division vs regex literal.
    last_char = ""
    last_word = ""
    can_start_regex = True

    def advance(count: int = 1) -> None:
        nonlocal i, line, col
        for _ in range(count):
            if i >= n:
                return
            if text[i] == "\n":
                line += 1
                col = 1
            else:
                col += 1
            i += 1

    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        # Line comment
        if ch == "/" and nxt == "/":
            advance(2)
            while i < n and text[i] != "\n":
                advance()
            continue

        # Block comment
        if ch == "/" and nxt == "*":
            start_line, start_col = line, col
            advance(2)
            closed = False
            while i < n:
                if text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    advance(2)
                    closed = True
                    break
                advance()
            if not closed:
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="error",
                        path=rel,
                        line=start_line,
                        column=start_col,
                        message="Unterminated block comment '/*'",
                    )
                )
            continue

        # String literal ("..." or '...')
        if ch in ('"', "'"):
            quote = ch
            start_line, start_col = line, col
            advance()
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    advance(2 if i + 1 < n else 1)
                    continue
                if c == quote:
                    advance()
                    closed = True
                    break
                if c == "\n":
                    # Raw unescaped newline inside single/double-quoted string.
                    break
                advance()
            if not closed:
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="error",
                        path=rel,
                        line=start_line,
                        column=start_col,
                        message=f"Unterminated string literal {quote}...{quote}",
                    )
                )
            can_start_regex = False
            last_char = quote
            last_word = ""
            continue

        # Template literal (`...`)
        if ch == "`":
            start_line, start_col = line, col
            advance()
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    advance(2 if i + 1 < n else 1)
                    continue
                if c == "$" and i + 1 < n and text[i + 1] == "{":
                    template_brace_depths.append(len(stack))
                    stack.append(("{", line, col))
                    advance(2)
                    can_start_regex = True
                    last_char = "{"
                    last_word = ""
                    closed = True  # Handled in normal mode until matching '}'
                    break
                if c == "`":
                    advance()
                    closed = True
                    can_start_regex = False
                    last_char = "`"
                    last_word = ""
                    break
                advance()
            if not closed:
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="error",
                        path=rel,
                        line=start_line,
                        column=start_col,
                        message="Unterminated template literal '`'",
                    )
                )
            continue

        # Regex literal heuristic (only when division is unlikely).
        if ch == "/" and can_start_regex and nxt not in ("/", "*"):
            start_line, start_col = line, col
            advance()
            in_class = False
            closed = False
            while i < n:
                c = text[i]
                if c == "\\":
                    advance(2 if i + 1 < n else 1)
                    continue
                if c == "[":
                    in_class = True
                    advance()
                    continue
                if c == "]":
                    in_class = False
                    advance()
                    continue
                if c == "/" and not in_class:
                    advance()
                    closed = True
                    break
                if c == "\n":
                    break
                advance()
            if not closed:
                # Fall back silently? No: report unterminated regex only if not
                # obviously something odd. Wait—in QML division after newline could
                # rarely trigger, so only record as warning if we weren't sure.
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="warning",
                        path=rel,
                        line=start_line,
                        column=start_col,
                        message="Possible unterminated regex literal '/'",
                    )
                )
            can_start_regex = False
            last_char = "/"
            last_word = ""
            continue

        # Opening delimiters
        if ch in ("{", "("):
            stack.append((ch, line, col))
            advance()
            can_start_regex = True
            last_char = ch
            last_word = ""
            continue

        # Closing delimiters
        if ch in ("}", ")"):
            expected_open = "{" if ch == "}" else "("
            if not stack:
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="error",
                        path=rel,
                        line=line,
                        column=col,
                        message=f"Unmatched closing '{ch}'",
                    )
                )
                advance()
                can_start_regex = False
                last_char = ch
                last_word = ""
                continue

            top_ch, top_line, top_col = stack.pop()
            if top_ch != expected_open:
                issues.append(
                    Issue(
                        check="qml-syntax",
                        severity="error",
                        path=rel,
                        line=line,
                        column=col,
                        message=(
                            f"Mismatched delimiter: expected closing for '{top_ch}' "
                            f"(opened at {top_line}:{top_col}), got '{ch}'"
                        ),
                    )
                )

            # Returning from `${ ... }` back into template literal text.
            if ch == "}" and template_brace_depths and len(stack) == template_brace_depths[-1]:
                template_brace_depths.pop()
                advance()
                closed = False
                while i < n:
                    c = text[i]
                    if c == "\\":
                        advance(2 if i + 1 < n else 1)
                        continue
                    if c == "$" and i + 1 < n and text[i + 1] == "{":
                        template_brace_depths.append(len(stack))
                        stack.append(("{", line, col))
                        advance(2)
                        can_start_regex = True
                        last_char = "{"
                        last_word = ""
                        closed = True
                        break
                    if c == "`":
                        advance()
                        closed = True
                        can_start_regex = False
                        last_char = "`"
                        last_word = ""
                        break
                    advance()
                if not closed:
                    issues.append(
                        Issue(
                            check="qml-syntax",
                            severity="error",
                            path=rel,
                            line=line,
                            column=col,
                            message="Unterminated template literal '`'",
                        )
                    )
                continue

            advance()
            # After `}` or `)` we normally cannot divide except after expressions,
            # e.g. `(a + b) / c`; treat `)` as expression end.
            can_start_regex = ch == "}"
            last_char = ch
            last_word = ""
            continue

        # Identifiers / keywords
        if ch.isalpha() or ch in ("_", "$"):
            buf = [ch]
            advance()
            while i < n and (text[i].isalnum() or text[i] in ("_", "$")):
                buf.append(text[i])
                advance()
            last_word = "".join(buf)
            last_char = ""
            can_start_regex = last_word in _REGEX_PREV_KEYWORDS
            continue

        # Numbers
        if ch.isdigit():
            advance()
            while i < n and (text[i].isalnum() or text[i] in (".", "_")):
                advance()
            can_start_regex = False
            last_char = "0"
            last_word = ""
            continue

        # Whitespace
        if ch.isspace():
            advance()
            continue

        # Punctuation / operators
        last_char = ch
        last_word = ""
        can_start_regex = ch in _REGEX_PREV_CHARS
        advance()

    for open_ch, open_line, open_col in reversed(stack):
        issues.append(
            Issue(
                check="qml-syntax",
                severity="error",
                path=rel,
                line=open_line,
                column=open_col,
                message=f"Unclosed '{open_ch}'",
            )
        )

    return issues


def parse_registered_singletons(cmake_path: pathlib.Path) -> set[str]:
    text = cmake_path.read_text(encoding="utf-8")
    registered: set[str] = set()
    for match in SINGLETON_BLOCK_RE.finditer(text):
        body = match.group(1)
        for token in body.split():
            if token.startswith("qml/") and token.endswith(".qml"):
                registered.add(token)
    return registered


def check_workflows(root: pathlib.Path) -> tuple[list[Issue], int, bool]:
    wf_dir = root / ".github" / "workflows"
    if not wf_dir.is_dir():
        return [], 0, False
    files = sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml")))
    if not files:
        return [], 0, False

    try:
        import yaml  # type: ignore[import-untyped]
    except ImportError:
        return (
            [
                Issue(
                    check="workflow-yaml",
                    severity="warning",
                    path=".github/workflows",
                    message="PyYAML is not installed; skipping workflow YAML parse check.",
                )
            ],
            len(files),
            False,
        )

    issues: list[Issue] = []
    for wf in files:
        rel = wf.relative_to(root).as_posix()
        try:
            with wf.open("r", encoding="utf-8") as fh:
                yaml.safe_load(fh)
        except Exception as exc:  # noqa: BLE001
            line = None
            col = None
            mark = getattr(exc, "problem_mark", None)
            if mark is not None:
                line = mark.line + 1
                col = mark.column + 1
            issues.append(
                Issue(
                    check="workflow-yaml",
                    severity="error",
                    path=rel,
                    line=line,
                    column=col,
                    message=f"YAML parse error: {exc}",
                )
            )
    return issues, len(files), True


def main() -> int:
    parser = argparse.ArgumentParser(description="Static checks for SCANCORE QML and CI workflows.")
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[2],
        help="Repository root directory (default: auto-detected)",
    )
    parser.add_argument("--json", action="store_true", help="Emit JSON report")
    parser.add_argument("--quiet", action="store_true", help="Only emit errors and warnings")
    args = parser.parse_args()

    root: pathlib.Path = args.root.resolve()
    qml_dir = root / "src" / "qml"
    cmake_path = root / "src" / "CMakeLists.txt"

    issues: list[Issue] = []

    if not qml_dir.is_dir():
        issues.append(
            Issue(
                check="qml-scan",
                severity="error",
                path="src/qml",
                message=f"Directory not found: {qml_dir}",
            )
        )
        qml_files: list[pathlib.Path] = []
    else:
        qml_files = sorted(qml_dir.rglob("*.qml"))

    # 1. Duplicate basename check (mirrors tests/qml/run.cmake flat copy)
    by_basename: dict[str, list[str]] = defaultdict(list)
    for qml_file in qml_files:
        rel_from_src = qml_file.relative_to(root / "src").as_posix()
        by_basename[qml_file.name].append(rel_from_src)

    for name, paths in sorted(by_basename.items()):
        if len(paths) > 1:
            issues.append(
                Issue(
                    check="qml-unique-basename",
                    severity="error",
                    path=name,
                    message=(
                        f"Duplicate QML basename '{name}' collides under flat copy "
                        f"(tests/qml/run.cmake): {', '.join(paths)}"
                    ),
                )
            )

    # 2. Singleton registration check
    registered_singletons: set[str] = set()
    if cmake_path.is_file():
        registered_singletons = parse_registered_singletons(cmake_path)
    else:
        issues.append(
            Issue(
                check="qml-singleton",
                severity="error",
                path="src/CMakeLists.txt",
                message="src/CMakeLists.txt not found",
            )
        )

    singleton_count = 0
    for qml_file in qml_files:
        rel_repo = qml_file.relative_to(root).as_posix()
        rel_src = qml_file.relative_to(root / "src").as_posix()
        text = qml_file.read_text(encoding="utf-8")

        stripped = _strip_comments_for_pragma(text)
        if PRAGMA_SINGLETON_RE.search(stripped):
            singleton_count += 1
            if cmake_path.is_file() and rel_src not in registered_singletons:
                issues.append(
                    Issue(
                        check="qml-singleton",
                        severity="error",
                        path=rel_repo,
                        message=(
                            f"File declares 'pragma Singleton' but '{rel_src}' is not listed "
                            "in src/CMakeLists.txt (QT_QML_SINGLETON_TYPE TRUE)"
                        ),
                    )
                )

        # 3. Balanced syntax check
        issues.extend(check_syntax_balance(qml_file, rel_repo, text))

    # 4. Workflow YAML check
    wf_issues, wf_count, wf_checked = check_workflows(root)
    issues.extend(wf_issues)

    errors = [i for i in issues if i.severity == "error"]
    warnings = [i for i in issues if i.severity == "warning"]

    if args.json:
        payload = {
            "ok": len(errors) == 0,
            "stats": {
                "qml_files": len(qml_files),
                "singletons": singleton_count,
                "registered_singletons": len(registered_singletons),
                "workflows": wf_count,
                "workflows_checked": wf_checked,
                "errors": len(errors),
                "warnings": len(warnings),
            },
            "issues": [asdict(i) for i in issues],
        }
        print(json.dumps(payload, indent=2))
    else:
        for issue in issues:
            loc = issue.path
            if issue.line is not None:
                loc = f"{loc}:{issue.line}"
                if issue.column is not None:
                    loc = f"{loc}:{issue.column}"
            print(f"[{issue.severity.upper()}] {issue.check}: {loc}: {issue.message}")
        if not args.quiet:
            wf_note = f"{wf_count} checked" if wf_checked else f"{wf_count} skipped (no PyYAML)"
            print(
                f"check-qml: scanned {len(qml_files)} QML files "
                f"({singleton_count} singletons, {len(registered_singletons)} registered), "
                f"workflows: {wf_note} — {len(errors)} error(s), {len(warnings)} warning(s)."
            )

    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
