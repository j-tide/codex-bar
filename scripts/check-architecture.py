"""Type-check each inward dependency boundary using the app's Swift settings."""
import json
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "codexBar"


def sources(directory):
    return sorted((APP / directory).rglob("*.swift"))


def main():
    settings = json.loads(subprocess.check_output([
        "xcodebuild", "-project", "codexBar.xcodeproj", "-scheme", "codexBar",
        "-configuration", "Debug", "-destination", "platform=macOS",
        "-showBuildSettings", "-json",
    ], cwd=ROOT))
    app = next(target["buildSettings"] for target in settings if target["target"] == "codexBar")
    compiler = [
        "xcrun", "swiftc", "-parse-as-library", "-sdk", app["SDKROOT"],
        "-target", f"{platform.machine()}-apple-macos{app['MACOSX_DEPLOYMENT_TARGET']}",
        "-swift-version", app["SWIFT_VERSION"].split(".")[0],
        "-default-isolation", app["SWIFT_DEFAULT_ACTOR_ISOLATION"],
        "-enable-bare-slash-regex", "-D", "DEBUG",
    ]
    models = sources("Models")
    imports = subprocess.check_output([*compiler, "-emit-imported-modules", *models], text=True)
    unexpected = set(imports.split()) - {"CryptoKit", "Foundation", "Synchronization"}
    if unexpected:
        raise SystemExit(f"Unexpected domain imports: {', '.join(sorted(unexpected))}")

    # A model referencing a store, view or localization singleton fails here.
    subprocess.run([*compiler, "-typecheck", *models], check=True)
    # Build the service layer without the app entry point or any panel implementation.
    subprocess.run([*compiler, "-typecheck", *models, *sources("Services"),
                    *sources("Support"), APP / "Localization.swift"], check=True)


if __name__ == "__main__":
    main()
