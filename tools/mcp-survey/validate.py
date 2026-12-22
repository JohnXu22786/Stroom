#!/usr/bin/env python3
"""Validate the checked-in, static MCP compatibility survey."""

import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from pathlib import PurePosixPath
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parent
DATA = ROOT / "projects.json"
MIN_PROJECTS = 30
FIELDS = (
    "id", "repository", "category", "use", "source_checked", "version",
    "language", "transport", "entrypoint", "dependencies", "permissions",
    "install_scripts", "blockers", "assessment", "source_revision", "source_files", "evidence",
)
TEXT_FIELDS = tuple(field for field in FIELDS if field not in ("source_files", "evidence"))
IMPLEMENTATION_SUFFIXES = {".c", ".cc", ".cpp", ".cs", ".go", ".java", ".js", ".jsx", ".mjs", ".py", ".rb", ".rs", ".sh", ".ts", ".tsx"}
PACKAGE_MANIFESTS = {"package.json", "pyproject.toml", "requirements.txt", "Dockerfile"}


def fail(message):
    print(f"ERROR: {message}", file=sys.stderr)
    return 1


def normalized_repo_path(value):
    if (
        not isinstance(value, str)
        or not value
        or "\\" in value
        or any(char.isspace() or ord(char) < 32 or ord(char) == 127 for char in value)
    ):
        return False
    decoded = unquote(value)
    path = PurePosixPath(decoded)
    parts = path.parts
    return (
        decoded == value
        and bool(parts)
        and not path.is_absolute()
        and path.as_posix() == value
        and all(part not in ("", ".", "..") for part in parts)
    )


def clean_url_text(value):
    return (
        isinstance(value, str)
        and bool(value)
        and not any(char.isspace() or ord(char) < 32 or ord(char) == 127 for char in value)
    )


def main():
    try:
        projects = json.loads(DATA.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return fail(f"cannot read {DATA.name}: {exc}")
    if not isinstance(projects, list):
        return fail("top-level JSON value must be an array")
    if len(projects) < MIN_PROJECTS:
        return fail(f"expected at least {MIN_PROJECTS} project records, got {len(projects)}")

    seen = set()
    seen_packages = set()
    seen_implementation_files = set()
    source_paths = set()
    package_checks = set()
    declared_package_dirs = {}
    for candidate in projects:
        if not isinstance(candidate, dict) or not isinstance(candidate.get("repository"), str):
            continue
        candidate_files = candidate.get("source_files")
        if not isinstance(candidate_files, list):
            continue
        candidate_manifests = [
            path for path in candidate_files
            if isinstance(path, str) and PurePosixPath(path).name in PACKAGE_MANIFESTS
        ]
        if len(candidate_manifests) == 1:
            repository_key = candidate["repository"].casefold()
            package_dir = PurePosixPath(candidate_manifests[0]).parent.as_posix()
            declared_package_dirs.setdefault(repository_key, set()).add(package_dir)
    for index, project in enumerate(projects, 1):
        if not isinstance(project, dict):
            return fail(f"record {index} must be an object")
        missing = [field for field in FIELDS if field not in project]
        if missing:
            return fail(f"record {index} is missing: {', '.join(missing)}")
        if not all(isinstance(project[field], str) and project[field].strip() for field in TEXT_FIELDS):
            return fail(f"record {index} has an empty or non-string required value")
        if len(project["source_revision"]) != 40 or any(char not in "0123456789abcdef" for char in project["source_revision"].lower()):
            return fail(f"{project['id']}: source_revision must be a full Git commit SHA")
        if not isinstance(project["source_files"], list) or not project["source_files"] or not all(normalized_repo_path(path) for path in project["source_files"]):
            return fail(f"{project['id']}: source_files must list the inspected source metadata files or their absence")
        if project["id"] in seen:
            return fail(f"duplicate project id: {project['id']}")
        if not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", project["id"]):
            return fail(f"{project['id']}: id must be a lowercase hyphenated slug")
        seen.add(project["id"])
        repository_key = project["repository"].casefold()
        manifests = [path for path in project["source_files"] if PurePosixPath(path).name in PACKAGE_MANIFESTS]
        if len(manifests) != 1:
            return fail(f"{project['id']}: source_files must identify exactly one package manifest or Dockerfile")
        package_directory = PurePosixPath(manifests[0]).parent.as_posix()
        package_key = (repository_key, package_directory)
        if package_key in seen_packages:
            return fail(f"{project['id']}: package directory is already assigned to another project: {package_directory}")
        seen_packages.add(package_key)
        implementation_files = [
            path for path in project["source_files"]
            if PurePosixPath(path).suffix.lower() in IMPLEMENTATION_SUFFIXES
        ]
        if not implementation_files:
            return fail(f"{project['id']}: source_files must include an inspected implementation file")
        if package_directory != "." and any(
            path != package_directory and not path.startswith(package_directory + "/")
            for path in implementation_files
        ):
            return fail(f"{project['id']}: implementation files must belong to the selected package manifest directory")
        for other_directory in declared_package_dirs.get(repository_key, set()):
            nested = (package_directory == "." and other_directory != ".") or (
                package_directory != "." and other_directory.startswith(package_directory + "/")
            )
            if nested and any(
                path == other_directory or path.startswith(other_directory + "/")
                for path in implementation_files
            ):
                return fail(f"{project['id']}: implementation is owned by a more specific package directory: {other_directory}")
        for path in implementation_files:
            source_key = (repository_key, path)
            if source_key in seen_implementation_files:
                return fail(f"{project['id']}: implementation file is already assigned to another project: {path}")
            seen_implementation_files.add(source_key)
        if not isinstance(project["evidence"], list) or not project["evidence"]:
            return fail(f"{project['id']}: evidence must be a non-empty array")
        if not clean_url_text(project["repository"]):
            return fail(f"{project['id']}: repository URL contains whitespace or controls")
        repository_url = urlsplit(project["repository"])
        if repository_url.scheme != "https" or repository_url.netloc.lower() != "github.com" or repository_url.query or repository_url.fragment:
            return fail(f"{project['id']}: repository must be a GitHub HTTPS URL")
        repository = repository_url.path.strip("/")
        if (
            len(repository.split("/")) != 2
            or repository_url.path != f"/{repository}"
            or not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository)
            or any(part in (".", "..") for part in repository.split("/"))
            or project["repository"] != f"https://github.com/{repository}"
        ):
            return fail(f"{project['id']}: repository URL must name owner/repository")
        urls = project["evidence"]
        blob_paths = set()
        tree_paths = set()
        for value in urls:
            if not clean_url_text(value):
                return fail(f"{project['id']}: evidence URL contains whitespace or controls")
            parsed = urlsplit(value)
            if parsed.scheme != "https" or parsed.netloc.lower() != "github.com" or parsed.query or parsed.fragment:
                return fail(f"{project['id']}: evidence must be a GitHub HTTPS URL: {value}")
            if value != f"https://github.com{parsed.path}":
                return fail(f"{project['id']}: evidence URL must use canonical GitHub URL syntax: {value}")
            matched_kind = next((kind for kind in ("tree", "blob") if parsed.path.startswith(f"/{repository}/{kind}/")), None)
            if not matched_kind:
                return fail(f"{project['id']}: evidence must pin a GitHub tree/blob revision for its repository: {value}")
            ref_and_path = parsed.path.removeprefix(f"/{repository}/{matched_kind}/").split("/", 1)
            ref = ref_and_path[0]
            relative_path = ref_and_path[1] if len(ref_and_path) > 1 else ""
            if ref != project["source_revision"]:
                return fail(f"{project['id']}: evidence ref {ref} does not match source_revision {project['source_revision']}")
            if relative_path and not normalized_repo_path(relative_path):
                return fail(f"{project['id']}: evidence path must be a normalized repository-relative path: {relative_path}")
            if matched_kind == "blob":
                if not relative_path:
                    return fail(f"{project['id']}: blob evidence must identify a file")
                blob_paths.add(relative_path)
            elif relative_path and not any(
                source_file == relative_path or source_file.startswith(relative_path + "/")
                for source_file in project["source_files"]
            ):
                return fail(f"{project['id']}: tree evidence must be an ancestor of its source_files: {relative_path}")
            if matched_kind == "tree" and relative_path and not (
                manifests[0] == relative_path or manifests[0].startswith(relative_path + "/")
            ):
                return fail(f"{project['id']}: pinned tree evidence must cover package manifest: {relative_path}")
            if matched_kind == "tree":
                tree_paths.add(relative_path or ".")
            source_paths.add((repository, ref, matched_kind, relative_path))
        if blob_paths != set(project["source_files"]):
            return fail(f"{project['id']}: pinned blob evidence must exactly match source_files")
        if package_directory not in tree_paths:
            return fail(f"{project['id']}: tree evidence must pin the exact package directory: {package_directory}")
        package_checks.add((repository, project["source_revision"], package_directory, tuple(implementation_files)))
    if "--check-source" in sys.argv:
        repository_revisions = sorted({(repository, ref) for repository, ref, _kind, _path in source_paths})
        for repository, ref in repository_revisions:
            commit_request = urllib.request.Request(
                f"https://api.github.com/repos/{repository}/git/commits/{ref}",
                headers={"Accept": "application/vnd.github+json", "User-Agent": "Stroom-static-mcp-survey"},
            )
            try:
                with urllib.request.urlopen(commit_request, timeout=20) as response:
                    commit = json.load(response)
            except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError) as exc:
                return fail(f"GitHub commit unavailable for {repository}@{ref}: {exc}")
            if commit.get("sha") != ref:
                return fail(f"GitHub did not confirm {ref} as a commit for {repository}")
            commit_tree = commit.get("tree", {}).get("sha")
            if not isinstance(commit_tree, str) or not re.fullmatch(r"[0-9a-f]{40}", commit_tree):
                return fail(f"GitHub returned an invalid root tree for {repository}@{ref}")
            request = urllib.request.Request(
                f"https://api.github.com/repos/{repository}/git/trees/{commit_tree}?recursive=1",
                headers={"Accept": "application/vnd.github+json", "User-Agent": "Stroom-static-mcp-survey"},
            )
            try:
                with urllib.request.urlopen(request, timeout=20) as response:
                    tree = json.load(response)
            except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError) as exc:
                return fail(f"GitHub source tree unavailable for {repository}@{ref} (tree {commit_tree}): {exc}")
            if tree.get("truncated"):
                return fail(f"GitHub returned a truncated tree for {repository}@{ref}")
            entries = tree.get("tree")
            if not isinstance(entries, list):
                return fail(f"GitHub returned an invalid tree for {repository}@{ref}")
            types = {entry.get("path"): entry.get("type") for entry in entries if isinstance(entry, dict)}
            package_manifests = {"package.json", "pyproject.toml", "requirements.txt", "Dockerfile"}
            for package_repository, package_ref, package_directory, implementation_files in package_checks:
                if (package_repository, package_ref) != (repository, ref):
                    continue
                for source_file in implementation_files:
                    parent = PurePosixPath(source_file).parent
                    while parent.as_posix() not in (package_directory, "."):
                        nested_dir = parent.as_posix()
                        if any(types.get(f"{nested_dir}/{manifest}") == "blob" for manifest in package_manifests):
                            return fail(f"GitHub source is owned by a more specific package manifest: {repository}/{nested_dir}")
                        parent = parent.parent
            for entry_repository, entry_ref, kind, path in source_paths:
                if (entry_repository, entry_ref) != (repository, ref):
                    continue
                if kind == "tree" and not path:
                    continue
                expected_type = "tree" if kind == "tree" else "blob"
                if types.get(path) != expected_type:
                    return fail(f"GitHub {kind} path missing or wrong type: {repository}/{path} at {ref}")
        print(f"OK: GitHub API confirms {len(repository_revisions)} public commit/tree pairs and {len(source_paths)} pinned tree/blob paths")
    print(f"OK: {len(projects)} unique static MCP project records; required fields and HTTPS evidence links present")
    print("No package was installed, launched, or contacted by this validator.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
