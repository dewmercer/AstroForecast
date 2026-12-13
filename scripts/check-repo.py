#!/usr/bin/env python3
# scripts/check-repo.py
#
# Purpose:
#   Repository hygiene checks shared by the pre-commit hook and CI: source files must carry the MIT copyright and
#   SPDX header, and no secret (signing keys, keystore passwords, API tokens, private keys) may be committed.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Check source headers and look for secrets.

Usage:
    scripts/check-repo.py --staged     # the files staged for commit, as staged (the pre-commit hook)
    scripts/check-repo.py --all        # every tracked file, as checked out (CI)
    scripts/check-repo.py FILE...      # the named files, as on disk

Exits 1 and lists each problem when a check fails, 0 otherwise.
"""

import os
import re
import subprocess
import sys

# The extensions of files that must carry the header (data, resource and project files are left out).
SOURCE_EXTENSIONS = {".swift", ".kt", ".kts", ".cs", ".py", ".sh", ".xaml", ".iss", ".yml", ".yaml", ".toml", ".pro"}
# How many lines from the top the header must appear within (a shebang or XML declaration may come first).
HEADER_LINES = 25
# The header's two required markers.
HEADER_MARKERS = ("SPDX-License-Identifier:", "Copyright (c)")

# File names that hold secrets and must never be committed, matched against the path's last component.
SECRET_NAMES = re.compile(
    r"^(keystore\.properties|local\.properties|.+\.local\.xcconfig|\.env(\..+)?|settings\.local\.json"
    r"|credentials\.json"
    r"|AuthKey_.+\.p8|.+\.(jks|keystore|p8|p12|pfx|pem|key|mobileprovision|provisionprofile|cer))$",
    re.IGNORECASE,
)
# Secret-looking content, as (description, pattern). The patterns are split so this file doesn't match itself.
SECRET_CONTENT = [
    ("a private key", re.compile("-----BEGIN ([A-Z]+ )?" + "PRIVATE KEY-----")),
    ("an AWS access key", re.compile(r"\b" + "AKIA" + r"[0-9A-Z]{16}\b")),
    ("a GitHub token", re.compile(r"\b(" + "gh" + r"[pousr]_[A-Za-z0-9]{36,}|" + "github" + r"_pat_[A-Za-z0-9_]{40,})")),
    ("an Anthropic API key", re.compile(r"\b" + "sk-" + r"ant-[A-Za-z0-9_-]{20,}")),
    ("a Slack token", re.compile(r"\b" + "xox" + r"[abprs]-[A-Za-z0-9-]{10,}")),
    ("a Google API key", re.compile(r"\b" + "AI" + r"za[0-9A-Za-z_-]{35}\b")),
]
# A keystore or key password given a literal value in a .properties file.
PROPERTIES_PASSWORD = re.compile(r"^\s*(store|key)Password\s*[=:]\s*\S", re.IGNORECASE | re.MULTILINE)
# Paths exempt from the content checks: the tests of this script, which hold made-up secrets on purpose.
CONTENT_EXEMPT = {"scripts/test_check_repo.py"}


def needs_header(path):
    """Tells whether a file must carry the license header.

    Args:
        path: The file's repository-relative path.

    Returns:
        True for source, script and CI files (by extension).
    """
    return os.path.splitext(path)[1] in SOURCE_EXTENSIONS


def check_text(path, text):
    """Checks one file's path and contents.

    Args:
        path: The file's repository-relative path, with forward slashes.
        text: Its contents (decoded leniently; binary files give noise that matches nothing).

    Returns:
        A list of problems, each "path: what is wrong"; empty when the file passes.
    """
    problems = []
    name = path.rsplit("/", 1)[-1]
    if SECRET_NAMES.match(name):
        problems.append(f"{path}: this kind of file holds secrets and must not be committed")
    if needs_header(path):
        head = "\n".join(text.splitlines()[:HEADER_LINES])
        missing = [marker for marker in HEADER_MARKERS if marker not in head]
        if missing:
            problems.append(f"{path}: header lacks {' and '.join(repr(m) for m in missing)} "
                            "(expected: path, Purpose:, Copyright (c) 2026 David Mercer, SPDX-License-Identifier: MIT)")
    if path not in CONTENT_EXEMPT:
        for description, pattern in SECRET_CONTENT:
            if pattern.search(text):
                problems.append(f"{path}: contains what looks like {description}")
        if name.endswith(".properties") and PROPERTIES_PASSWORD.search(text):
            problems.append(f"{path}: contains a keystore or key password")
    return problems


def git(*args):
    """Runs git and returns its output.

    Args:
        *args: git's arguments.

    Returns:
        The standard output, as bytes.

    Raises:
        subprocess.CalledProcessError: git failed.
    """
    return subprocess.run(["git", *args], check=True, capture_output=True).stdout


def staged_files():
    """Lists the files staged for commit, added, copied, modified or renamed (deletions need no check).

    Returns:
        (path, contents) pairs, the contents as staged.

    Raises:
        subprocess.CalledProcessError: git failed.
    """
    names = git("diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z").decode().split("\0")
    return [(name, git("show", f":{name}").decode("utf-8", "replace")) for name in names if name]


def tracked_files():
    """Lists every tracked file, read from the working tree.

    Returns:
        (path, contents) pairs; a tracked file missing from disk is skipped.

    Raises:
        subprocess.CalledProcessError: git failed.
    """
    names = git("ls-files", "-z").decode().split("\0")
    return [(name, read(name)) for name in names if name and os.path.isfile(name)]


def read(path):
    """Reads a file leniently.

    Args:
        path: The file.

    Returns:
        Its contents, undecodable bytes replaced.

    Raises:
        OSError: The file can't be read.
    """
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def main(argv):
    """Runs the checks.

    Args:
        argv: The command-line arguments after the program name.

    Returns:
        0 when every file passes, 1 when any fails, 2 on a usage error.
    """
    if argv == ["--staged"]:
        files = staged_files()
    elif argv == ["--all"]:
        files = tracked_files()
    elif argv and not any(a.startswith("-") for a in argv):
        files = [(path.replace(os.sep, "/"), read(path)) for path in argv]
    else:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    problems = [problem for path, text in files for problem in check_text(path, text)]
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"check-repo: {len(problems)} problem(s) in {len(files)} file(s)", file=sys.stderr)
        return 1
    print(f"check-repo: {len(files)} file(s) OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
