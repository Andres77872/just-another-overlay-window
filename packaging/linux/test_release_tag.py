"""Release policy shared with the opencode-dashboard master workflow."""

import unittest

from release_tag import release_tag


class ReleaseVersionTests(unittest.TestCase):
    def test_first_linux_release(self):
        self.assertEqual(release_tag([], []), "v0.1.0")

    def test_master_increments_the_highest_patch_numerically(self):
        self.assertEqual(release_tag(["v0.1.9", "v0.1.10"], []), "v0.1.11")

    def test_rerun_reuses_the_tag_on_the_tested_commit(self):
        self.assertEqual(release_tag(["v0.1.0", "v0.1.1"], ["v0.1.0"]), "v0.1.0")

    def test_manual_minor_cut(self):
        for value in ("0.2.0", "v0.2.0"):
            self.assertEqual(release_tag(["v0.1.10"], [], value), "v0.2.0")
        for value in ("v0.0.0", "v0.1.0", "v0.2.1", "v1.0.0"):
            with self.assertRaises(ValueError):
                release_tag(["v0.1.10"], [], value)


if __name__ == "__main__":
    unittest.main()
