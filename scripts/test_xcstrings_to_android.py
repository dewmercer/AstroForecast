#!/usr/bin/env python3
# scripts/test_xcstrings_to_android.py
#
# Purpose:
#   Unit tests for xcstrings-to-android.py.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Tests for xcstrings-to-android.py: python3 -m unittest discover -s scripts -p 'test_*.py'"""

import importlib.util
import io
import json
import os
import tempfile
import unittest
import xml.etree.ElementTree as ElementTree
from contextlib import redirect_stdout

# The scripts folder, where the tool under test lives.
_here = os.path.dirname(os.path.abspath(__file__))
# Loads xcstrings-to-android.py as a module (its name has hyphens, so it can't be imported).
_spec = importlib.util.spec_from_file_location("xcstrings_to_android", os.path.join(_here, "xcstrings-to-android.py"))
# The tool under test.
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

# The languages every key is translated into in the test catalogs.
LANGUAGES = ["fr", "de", "nl", "pt-BR", "es"]


def entry(values):
    """A catalog entry with these translations.

    Args:
        values: The translations by language.

    Returns:
        The entry, each translation in a stringUnit.
    """
    return {"localizations": {lang: {"stringUnit": {"state": "needs_review", "value": v}} for lang, v in values.items()}}


def write_catalog(directory, strings):
    """Writes a catalog file with these strings.

    Args:
        directory: The folder to write it in.
        strings: The catalog's entries by key.

    Returns:
        The catalog's path.
    """
    path = os.path.join(directory, "c.xcstrings")
    with open(path, "w", encoding="utf-8") as handle:
        json.dump({"sourceLanguage": "en", "strings": strings}, handle)
    return path


class XcstringsToAndroid(unittest.TestCase):
    """Tests for xcstrings-to-android.py."""
    def test_resource_names_use_the_same_digits_as_windows(self):
        # S_ca31a603705d00e5 is what the resw generator and StringKey.Name give this key.
        """Resource names use the same hash digits as the Windows resources, with an "s_" prefix."""
        self.assertEqual(tool.resource_name("Cloud %lld%%"), "s_ca31a603705d00e5")
        self.assertEqual(tool.resource_name("Refresh"), "s_0e91610117029a62")

    def test_converts_specifiers(self):
        """Apple specifiers become Java ones, numbered when there are several."""
        self.assertEqual(tool.to_android("Cloud %lld%%"), "Cloud %d%%")
        self.assertEqual(tool.to_android("%@ · %@"), "%1$s · %2$s")
        self.assertEqual(tool.to_android("%2$@ de %1$@"), "%2$s de %1$s")
        self.assertEqual(tool.to_android("%.1f °C"), "%.1f °C")
        self.assertEqual(tool.to_android("%d of %ld"), "%1$d of %2$d")
        self.assertEqual(tool.to_android("No specifiers"), "No specifiers")

    def test_escapes_for_android_resources(self):
        """Values are XML-escaped and get aapt's escapes: quotes, backslashes, newlines, and @ or ? at the start."""
        self.assertEqual(tool.escape_android("Don't"), "Don\\'t")
        self.assertEqual(tool.escape_android('Say "hi"'), 'Say \\"hi\\"')
        self.assertEqual(tool.escape_android("@home"), "\\@home")
        self.assertEqual(tool.escape_android("?why"), "\\?why")
        self.assertEqual(tool.escape_android("Fish & <chips>"), "Fish &amp; &lt;chips&gt;")
        self.assertEqual(tool.escape_android("a\\b\nc"), "a\\\\b\\nc")

    def test_missing_language_fails_listing_the_key(self):
        """A key missing a language fails the run and names the key."""
        with tempfile.TemporaryDirectory() as directory:
            path = write_catalog(directory, {"Gusts %@": entry({"fr": "Rafales %@", "de": "Böen %@", "nl": "Windstoten %@", "pt-BR": "Rajadas %@"})})
            out = io.StringIO()
            with redirect_stdout(out):
                code = tool.main(["--out", os.path.join(directory, "res"), path])
            self.assertEqual(code, 1)
            self.assertIn("Gusts %@", out.getvalue())
            self.assertIn("missing es", out.getvalue())

    def test_writes_every_language_and_the_locale_config(self):
        """Writes strings.xml for every language and the per-app language config."""
        with tempfile.TemporaryDirectory() as directory:
            path = write_catalog(directory, {
                "Don't": entry({lang: "N'importe" for lang in LANGUAGES}),
                "%@–%@": {"shouldTranslate": False},
            })
            res = os.path.join(directory, "res")
            with redirect_stdout(io.StringIO()):
                self.assertEqual(tool.main(["--out", res, path]), 0)
            for folder in ["values", "values-fr", "values-de", "values-nl", "values-b+pt+BR", "values-es"]:
                self.assertTrue(os.path.exists(os.path.join(res, folder, "strings.xml")), folder)
            root = ElementTree.parse(os.path.join(res, "values", "strings.xml")).getroot()
            values = {e.get("name"): e.text for e in root.findall("string")}
            self.assertEqual(values[tool.resource_name("Don't")], "Don\\'t")
            german = ElementTree.parse(os.path.join(res, "values-de", "strings.xml")).getroot()
            self.assertEqual({e.get("name"): e.text for e in german.findall("string")}[tool.resource_name("%@–%@")], "%1$s–%2$s")
            config = ElementTree.parse(os.path.join(res, "xml", "locales_config.xml")).getroot()
            names = [e.get("{http://schemas.android.com/apk/res/android}name") for e in config.findall("locale")]
            self.assertEqual(names, ["en", "fr", "de", "nl", "pt-BR", "es"])

    def test_finds_keys_used_in_kotlin(self):
        """Finds the catalog keys the Kotlin sources look up."""
        with tempfile.TemporaryDirectory() as directory:
            with open(os.path.join(directory, "A.kt"), "w", encoding="utf-8") as handle:
                handle.write('val a = strings["Refresh"]; val b = s.t("Cloud %lld%%", 3); val c = strings["Say \\"hi\\""]; '
                             'val d = p.text["Low cloud"]; val e = text.t("Best window %@ (1\\u00A0h only)", w)')
            self.assertEqual(tool.source_keys(directory),
                             {"Refresh", "Cloud %lld%%", 'Say "hi"', "Low cloud", "Best window %@ (1 h only)"})

    def test_check_sources_fails_on_an_unknown_key(self):
        """A key used in the sources but in no catalog fails the run."""
        with tempfile.TemporaryDirectory() as directory:
            path = write_catalog(directory, {"Refresh": entry({lang: "R" for lang in LANGUAGES})})
            src = os.path.join(directory, "src")
            os.makedirs(src)
            with open(os.path.join(src, "B.kt"), "w", encoding="utf-8") as handle:
                handle.write('strings["Refresh"]; strings["Nope"]')
            out = io.StringIO()
            with redirect_stdout(out):
                code = tool.main(["--out", os.path.join(directory, "res"), "--check-sources", src, path])
            self.assertEqual(code, 1)
            self.assertIn("'Nope'", out.getvalue())


if __name__ == "__main__":
    unittest.main()
