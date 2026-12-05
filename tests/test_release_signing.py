import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(sys.platform == "darwin", "Requires macOS shell tools")
class ReleaseSigningTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.root = Path(self.temporary_directory.name) / "repo"
        (self.root / "scripts").mkdir(parents=True)
        (self.root / ".git").mkdir()
        self.script = self.root / "scripts/release.sh"
        shutil.copy2(REPOSITORY_ROOT / "scripts/release.sh", self.script)

        bin_path = Path(self.temporary_directory.name) / "bin"
        bin_path.mkdir()

        git_stub = bin_path / "git"
        git_stub.write_text(
            f"#!{sys.executable}\n"
            "import sys\n"
            "args = sys.argv[1:]\n"
            "if args[:2] == ['branch', '--show-current']:\n"
            "    print('main')\n"
            "    sys.exit(0)\n"
            "if args and args[0] == 'status':\n"
            "    sys.exit(0)\n"
            "if args and args[0] == 'log':\n"
            "    print('- test commit (1234567)')\n"
            "    sys.exit(0)\n"
            "sys.exit(1)\n"
        )
        git_stub.chmod(0o755)

        gh_stub = bin_path / "gh"
        gh_stub.write_text("#!/bin/sh\nexit 1\n")
        gh_stub.chmod(0o755)

        security_stub = bin_path / "security"
        security_stub.write_text("#!/bin/sh\nprintf '%s\\n' \"$CODEXBAR_TEST_IDENTITIES\"\n")
        security_stub.chmod(0o755)

        for tool in ["xcodebuild", "codesign", "hdiutil", "ditto", "unzip", "shasum"]:
            stub = bin_path / tool
            stub.write_text("#!/bin/sh\nexit 0\n")
            stub.chmod(0o755)

        self.environment = os.environ.copy()
        self.environment["PATH"] = str(bin_path) + os.pathsep + self.environment["PATH"]
        self.environment["NO_COLOR"] = "1"
        self.environment["CODEXBAR_TEST_IDENTITIES"] = ""
        self.environment.pop("CODEXBAR_RELEASE_SIGN_IDENTITY", None)
        self.environment.pop("CODEXBAR_SIGNING_IDENTITY", None)

    def invoke(self, *arguments):
        return subprocess.run(
            ["/bin/bash", str(self.script), "--dry-run", "--yes", "--tag", "v2026.12.05", *arguments],
            cwd=self.root,
            env=self.environment,
            capture_output=True,
            text=True,
            timeout=10,
        )

    def dry_run_commands(self, stdout):
        return [shlex.split(line[2:]) for line in stdout.splitlines() if line.startswith("+ ")]

    def test_prefers_single_developer_id_over_apple_development(self):
        self.environment["CODEXBAR_TEST_IDENTITIES"] = "\n".join([
            '  1) AAAA1111 "Apple Development: Dev (TEAM1)"',
            '  2) DDDD2222 "Developer ID Application: Org (TEAM2)"',
        ])
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.dry_run_commands(result.stdout)
        archive_cmd = next(cmd for cmd in commands if cmd[0] == "xcodebuild")
        self.assertIn("CODE_SIGNING_ALLOWED=YES", archive_cmd)
        self.assertIn("CODE_SIGN_IDENTITY=DDDD2222", archive_cmd)
        self.assertIn("CODE_SIGN_STYLE=Manual", archive_cmd)
        self.assertIn("DEVELOPMENT_TEAM=", archive_cmd)
        self.assertIn("OTHER_CODE_SIGN_FLAGS=--timestamp", archive_cmd)
        self.assertFalse(any(cmd[:3] == ["codesign", "--force", "--deep"] for cmd in commands))

    def test_uses_single_apple_development_when_no_developer_id_exists(self):
        self.environment["CODEXBAR_TEST_IDENTITIES"] = '  1) AAAA1111 "Apple Development: Dev (TEAM1)"'
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.dry_run_commands(result.stdout)
        archive_cmd = next(cmd for cmd in commands if cmd[0] == "xcodebuild")
        self.assertIn("CODE_SIGNING_ALLOWED=YES", archive_cmd)
        self.assertIn("CODE_SIGN_IDENTITY=AAAA1111", archive_cmd)
        self.assertNotIn("OTHER_CODE_SIGN_FLAGS=--timestamp", archive_cmd)
        self.assertFalse(any(cmd[:3] == ["codesign", "--force", "--deep"] for cmd in commands))

    def test_falls_back_to_adhoc_with_warning_when_no_cert_or_ambiguous(self):
        for identities in [
            "",
            "\n".join([
                '  1) AAAA1111 "Apple Development: One"',
                '  2) BBBB2222 "Apple Development: Two"',
            ]),
            "\n".join([
                '  1) DDDD1111 "Developer ID Application: One"',
                '  2) DDDD2222 "Developer ID Application: Two"',
            ]),
        ]:
            with self.subTest(identities=identities):
                self.environment["CODEXBAR_TEST_IDENTITIES"] = identities
                result = self.invoke()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("ad-hoc", result.stderr)
                commands = self.dry_run_commands(result.stdout)
                archive_cmd = next(cmd for cmd in commands if cmd[0] == "xcodebuild")
                self.assertIn("CODE_SIGN_IDENTITY=-", archive_cmd)

    def test_explicit_override_precedence_cli_over_release_env_over_shared_env(self):
        self.environment["CODEXBAR_TEST_IDENTITIES"] = "\n".join([
            '  1) AAAA1111 "Apple Development: Dev (TEAM1)"',
            '  2) DDDD2222 "Developer ID Application: Org (TEAM2)"',
        ])
        self.environment["CODEXBAR_SIGNING_IDENTITY"] = "SHARED_ID"
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        archive_cmd = next(cmd for cmd in self.dry_run_commands(result.stdout) if cmd[0] == "xcodebuild")
        self.assertIn("CODE_SIGN_IDENTITY=SHARED_ID", archive_cmd)

        self.environment["CODEXBAR_RELEASE_SIGN_IDENTITY"] = "RELEASE_ID"
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        archive_cmd = next(cmd for cmd in self.dry_run_commands(result.stdout) if cmd[0] == "xcodebuild")
        self.assertIn("CODE_SIGN_IDENTITY=RELEASE_ID", archive_cmd)

        result = self.invoke("--sign-identity", "-")
        self.assertEqual(result.returncode, 0, result.stderr)
        archive_cmd = next(cmd for cmd in self.dry_run_commands(result.stdout) if cmd[0] == "xcodebuild")
        self.assertIn("CODE_SIGN_IDENTITY=-", archive_cmd)
        self.assertIn("ad-hoc", result.stderr)


if __name__ == "__main__":
    unittest.main()
