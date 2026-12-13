#!/usr/bin/env python3
# scripts/xcstrings-to-android.py
#
# Purpose:
#   Generates the Android app's string resources and per-app language config from the String Catalogs.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Generate the Android app's string resources from String Catalogs.

Usage:
    scripts/xcstrings-to-android.py --out <res dir> [--check-sources <dir>] <catalog.xcstrings> [...]

Writes <out>/values/strings.xml (English, the source text), values-fr, values-de, values-nl, values-b+pt+BR and
values-es, and <out>/xml/locales_config.xml for per-app language. Resource names are "s_" plus the first 16 hex
digits of the key's SHA-256 (the digits the Windows resources use), the names the app's Strings helper looks up.
Apple specifiers become Java ones: %@ becomes %s, length modifiers go (%lld becomes %d), and a string with more
than one specifier has them numbered (%1$s, %2$s) as aapt requires; %% stays.

Fails (exit 1, listing every problem) when a key misses a language, a translation's specifiers differ from its
source, or, with --check-sources, a key used in Kotlin (strings["…"] or .t("…") under <dir>) is in none of the
catalogs.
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
# The resource folder for each language.
FOLDERS = {"en": "values", "fr": "values-fr", "de": "values-de", "nl": "values-nl", "pt-BR": "values-b+pt+BR", "es": "values-es"}
# Kotlin lookups of a catalog key: strings["…"], text["…"] or .t("….
SOURCE_KEY = re.compile(r'(?:\b(?:strings|text)\s*\[|\.t\()\s*"((?:[^"\\]|\\.)*)"')


def resource_name(key):
    """The resource name for a catalog key: "s_" and the first 16 hex digits of its SHA-256.

    Args:
        key: The catalog key.

    Returns:
        The resource name.
    """
    return "s_" + hashlib.sha256(key.encode("utf-8")).hexdigest()[:16]


def to_android(text):
    """Converts Apple format specifiers to java.util.Formatter ones.

    %@ becomes %s, length modifiers go, and a string with several specifiers has them numbered (%1$s, %2$s);
    %% stays.

    Args:
        text: The text, with Apple specifiers.

    Returns:
        The text with Java specifiers.
    """
    matches = [m for m in SPECIFIER.finditer(text) if m.group(3) != "%"]
    number = len(matches) > 1
    position = [0]

    def replace(match):
        """Converts one specifier.

        Args:
            match: The specifier's match.

        Returns:
            The Java specifier.
        """
        explicit, length, conversion = match.groups()
        whole = match.group(0)
        if conversion == "%":
            return whole
        body = whole[1:]
        if explicit is not None:
            body = body[len(explicit) + 1:]
        if length:
            index = body.rfind(length + conversion)
            body = body[:index] + conversion
        if conversion == "@":
            body = body[:-1] + "s"
        if explicit is not None:
            return "%" + explicit + "$" + body
        position[0] += 1
        return ("%%%d$" % position[0] + body) if number else "%" + body

    return SPECIFIER.sub(replace, text)


def escape_android(text):
    """XML-escapes text and applies aapt's escapes: backslash, quotes, newline, and @ or ? at the start.

    Args:
        text: The text.

    Returns:
        The escaped text, ready for a <string> element.
    """
    text = text.replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"').replace("\n", "\\n")
    if text.startswith("@") or text.startswith("?"):
        text = "\\" + text
    return escape(text)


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
        ({language: {resource name: value}}, problems); the values are in Android format, not yet escaped.
    """
    problems = []
    tables = {language: {} for language in ["en"] + LANGUAGES}
    for catalog in catalogs:
        problems += check_localizations.check_catalog(catalog)
        source_language = catalog.get("sourceLanguage", "en")
        for key, entry in catalog.get("strings", {}).items():
            untranslated = entry.get("shouldTranslate") is False
            for language in tables:
                value = value_for(key, entry, source_language if untranslated else language, source_language)
                if value is None:
                    continue  # check_catalog reports the missing language.
                tables[language][resource_name(key)] = to_android(value)
    return tables, problems


def source_keys(directory):
    """The catalog keys the Kotlin sources look up, skipping build folders.

    Args:
        directory: The folder to search.

    Returns:
        The set of keys, unescaped.

    Raises:
        OSError: A source file can't be read.
    """
    keys = set()
    for path in glob.glob(os.path.join(directory, "**", "*.kt"), recursive=True):
        if f"{os.sep}build{os.sep}" in path:
            continue
        with open(path, encoding="utf-8") as handle:
            for match in SOURCE_KEY.finditer(handle.read()):
                key = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), match.group(1))
                keys.add(key.replace('\\"', '"').replace("\\$", "$").replace("\\\\", "\\"))
    return keys


def strings_xml(table):
    """A strings.xml file for one language.

    Args:
        table: The language's values by resource name.

    Returns:
        The file's text.
    """
    rows = "".join(f'    <string name="{name}">{escape_android(value)}</string>\n' for name, value in sorted(table.items()))
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by scripts/xcstrings-to-android.py from the String Catalogs. Do not edit. -->\n"
        '<resources xmlns:tools="http://schemas.android.com/tools" tools:ignore="MissingTranslation,UnusedResources">\n'
        f"{rows}</resources>\n"
    )


def locales_config():
    """The per-app language config (res/xml/locales_config.xml).

    Returns:
        The file's text, listing English and the translated languages.
    """
    rows = "".join(f'    <locale android:name="{language}" />\n' for language in ["en"] + LANGUAGES)
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by scripts/xcstrings-to-android.py. Do not edit. -->\n"
        '<locale-config xmlns:android="http://schemas.android.com/apk/res/android">\n'
        f"{rows}</locale-config>\n"
    )


def main(argv):
    """Generates the string resources, or fails listing every problem.

    Args:
        argv: The command-line arguments: --out, an optional --check-sources folder, and the catalogs.

    Returns:
        The exit status: 0 when the resources were written, 1 on problems.

    Raises:
        OSError: A catalog can't be read or a resource can't be written.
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
        with open(os.path.join(folder, "strings.xml"), "w", encoding="utf-8") as handle:
            handle.write(strings_xml(table))
    os.makedirs(os.path.join(args.out, "xml"), exist_ok=True)
    with open(os.path.join(args.out, "xml", "locales_config.xml"), "w", encoding="utf-8") as handle:
        handle.write(locales_config())
    print(f"Wrote {len(tables)} languages, {len(tables['en'])} strings each, to {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
