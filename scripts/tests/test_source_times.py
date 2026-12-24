import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SPEC = importlib.util.spec_from_file_location(
    "source_times",
    Path(__file__).resolve().parent.parent / "source-times.py",
)
times = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(times)


class SourceTimesTests(unittest.TestCase):
    def test_only_unchanged_files_get_their_old_time_back(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory, "checkout")
            root.mkdir()
            manifest = Path(directory, "times.json")
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            for name in ("same.swift", "edited.swift", "removed.swift"):
                (root / name).write_text(name)
                os.utime(root / name, ns=(1_000_000_007, 1_000_000_007))
            subprocess.run(["git", "add", "-A"], cwd=root, check=True)
            (root / "untracked.swift").write_text("untracked")
            self.assertEqual(times.save(root, manifest), 3)

            (root / "same.swift").write_text("same.swift")
            (root / "edited.swift").write_text("another version")
            (root / "removed.swift").unlink()
            (root / "added.swift").write_text("added")
            self.assertEqual(times.restore(root, manifest), 1)
            self.assertEqual((root / "same.swift").stat().st_mtime_ns, 1_000_000_007)
            for name in ("edited.swift", "added.swift", "untracked.swift"):
                self.assertGreater((root / name).stat().st_mtime_ns, 1_000_000_007)


if __name__ == "__main__":
    unittest.main()
