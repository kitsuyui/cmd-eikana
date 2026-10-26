"""Regression tests for merge-time update and publishing boundaries."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

class ForkPolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for relative in ['Scripts/verify-fork.py', 'cmd-eikana/Info.plist',
                         'cmd-eikana/AppDelegate.swift', '⌘英かな.xcodeproj/project.pbxproj',
                         '.github/workflows/release.yml', '.github/workflows/release-notes.yml',
                         '.github/workflows/homebrew-cask.yml']:
            destination = self.root / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / relative, destination)

    def check_policy(self):
        return subprocess.run([sys.executable, str(self.root / 'Scripts/verify-fork.py')],
                              capture_output=True, text=True)

    def test_current_source_is_accepted(self):
        result = self.check_policy()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_unguarded_job_with_digit_and_underscore_is_rejected(self):
        path = self.root / '.github/workflows/release.yml'
        path.write_text(path.read_text() + '\n  publish_2:\n    runs-on: macos-26\n')
        self.assertNotEqual(self.check_policy().returncode, 0)

    def test_unknown_inline_job_layout_is_rejected(self):
        path = self.root / '.github/workflows/release.yml'
        path.write_text('name: Release\njobs: {}\n')
        self.assertNotEqual(self.check_policy().returncode, 0)

    def test_upstream_feed_restored_by_merge_is_rejected(self):
        path = self.root / 'cmd-eikana/Info.plist'
        path.write_text(path.read_text().replace('</dict>',
            '<key>SUFeedURL</key><string>https://example.invalid/appcast.xml</string></dict>'))
        self.assertNotEqual(self.check_policy().returncode, 0)

if __name__ == '__main__':
    unittest.main()
