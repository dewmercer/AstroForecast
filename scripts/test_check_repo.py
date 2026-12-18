#!/usr/bin/env python3
# scripts/test_check_repo.py
#
# Purpose:
#   Unit tests for check-repo.py (the header and secret checks). The secrets below are made up.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

"""Tests for check-repo.py: python3 -m unittest discover -s scripts -p 'test_*.py'"""

import importlib.util
import io
import os
import unittest
from contextlib import redirect_stderr

# The scripts folder, where the tool under test lives.
_here = os.path.dirname(os.path.abspath(__file__))
# Loads check-repo.py as a module (its name has a hyphen, so it can't be imported).
_spec = importlib.util.spec_from_file_location("check_repo", os.path.join(_here, "check-repo.py"))
# The tool under test.
tool = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tool)

# A complete header, as a Swift file would start.
HEADER = ("// Sources/Thing.swift\n//\n// Purpose:\n//   A thing.\n//\n"
          "// Copyright (c) 2026 David Mercer\n// SPDX-License-Identifier: MIT\n\nimport Foundation\n")


class CheckRepoTests(unittest.TestCase):
    """Tests for check_text."""

    def test_headed_source_passes(self):
        """A source file with both markers passes."""
        self.assertEqual(tool.check_text("Sources/Thing.swift", HEADER), [])

    def test_missing_markers_fail(self):
        """A source file missing either marker fails, naming what is missing."""
        problems = tool.check_text("Sources/Thing.swift", "import Foundation\n")
        self.assertEqual(len(problems), 1)
        self.assertIn("SPDX-License-Identifier:", problems[0])
        self.assertIn("Copyright (c)", problems[0])
        only_spdx = HEADER.replace("// Copyright (c) 2026 David Mercer\n", "")
        self.assertIn("Copyright (c)", tool.check_text("a.kt", only_spdx)[0])

    def test_header_must_be_near_the_top(self):
        """Markers below the first lines don't count."""
        self.assertTrue(tool.check_text("a.py", "\n" * 30 + HEADER))

    def test_data_files_need_no_header(self):
        """Data and resource files are not checked for a header."""
        for path in ["a.json", "Localizable.xcstrings", "Info.plist", "LICENSE", "res/values/strings.xml"]:
            self.assertEqual(tool.check_text(path, "{}"), [], path)

    def test_local_xcconfig_is_a_secret_file_name(self):
        """A local xcconfig (it holds the light-pollution key) is refused by name, wherever it is."""
        for path in ["AstroForecast/Config/LightPollution.local.xcconfig", "x.local.xcconfig"]:
            self.assertTrue(tool.check_text(path, ""), path)
        self.assertEqual(tool.check_text("AstroForecast/Config/Shared.xcconfig", ""), [])

    def test_secret_file_names_fail(self):
        """Signing keys, keystores and env files are refused by name, wherever they are."""
        for path in ["android/keystore.properties", "release.jks", "AuthKey_ABC123.p8", "cert.p12", ".env",
                     ".env.production", ".claude/settings.local.json", "dist.mobileprovision", "server.pem"]:
            self.assertTrue(tool.check_text(path, ""), path)
        for path in ["gradle.properties", "environment.swift", "keystore.md"]:
            self.assertEqual(tool.check_text(path, HEADER), [], path)

    def test_secret_content_fails(self):
        """Private keys and well-known token formats are found in any file."""
        samples = [
            "-----BEGIN RSA " + "PRIVATE KEY-----",
            "-----BEGIN " + "PRIVATE KEY-----",
            "key = AKIA" + "ABCDEFGHIJKLMNOP",
            "token: gh" + "p_" + "a" * 36,
            "sk-" + "ant-" + "x" * 30,
            "xox" + "b-1234567890-abc",
            "AI" + "za" + "B" * 35,
        ]
        for sample in samples:
            self.assertTrue(tool.check_text("notes.md", sample), sample)

    def test_properties_passwords_fail(self):
        """A literal keystore password in a .properties file fails; a Gradle script reading one doesn't."""
        self.assertTrue(tool.check_text("signing.properties", "storePassword=hunter2\n"))
        self.assertTrue(tool.check_text("signing.properties", "keyPassword: hunter2\n"))
        script = HEADER.replace("import Foundation", 'storePassword = props.getProperty("storePassword")')
        self.assertEqual(tool.check_text("app/build.gradle.kts", script), [])

    def test_ordinary_text_passes(self):
        """Ordinary text mentioning keys and passwords passes."""
        self.assertEqual(tool.check_text("README.md", "Notarizing asks for an app-specific password."), [])

    def test_usage_error(self):
        """Unknown options are a usage error."""
        with redirect_stderr(io.StringIO()):
            self.assertEqual(tool.main(["--bogus"]), 2)


if __name__ == "__main__":
    unittest.main()
