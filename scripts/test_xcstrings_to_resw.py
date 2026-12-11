#!/usr/bin/env python3
"""Tests for xcstrings-to-resw.py: python3 -m unittest discover -s scripts -p 'test_*.py'"""

import importlib.util
import os
import tempfile
import unittest
import xml.etree.ElementTree as ElementTree

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("xcstrings_to_resw", os.path.join(_here, "xcstrings-to-resw.py"))
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

LANGUAGES = ["fr", "de", "nl", "pt-BR", "es"]


def entry(values):
    return {"localizations": {lang: {"stringUnit": {"state": "needs_review", "value": v}} for lang, v in values.items()}}


class XcstringsToResw(unittest.TestCase):
    def test_converts_specifiers(self):
        self.assertEqual(tool.to_dotnet("Cloud %lld%%"), "Cloud {0}%")
        self.assertEqual(tool.to_dotnet("%@–%@"), "{0}–{1}")
        self.assertEqual(tool.to_dotnet("%2$@ de %1$@"), "{1} de {0}")
        self.assertEqual(tool.to_dotnet("Nuages %lld %%"), "Nuages {0} %")
        self.assertEqual(tool.to_dotnet("%d of %ld"), "{0} of {1}")
        self.assertEqual(tool.to_dotnet("No specifiers"), "No specifiers")

    def test_resource_names_match_the_app(self):
        # The same values StringKey_MatchesTheResourceGenerator asserts in C#.
        self.assertEqual(tool.resource_name("Refresh"), "S_0e91610117029a62")
        self.assertEqual(tool.resource_name("Cloud %lld%%"), "S_ca31a603705d00e5")

    def test_builds_every_language_with_the_source_as_english(self):
        catalog = {"sourceLanguage": "en", "strings": {
            "Cloud %lld%%": entry({lang: "X %lld%%" for lang in LANGUAGES}),
        }}
        tables, problems = tool.build([catalog])
        self.assertEqual(problems, [])
        name = tool.resource_name("Cloud %lld%%")
        self.assertEqual(tables["en"][name], "Cloud {0}%")
        self.assertEqual(tables["fr"][name], "X {0}%")
        self.assertEqual(sorted(tables), sorted(["en"] + LANGUAGES))

    def test_untranslated_keys_keep_the_source_text(self):
        catalog = {"sourceLanguage": "en", "strings": {"%@–%@": {"shouldTranslate": False}}}
        tables, problems = tool.build([catalog])
        self.assertEqual(problems, [])
        self.assertEqual(tables["de"][tool.resource_name("%@–%@")], "{0}–{1}")

    def test_fails_on_a_missing_language_or_specifier_mismatch(self):
        catalog = {"sourceLanguage": "en", "strings": {
            "Gusts %@": entry({"fr": "Rafales %@", "de": "Böen %lld", "nl": "Windstoten %@", "es": "Rachas %@"}),
        }}
        _, problems = tool.build([catalog])
        text = "\n".join(problems)
        self.assertIn("missing pt-BR", text)
        self.assertIn("de format specifiers", text)

    def test_fails_on_a_literal_brace(self):
        catalog = {"sourceLanguage": "en", "strings": {"A {b}": entry({lang: "A" for lang in LANGUAGES})}}
        _, problems = tool.build([catalog])
        self.assertTrue(any("literal brace" in p for p in problems))

    def test_finds_keys_used_in_csharp(self):
        with tempfile.TemporaryDirectory() as directory:
            with open(os.path.join(directory, "A.cs"), "w", encoding="utf-8") as handle:
                handle.write('var a = strings["Refresh"]; var b = Text().T("Cloud %lld%%", 3); var c = _s["Say \\"hi\\""];')
            self.assertEqual(tool.source_keys(directory), {"Refresh", "Cloud %lld%%", 'Say "hi"'})

    def test_writes_valid_resw(self):
        with tempfile.TemporaryDirectory() as directory:
            catalog = os.path.join(directory, "c.xcstrings")
            with open(catalog, "w", encoding="utf-8") as handle:
                import json
                json.dump({"sourceLanguage": "en", "strings": {"Fish & chips": entry({lang: "<P&C>" for lang in LANGUAGES})}}, handle)
            out = os.path.join(directory, "Strings")
            self.assertEqual(tool.main(["--out", out, catalog]), 0)
            root = ElementTree.parse(os.path.join(out, "fr", "Resources.resw")).getroot()
            data = root.find("data")
            self.assertEqual(data.get("name"), tool.resource_name("Fish & chips"))
            self.assertEqual(data.find("value").text, "<P&C>")
            self.assertTrue(os.path.exists(os.path.join(out, "en-US", "Resources.resw")))


if __name__ == "__main__":
    unittest.main()
