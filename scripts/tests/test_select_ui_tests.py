import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest


SPEC = importlib.util.spec_from_file_location(
    "select_ui_tests",
    Path(__file__).resolve().parent.parent / "select-ui-tests.py",
)
ui = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = ui
SPEC.loader.exec_module(ui)

LIST = """
pr 60 FirstUITests/testMainFlow
nightly 50 FirstUITests/testDetail
nightly 20 SecondUITests/testOther
weekly 10 SecondUITests/testRare
"""


class SelectUITests(unittest.TestCase):
    def test_each_run_includes_the_smaller_ones(self):
        entries = ui.parse(LIST)
        self.assertEqual(ui.select(entries, "pr"), ["FirstUITests/testMainFlow"])
        self.assertEqual(len(ui.select(entries, "nightly")), 3)
        self.assertEqual(len(ui.select(entries, "weekly")), 4)

    def test_shards_cover_every_test_once_and_balance_time_with_the_unit_tests(self):
        entries = ui.parse(LIST)
        first, second = (ui.select(entries, "weekly", shard, 2) for shard in (1, 2))
        self.assertEqual(sorted(first + second), ui.select(entries, "weekly"))
        seconds = {entry.name: entry.seconds for entry in entries}
        self.assertEqual(ui.UNIT_TEST_SECONDS + sum(map(seconds.get, first)), 120)
        self.assertEqual(sum(map(seconds.get, second)), 110)

    def test_reports_duplicates_unknown_names_and_unlisted_tests(self):
        entries = ui.parse("pr 1 A/testOne\nnightly 1 A/testOne\npr 1 A/testGone\n")
        self.assertEqual(
            ui.problems(entries, {"A/testOne", "B/testNew"}),
            [
                "listed twice: A/testOne",
                "listed but not in HealthCompUITests: A/testGone",
                "not listed: B/testNew",
            ],
        )

    def test_rejects_malformed_lines(self):
        with self.assertRaises(ValueError):
            ui.parse("sometimes 5 A/testOne")

    def test_finds_tests_by_class(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, "A.swift").write_text(
                "final class FirstUITests: XCTestCase {\n"
                "    func testOne() {}\n"
                "    @MainActor func testTwo() throws {}\n"
                "    private func helper() {}\n"
                "}\n"
                "class SecondUITests: XCTestCase {\n"
                "    func testThree() {}\n"
                "}\n"
            )
            self.assertEqual(
                ui.tests_in_source(Path(directory)),
                {"FirstUITests/testOne", "FirstUITests/testTwo", "SecondUITests/testThree"},
            )


if __name__ == "__main__":
    unittest.main()
