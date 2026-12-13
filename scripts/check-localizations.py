#!/usr/bin/env python3
# scripts/check-localizations.py
#
# Purpose:
#   Checks that String Catalogs are fully translated, with matching format specifiers in every
#   language.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Check that String Catalogs (.xcstrings) are fully translated.

Usage:
    scripts/check-localizations.py <catalog.xcstrings> [<catalog.xcstrings> ...]
    scripts/check-localizations.py --self-test

For every key (except those marked "shouldTranslate": false) each required
language must have a translation, and every translation must use the same
format specifiers as the source string. Exits 1 and lists the problems if not.
"""

import json
import re
import sys

# The languages every key must be translated into, besides the English source.
REQUIRED_LANGUAGES = ["fr", "de", "nl", "pt-BR", "es"]

# printf-style specifiers as used by Foundation: optional position (1$),
# flags, width, precision, length modifier and conversion. %% is a literal.
SPECIFIER = re.compile(
    r"%(?:(\d+)\$)?[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?"
    r"(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGaAcCsSp%])"
)


def specifiers(text):
    """Return the format specifiers in text, sorted, as a tuple.

    Args:
        text: A source string or translation.

    Returns:
        A tuple of (position, length modifier + conversion) pairs; unnumbered specifiers are numbered in order,
        and %% is skipped.
    """
    found = []
    next_position = 1
    for match in SPECIFIER.finditer(text):
        position, length, conversion = match.groups()
        if conversion == "%":
            continue
        if position is None:
            position = next_position
            next_position += 1
        found.append((int(position), (length or "") + conversion))
    return tuple(sorted(found))


def string_values(localization):
    """Yield a localization's string and every variation's (plural, device), recursively.

    Args:
        localization: One language's entry from a catalog.

    Yields:
        (label, value) pairs; the label is empty for the stringUnit and names the variation otherwise.
    """
    unit = localization.get("stringUnit")
    if unit is not None:
        yield "", unit.get("value", "")
    for kind, cases in localization.get("variations", {}).items():
        for case, nested in cases.items():
            for label, value in string_values(nested):
                yield f" [{kind}.{case}{label}]", value


def check_catalog(catalog):
    """Return the problems in one parsed catalog: missing languages and mismatched specifiers.

    Args:
        catalog: The catalog's parsed JSON.

    Returns:
        A list of problem descriptions; empty when the catalog is complete.
    """
    problems = []
    source_language = catalog.get("sourceLanguage", "en")
    for key, entry in catalog.get("strings", {}).items():
        if entry.get("shouldTranslate") is False:
            continue
        localizations = entry.get("localizations", {})
        source = localizations.get(source_language)
        source_values = list(string_values(source)) if source else []
        if not source_values:
            source_values = [("", key)]
        expected = {specifiers(value) for _, value in source_values}

        missing = [lang for lang in REQUIRED_LANGUAGES if lang not in localizations]
        if missing:
            problems.append(f"{key!r}: missing {', '.join(missing)}")

        for lang in REQUIRED_LANGUAGES:
            if lang not in localizations:
                continue
            values = list(string_values(localizations[lang]))
            if not values:
                problems.append(f"{key!r}: {lang} has no value")
            for label, value in values:
                if specifiers(value) not in expected:
                    problems.append(
                        f"{key!r}: {lang}{label} format specifiers "
                        f"{list(specifiers(value))} differ from source "
                        f"{' or '.join(str(list(e)) for e in sorted(expected))}"
                    )
    return problems


def self_test():
    """Checks check_catalog against a small catalog with known problems.

    Returns:
        0 when every expected problem is found and no others, otherwise 1.
    """
    catalog = {
        "sourceLanguage": "en",
        "strings": {
            "Skipped": {"shouldTranslate": False},
            "Done %lld%%": {
                "localizations": {
                    lang: {"stringUnit": {"state": "needs_review", "value": "OK %lld%%"}}
                    for lang in REQUIRED_LANGUAGES
                }
            },
            "%@ of %@": {
                "localizations": {
                    "en": {"stringUnit": {"state": "new", "value": "%1$@ of %2$@"}},
                    "fr": {"stringUnit": {"state": "needs_review", "value": "%2$@ de %1$@"}},
                    "de": {"stringUnit": {"state": "needs_review", "value": "%@ von %@"}},
                    "nl": {"stringUnit": {"state": "needs_review", "value": "%1$@ van"}},
                    "pt-BR": {"stringUnit": {"state": "needs_review", "value": "%1$@ de %2$lld"}},
                },
            },
            "%lld nights": {
                "localizations": {
                    lang: {"variations": {"plural": {
                        "one": {"stringUnit": {"state": "needs_review", "value": "%lld x"}},
                        "other": {"stringUnit": {"state": "needs_review",
                                                 "value": "%@ x" if lang == "es" else "%lld x"}},
                    }}}
                    for lang in REQUIRED_LANGUAGES
                }
            },
        },
    }
    problems = check_catalog(catalog)
    expected_fragments = [
        "'%@ of %@': missing es",
        "'%@ of %@': nl format specifiers",
        "'%@ of %@': pt-BR format specifiers",
        "'%lld nights': es [plural.other] format specifiers",
    ]
    failures = []
    for fragment in expected_fragments:
        if not any(p.startswith(fragment) for p in problems):
            failures.append(f"expected a problem starting {fragment!r}")
    if len(problems) != len(expected_fragments):
        failures.append(f"expected {len(expected_fragments)} problems, got {problems}")
    for failure in failures:
        print(f"SELF-TEST FAIL: {failure}")
    if not failures:
        print("self-test passed")
    return 1 if failures else 0


def main(argv):
    """Checks each catalog named, or runs the self-test.

    Args:
        argv: The command-line arguments: catalog paths, or --self-test.

    Returns:
        The exit status: 0 when every catalog is complete, 1 on problems, 2 for usage.

    Raises:
        OSError: A catalog can't be read.
        json.JSONDecodeError: A catalog isn't valid JSON.
    """
    if argv == ["--self-test"]:
        return self_test()
    if not argv:
        print(__doc__.strip())
        return 2
    status = 0
    for path in argv:
        with open(path, encoding="utf-8") as file:
            problems = check_catalog(json.load(file))
        if problems:
            status = 1
            print(f"{path}: {len(problems)} problem(s)")
            for problem in problems:
                print(f"  {problem}")
        else:
            print(f"{path}: OK")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
