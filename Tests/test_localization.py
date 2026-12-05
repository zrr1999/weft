"""Regressions that can look translated in Xcode while shipping stale or unusable text."""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("localization", Path(__file__).resolve().parents[1] / "scripts/check-localization.py")
localization = importlib.util.module_from_spec(spec)
spec.loader.exec_module(localization)


class CatalogTests(unittest.TestCase):
    def read(self, key, chinese):
        entry = {"localizations": {"zh-Hans": chinese}}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Localizable.xcstrings"
            path.write_text(json.dumps({"sourceLanguage": "en", "strings": {key: entry}, "version": "1.0"}))
            return localization.read_catalog(path)

    def test_each_plural_form_needs_a_reviewed_translation_with_the_count(self):
        key = "%lld tabs"
        for state, text, valid in [("translated", "%lld 个标签页", True), ("needs_review", "%lld 个标签页", False),
                                   ("translated", "标签页", False), ("new", "", False)]:
            with self.subTest(state=state, text=text):
                forms = {"other": {"stringUnit": {"state": state, "value": text}}}
                if valid:
                    self.assertIn(key, self.read(key, {"variations": {"plural": forms}}))
                else:
                    with self.assertRaises(ValueError):
                        self.read(key, {"variations": {"plural": forms}})

    def test_missing_chinese_or_missing_siri_application_name_fails(self):
        with self.assertRaisesRegex(ValueError, "missing or unreviewed"):
            self.read("Restore Last Closed Tab", {})
        with self.assertRaisesRegex(ValueError, "substitution tokens"):
            self.read("Search with ${applicationName}", {"stringUnit": {"state": "translated", "value": "搜索"}})

    def test_release_app_intent_parameters_are_checked_without_source_locations(self):
        entries = [{"key": "Search for", "comment": ""},
                   {"key": "Question", "location": {"startingLine": 12}}]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "AppShortcuts.stringsdata"
            path.write_text(json.dumps({"source": "AppShortcuts.swift", "tables": {"Localizable": entries}}))
            self.assertEqual(localization.swift_keys(path.parent),
                             [("Localizable", "Search for", "AppShortcuts.swift"),
                              ("Localizable", "Question", "AppShortcuts.swift:12")])


if __name__ == "__main__":
    unittest.main()
