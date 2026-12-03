import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(sys.platform == "darwin", "Requires macOS app signing tools")
class RestartLocalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture_directory = tempfile.TemporaryDirectory()
        cls.fixture = Path(cls.fixture_directory.name) / "codexAppBar.app"
        contents = cls.fixture / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        (contents / "Resources").mkdir()
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "test.codexbar.local-launch",
            "CFBundleExecutable": "codexAppBar",
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1",
        }))
        (contents / "Resources/codexbar-session-status-hook.py").write_text("# fixture hook\n")
        (contents / "Resources/other-resource.txt").write_text("signed resource\n")
        subprocess.run(
            ["/usr/bin/clang", "-x", "c", "-", "-o", str(contents / "MacOS/codexAppBar")],
            input="int main(void) { return 0; }\n", text=True, capture_output=True, check=True,
        )
        subprocess.run(
            ["/usr/bin/codesign", "--sign", "-", str(cls.fixture)],
            capture_output=True, check=True,
        )

    @classmethod
    def tearDownClass(cls):
        cls.fixture_directory.cleanup()

    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.root = Path(self.temporary_directory.name) / "repo with spaces"
        (self.root / "scripts").mkdir(parents=True)
        self.script = self.root / "scripts/restart-local.sh"
        shutil.copy2(REPOSITORY_ROOT / "scripts/restart-local.sh", self.script)
        self.derived = Path(self.temporary_directory.name) / "temporary build"
        self.source_app = self.derived / "Build/Products/Debug/codexAppBar.app"
        self.source_app.parent.mkdir(parents=True)
        shutil.copytree(self.fixture, self.source_app)
        self.trace = Path(self.temporary_directory.name) / "commands.jsonl"
        bin_path = Path(self.temporary_directory.name) / "bin"
        bin_path.mkdir()
        # Keep real filesystem copying and code-signature validation. Only replace
        # external build/UI/process operations so tests cannot stop or launch apps.
        for name in ["xcodebuild", "open", "pkill", "pgrep", "sleep"]:
            command = bin_path / name
            command.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "from pathlib import Path\n"
                "with open(os.environ['CODEXBAR_TEST_TRACE'], 'a') as trace:\n"
                "    trace.write(json.dumps([Path(sys.argv[0]).name, *sys.argv[1:]]) + '\\n')\n"
                "if os.environ.get('CODEXBAR_TEST_FAIL_COMMAND') == Path(sys.argv[0]).name:\n"
                "    sys.exit(9)\n"
            )
            command.chmod(0o755)
        self.environment = os.environ.copy()
        self.environment["PATH"] = str(bin_path) + os.pathsep + self.environment["PATH"]
        self.environment["CODEXBAR_TEST_TRACE"] = str(self.trace)
        self.environment.pop("CODEXBAR_SIGNING_IDENTITY", None)
        security = bin_path / "security"
        security.write_text("#!/bin/sh\nprintf '%s\\n' \"$CODEXBAR_TEST_IDENTITIES\"\n")
        security.chmod(0o755)
        self.environment["CODEXBAR_TEST_IDENTITIES"] = ""

    def invoke(self, *arguments):
        return subprocess.run(
            ["/bin/bash", str(self.script), *arguments],
            cwd=self.temporary_directory.name, env=self.environment,
            capture_output=True, text=True, timeout=10,
        )

    def commands(self):
        return [json.loads(line) for line in self.trace.read_text().splitlines()] if self.trace.exists() else []

    def assert_no_process_or_launch_operations(self):
        self.assertFalse(any(command[0] in {"pkill", "open"} for command in self.commands()))

    def test_default_build_output_stays_in_repository(self):
        result = self.invoke("--build-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        build, = [command for command in self.commands() if command[0] == "xcodebuild"]
        derived = Path(build[build.index("-derivedDataPath") + 1])
        self.assertEqual(derived, self.root / "DerivedData")
        self.assertIn("CODE_SIGN_IDENTITY=-", build)
        self.assert_no_process_or_launch_operations()
        self.assertFalse((self.root / "build/local-run").exists())

    def test_local_signing_identity_is_stable_and_can_be_selected(self):
        self.environment["CODEXBAR_TEST_IDENTITIES"] = '  1) AABBCCDD "Apple Development: Local Developer"'
        result = self.invoke("--build-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("CODE_SIGN_IDENTITY=AABBCCDD", self.commands()[-1])
        self.environment["CODEXBAR_SIGNING_IDENTITY"] = "Explicit Developer"
        result = self.invoke("--build-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("CODE_SIGN_IDENTITY=Explicit Developer", self.commands()[-1])

    def test_temporary_build_can_be_deleted_after_launch_without_losing_resources(self):
        result = self.invoke("--run-only", "--derived-data", str(self.derived))
        self.assertEqual(result.returncode, 0, result.stderr)
        launch, = [command for command in self.commands() if command[0] == "open"]
        launched_app = Path(launch[-1])
        self.assertTrue(launched_app.is_relative_to(self.root / "build/local-run"), launch)
        shutil.rmtree(self.derived)
        self.assertEqual(
            (launched_app / "Contents/Resources/codexbar-session-status-hook.py").read_bytes(),
            (self.fixture / "Contents/Resources/codexbar-session-status-hook.py").read_bytes(),
        )
        subprocess.run(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(launched_app)],
            capture_output=True, check=True,
        )

    def test_each_launch_keeps_the_previous_runtime_copy_intact(self):
        for _ in range(2):
            result = self.invoke("--run-only", "--skip-kill", "--derived-data", str(self.derived))
            self.assertEqual(result.returncode, 0, result.stderr)
        launched = [Path(command[-1]) for command in self.commands() if command[0] == "open"]
        self.assertEqual(len(set(launched)), 2)
        for app in launched:
            self.assertTrue((app / "Contents/Resources/codexbar-session-status-hook.py").is_file())
        self.assertFalse(any(command[0] == "pkill" for command in self.commands()))

    def test_normal_restart_stops_both_app_and_old_notification_helper_before_launch(self):
        result = self.invoke("--run-only", "--derived-data", str(self.derived))
        self.assertEqual(result.returncode, 0, result.stderr)
        lifecycle = [command for command in self.commands() if command[0] in {"pkill", "open"}]
        self.assertEqual(lifecycle[:2], [["pkill", "-x", "codexAppBar"], ["pkill", "-x", "CodexAppBarNotifier"]])
        self.assertEqual(lifecycle[2][0], "open")

    def test_failed_build_preserves_running_app(self):
        self.environment["CODEXBAR_TEST_FAIL_COMMAND"] = "xcodebuild"
        result = self.invoke("--derived-data", str(self.derived))
        self.assertEqual(result.returncode, 9, result.stderr)
        self.assert_no_process_or_launch_operations()
        self.assertFalse((self.root / "build/local-run").exists())

    def test_unavailable_runtime_directory_preserves_running_app(self):
        (self.root / "build").mkdir()
        (self.root / "build/local-run").write_text("not a directory\n")
        result = self.invoke("--run-only", "--derived-data", str(self.derived))
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assert_no_process_or_launch_operations()

    def test_missing_required_files_preserves_running_app(self):
        for relative in ["Contents/Info.plist", "Contents/MacOS/codexAppBar", "Contents/Resources/codexbar-session-status-hook.py"]:
            with self.subTest(file=relative):
                shutil.rmtree(self.source_app)
                shutil.copytree(self.fixture, self.source_app)
                (self.source_app / relative).unlink()
                result = self.invoke("--run-only", "--derived-data", str(self.derived))
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("rebuild", result.stderr.lower())
                self.assert_no_process_or_launch_operations()

    def test_corrupted_signed_resource_preserves_running_app(self):
        (self.source_app / "Contents/Resources/other-resource.txt").write_text("corrupted\n")
        result = self.invoke("--run-only", "--derived-data", str(self.derived))
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("rebuild", result.stderr.lower())
        self.assert_no_process_or_launch_operations()

    def test_relative_derived_data_resolves_from_repository(self):
        relative = Path("custom build")
        destination = self.root / relative / "Build/Products/Debug/codexAppBar.app"
        destination.parent.mkdir(parents=True)
        shutil.copytree(self.fixture, destination)
        result = self.invoke("--run-only", "--derived-data", str(relative))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(any(command[0] == "open" for command in self.commands()))


if __name__ == "__main__":
    unittest.main()
