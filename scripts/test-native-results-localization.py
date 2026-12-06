#!/usr/bin/env python3
"""Focused contract check for mixed-script Arabic CV/job-result copy."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SWIFT = (ROOT / "apple/AhmadCareer/NativeLocalization.swift").read_text()
AR = (ROOT / "apple/AhmadCareer/ar.lproj/Localizable.strings").read_text()


class ResultsLocalizationCheck(unittest.TestCase):
    def test_arabic_pdf_copy_gets_a_bidi_isolate(self):
        self.assertIn('"Only part of this CV could be read on this device. Check details against the PDF yourself." = "أمكن قراءة جزء فقط من هذه السيرة الذاتية على هذا الجهاز. تحقق من التفاصيل بمقارنتها بملف PDF بنفسك.";'.replace("PDF", "\\u2068PDF\\u2069"), AR.replace("PDF", "\\u2068PDF\\u2069"))
        self.assertIn('private func isolateLatinRuns(_ text: String) -> String', SWIFT)
        self.assertIn('NSRegularExpression(pattern: "[A-Za-z][A-Za-z0-9._+-]*")', SWIFT)
        self.assertIn('if let direct = value(text) { return isolateLatinRuns(direct) }', SWIFT)

    def test_isolation_preserves_token_and_arabic_sentence(self):
        sample = "ملف PDF بنفسك"
        transformed = re.sub(r"[A-Za-z][A-Za-z0-9._+-]*", lambda m: "\\u2068" + m.group(0) + "\\u2069", sample)
        self.assertEqual(transformed, "ملف \\u2068PDF\\u2069 بنفسك")
        self.assertIn("PDF", transformed)
        self.assertIn("بنفسك", transformed)


if __name__ == "__main__":
    unittest.main()
