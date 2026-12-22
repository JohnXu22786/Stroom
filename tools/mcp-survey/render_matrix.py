#!/usr/bin/env python3
"""Render the human-readable matrix from projects.json."""

import json
import html
import re
from pathlib import Path
from urllib.parse import quote, urlsplit


ROOT = Path(__file__).resolve().parent
PROJECTS = ROOT / "projects.json"
OUTPUT = ROOT / "MATRIX.md"


def cell(value):
    text = html.escape(str(value).replace("\n", " ").replace("\r", " "), quote=False).replace("\\", "\\\\")
    for char in ("|", "[", "]", "`", "*", "_", "(", ")"):
        text = text.replace(char, "\\" + char)
    return text


def main():
    projects = json.loads(PROJECTS.read_text(encoding="utf-8"))
    lines = [
        "# MCP project compatibility matrix",
        "",
        f"**Static candidates:** {len(projects)}",
        "**Source pin:** each record links a commit-pinned source snapshot; the package version is copied from its manifest when present.",
        "**Execution policy:** no package installation, server launch, or protocol call was performed.",
        "",
        "| Project and pinned source | Student use | Version | Language/runtime | Transport | Entry point | Dependencies and install scripts | Permissions and blockers |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for project in projects:
        if not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", project["id"]):
            raise ValueError(f"unsafe project id: {project['id']!r}")
        evidence_url = project["evidence"][0]
        parsed = urlsplit(evidence_url)
        if parsed.scheme != "https" or parsed.netloc.lower() != "github.com" or parsed.query or parsed.fragment:
            raise ValueError(f"unsafe evidence URL for {project['id']}")
        # IDs are constrained to safe slugs by validate.py; keep link syntax out
        # of the generic table-cell escaping so it renders as an actual link.
        source = f"[{project['id']}]({quote(evidence_url, safe='/:')})"
        detail = f"{project['dependencies']} Install: {project['install_scripts']}"
        permissions = f"{project['permissions']} Blockers: {project['blockers']}"
        cells = [source] + [cell(value) for value in (
            project["use"], project["version"], project["language"], project["transport"],
            project["entrypoint"], detail, permissions,
        )]
        lines.append("| " + " | ".join(cells) + " |")
    lines += [
        "",
        "See [`projects.json`](projects.json) for category, source-check note, version, assessment, and per-project evidence URLs.",
        "Read [`README.md`](README.md) for scope, Stroom transport constraints, and reproduction steps.",
        "",
    ]
    OUTPUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUTPUT.name} with {len(projects)} records")


if __name__ == "__main__":
    main()
