#!/usr/bin/env python3
"""Tests of Scripts/afm_sections.swift (Specs/product-1-apple-models.md) on a made-up company. Standard library only.

  python3 -m unittest discover -s Scripts/tests -v

The script is compiled once with swiftc. Every test is skipped when swiftc or the FoundationModels framework is missing;
the dry run calls Apple's on-device model and is skipped when the model is not available on this Mac.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import sections as s  # noqa: E402

SOURCE = HERE.parent / "afm_sections.swift"
FIXTURE = HERE / "fixtures" / "afm_fictional.json"


class AppleSectionsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if shutil.which("swiftc") is None:
            raise unittest.SkipTest("swiftc is missing")
        cls.build = tempfile.TemporaryDirectory()
        cls.binary = Path(cls.build.name) / "afm_sections"
        result = subprocess.run(["swiftc", "-O", "-o", str(cls.binary), str(SOURCE)], capture_output=True, text=True)
        if result.returncode != 0:
            cls.build.cleanup()
            if "no such module 'FoundationModels'" in result.stderr:
                raise unittest.SkipTest("FoundationModels is missing")
            raise AssertionError(f"afm_sections.swift does not compile:\n{result.stderr}")

    @classmethod
    def tearDownClass(cls):
        cls.build.cleanup()

    def run_script(self, *arguments):
        return subprocess.run([str(self.binary), *map(str, arguments)], capture_output=True, text=True)

    def tampered_prompts(self, folder):
        """A copy of Prompts/ with one byte of the overview template changed."""
        copy = Path(folder) / "Prompts"
        shutil.copytree(s.PROMPTS, copy)
        template = copy / "overview.template.txt"
        data = bytearray(template.read_bytes())
        data[0] = ord("X") if data[0] != ord("X") else ord("Y")
        template.write_bytes(bytes(data))
        return copy

    def answer_line(self, condition, prompts):
        return {"id": "fictional-01", "section": "overview", "seed": 1, "condition": condition, "answer": "",
                "finish": "error", "seconds": 0, "prompts": prompts, "model": "x", "os": "x", "error": "x"}

    def test_hash_is_the_checker_hash(self):
        result = self.run_script("--hash-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), s.prompts_hash())

    def test_tampered_prompts_change_the_hash(self):
        with tempfile.TemporaryDirectory() as folder:
            result = self.run_script("--hash-only", "--prompts", self.tampered_prompts(folder))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotEqual(result.stdout.strip(), s.prompts_hash())

    def test_resume_refuses_other_prompts(self):
        with tempfile.TemporaryDirectory() as folder:
            answers = Path(folder) / "answers.jsonl"
            answers.write_text(json.dumps(self.answer_line("A", s.prompts_hash())) + "\n")
            before = answers.read_bytes()
            result = self.run_script("--texts", FIXTURE, "--answers", answers, "--prompts", self.tampered_prompts(folder))
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("holds answers of condition A with prompts", result.stderr)
            self.assertEqual(answers.read_bytes(), before)

    def test_resume_refuses_another_condition(self):
        with tempfile.TemporaryDirectory() as folder:
            answers = Path(folder) / "answers.jsonl"
            answers.write_text(json.dumps(self.answer_line("P", s.prompts_hash())) + "\n")
            result = self.run_script("--texts", FIXTURE, "--answers", answers)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("holds answers of condition P", result.stderr)

    def test_dry_run_is_read_by_the_checker(self):
        with tempfile.TemporaryDirectory() as folder:
            answers = Path(folder) / "answers.jsonl"
            result = self.run_script("--texts", FIXTURE, "--answers", answers)
            if result.returncode != 0 and "is not available" in result.stderr:
                self.skipTest("the on-device model is not available")
            self.assertEqual(result.returncode, 0, result.stderr)
            rows = s.read_jsonl(answers)
            self.assertEqual([(r["id"], r["section"]) for r in rows],
                             [("fictional-01", "overview"), ("fictional-01", "business")])
            for row in rows:
                self.assertEqual((row["seed"], row["condition"], row["prompts"]), (1, "A", s.prompts_hash()))
                self.assertEqual(row["finish"], "stop", row.get("error"))
                self.assertTrue(row["answer"].strip())
                self.assertGreater(row["promptTokens"], 0)
            texts = {t["id"]: t["text"] for t in json.loads(FIXTURE.read_text())["texts"]}
            counts, _ = s.check_counts(texts, rows)
            self.assertEqual(counts["A|overview|all"]["answers"], 1)
            self.assertEqual(counts["A|business|all"]["answers"], 1)
            again = self.run_script("--texts", FIXTURE, "--answers", answers)
            self.assertEqual(again.returncode, 0, again.stderr)
            self.assertEqual(len(s.read_jsonl(answers)), 2)


if __name__ == "__main__":
    unittest.main()
