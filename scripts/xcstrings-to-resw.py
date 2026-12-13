#!/usr/bin/env python3
# scripts/xcstrings-to-resw.py
#
# Purpose:
#   Generates the Windows app's .resw string resources from the String Catalogs.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Generate the Windows app's .resw string resources from String Catalogs.

Usage:
    scripts/xcstrings-to-resw.py --out <Strings dir> [--check-sources <dir>] <catalog.xcstrings> [...]

Writes <out>/<language>/Resources.resw for English (en-US, the source text) and each language in
check-localizations.REQUIRED_LANGUAGES. Resource names are "S_" plus the first 16 hex digits of the key's SHA-256,
the names `StringKey.Name` looks up in the app. Apple specifiers become .NET placeholders: %@, %lld, %d... become
{0}, {1}... in order, positional %2$@ becomes {1}, and %% becomes %.

Fails (exit 1, listing every problem) when a key misses a language, a translation's specifiers differ from its
source, a string contains a literal brace, or, with --check-sources, a key used in C# (strings["…"], text["…"] or
.T("…") under <dir>) is in none of the catalogs.
"""

import argparse
import glob
import hashlib
import importlib.util
import json
import os
import re
import sys
from xml.sax.saxutils import escape

# The scripts folder.
_here = os.path.dirname(os.path.abspath(__file__))
# Loads check-localizations.py as a module (its name has hyphens, so it can't be imported).
_spec = importlib.util.spec_from_file_location("check_localizations", os.path.join(_here, "check-localizations.py"))
# The localization checker, whose languages, specifier pattern and catalog check are reused here.
check_localizations = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_localizations)

# The translated languages, besides English.
LANGUAGES = check_localizations.REQUIRED_LANGUAGES
# Matches an Apple format specifier.
SPECIFIER = check_localizations.SPECIFIER
# Folder names the Windows resource system matches against the display language.
FOLDERS = {"en": "en-US", "fr": "fr", "de": "de", "nl": "nl", "pt-BR": "pt-BR", "es": "es"}
# C# lookups of a catalog key: strings["…"], _strings["…"], _s["…"], s["…"], text["…"], Text["…"], .T("…".
SOURCE_KEY = re.compile(r'(?:\b(?:_?strings|_?s|text|Text|p\.Text)\s*\[|\.T\()\s*"((?:[^"\\]|\\.)*)"')


def resource_name(key):
    """The resource name for a catalog key: "S_" and the first 16 hex digits of its SHA-256.

    Args:
        key: The catalog key.

    Returns:
        The resource name.
    """
    return "S_" + hashlib.sha256(key.encode("utf-8")).hexdigest()[:16]


def to_dotnet(text):
    """Converts Apple format specifiers to .NET placeholders.

    %@, %lld, %d... become {0}, {1}... in order; positional %2$@ becomes {1}; %% becomes %.

    Args:
        text: The text, with Apple specifiers.

    Returns:
        The text with .NET placeholders.
    """
    position = [0]

    def replace(match):
        """Converts one specifier.

        Args:
            match: The specifier's match.

        Returns:
            The placeholder, or % for %%.
        """
        explicit, _, conversion = match.groups()
        if conversion == "%":
            return "%"
        if explicit is not None:
            return "{%d}" % (int(explicit) - 1)
        index = position[0]
        position[0] += 1
        return "{%d}" % index

    return SPECIFIER.sub(replace, text)


def value_for(key, entry, language, source_language):
    """The string for one language: its stringUnit value, or for the source language the key itself.

    Args:
        key: The catalog key.
        entry: The key's catalog entry.
        language: The language.
        source_language: The catalog's source language.

    Returns:
        The string, or None when the language has none.
    """
    localization = entry.get("localizations", {}).get(language)
    if localization and "stringUnit" in localization:
        return localization["stringUnit"].get("value", "")
    if language == source_language:
        return key
    return None


def build(catalogs):
    """Builds the resource tables for parsed catalogs, and lists their problems.

    Args:
        catalogs: The parsed catalogs.

    Returns:
        ({language: {resource name: value}}, problems); the values use .NET placeholders.
    """
    problems = []
    tables = {language: {} for language in ["en"] + LANGUAGES}
    for catalog in catalogs:
        problems += check_localizations.check_catalog(catalog)
        source_language = catalog.get("sourceLanguage", "en")
        for key, entry in catalog.get("strings", {}).items():
            untranslated = entry.get("shouldTranslate") is False  # e.g. "%@–%@": the source text everywhere
            for language in tables:
                value = value_for(key, entry, source_language if untranslated else language, source_language)
                if value is None:
                    continue  # check_catalog reports the missing language.
                if "{" in value or "}" in value:
                    problems.append(f"{key!r}: {language} contains a literal brace")
                    continue
                tables[language][resource_name(key)] = to_dotnet(value)
    return tables, problems


def source_keys(directory):
    """The catalog keys the C# sources look up, skipping obj and bin folders.

    Args:
        directory: The folder to search.

    Returns:
        The set of keys, unescaped.

    Raises:
        OSError: A source file can't be read.
    """
    keys = set()
    for path in glob.glob(os.path.join(directory, "**", "*.cs"), recursive=True):
        if f"{os.sep}obj{os.sep}" in path or f"{os.sep}bin{os.sep}" in path:
            continue
        with open(path, encoding="utf-8") as handle:
            for match in SOURCE_KEY.finditer(handle.read()):
                keys.add(match.group(1).replace('\\"', '"').replace("\\\\", "\\"))
    return keys


def resw(table):
    """A Resources.resw file for one language.

    Args:
        table: The language's values by resource name.

    Returns:
        The file's text.
    """
    rows = "".join(
        f'  <data name="{name}" xml:space="preserve">\n    <value>{escape(value)}</value>\n  </data>\n'
        for name, value in sorted(table.items())
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by scripts/xcstrings-to-resw.py from the String Catalogs. Do not edit. -->\n"
        "<root>\n"
        '  <resheader name="resmimetype"><value>text/microsoft-resx</value></resheader>\n'
        '  <resheader name="version"><value>2.0</value></resheader>\n'
        '  <resheader name="reader"><value>System.Resources.ResXResourceReader, System.Windows.Forms, '
        "Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089</value></resheader>\n"
        '  <resheader name="writer"><value>System.Resources.ResXResourceWriter, System.Windows.Forms, '
        "Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089</value></resheader>\n"
        f"{rows}</root>\n"
    )


def main(argv):
    """Generates the .resw files, or fails listing every problem.

    Args:
        argv: The command-line arguments: --out, an optional --check-sources folder, and the catalogs.

    Returns:
        The exit status: 0 when the files were written, 1 on problems.

    Raises:
        OSError: A catalog can't be read or a file can't be written.
        json.JSONDecodeError: A catalog isn't valid JSON.
        SystemExit: The arguments are invalid (from argparse).
    """
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--check-sources")
    parser.add_argument("catalogs", nargs="+")
    args = parser.parse_args(argv)

    catalogs = []
    for path in args.catalogs:
        with open(path, encoding="utf-8") as handle:
            catalogs.append(json.load(handle))
    tables, problems = build(catalogs)
    if args.check_sources:
        known = {key for catalog in catalogs for key in catalog.get("strings", {})}
        for key in sorted(source_keys(args.check_sources) - known):
            problems.append(f"{key!r}: used in {args.check_sources} but in no catalog")
    if problems:
        print(f"{len(problems)} problem(s):")
        for problem in problems:
            print(f"  {problem}")
        return 1

    for language, table in tables.items():
        folder = os.path.join(args.out, FOLDERS[language])
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, "Resources.resw"), "w", encoding="utf-8") as handle:
            handle.write(resw(table))
    print(f"Wrote {len(tables)} languages, {len(tables['en'])} strings each, to {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
