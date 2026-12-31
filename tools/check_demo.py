"""Exercise save, source shutdown, relaunch, and playback on a fresh iPhone simulator."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit
import uuid

ROOT = Path(__file__).resolve().parents[1]
APP_ID = "org.example.offline-recording-companion"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def run(*args, env=None):
    subprocess.run(args, env=env, cwd=ROOT, check=True)


def create_simulator():
    runtimes = json.loads(output("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"]
    ios = [r for r in runtimes if r["isAvailable"] and r["name"].startswith("iOS ")
           and int(r["version"].split(".")[0]) >= 17]
    if not ios:
        raise SystemExit("Install an iOS 17 or newer simulator runtime in Xcode.")
    runtime = max(ios, key=lambda r: tuple(int(n) for n in r["version"].split(".")))
    device = next(d for d in runtime["supportedDeviceTypes"] if d["name"].startswith("iPhone"))
    udid = output("xcrun", "simctl", "create", "RecordingDemo-" + uuid.uuid4().hex[:8],
                  device["identifier"], runtime["identifier"])
    print(f"Created a fresh {device['name']} simulator on {runtime['name']}.", flush=True)
    return udid


def check_archive(udid):
    container = Path(output("xcrun", "simctl", "get_app_container", udid, APP_ID, "data"))
    archive = container / "Library/Application Support/FieldRecordings/greenhouse-rounds"
    fixture = ROOT / "Fixture"
    expected = json.loads((fixture / "clip.json").read_bytes())
    manifest = (archive / "clip.json").read_bytes()
    if json.loads(manifest)["clip"] != expected:
        raise RuntimeError("Archived text or identity differs from source.")
    audio = (archive / "recording.wav").read_bytes()
    if audio != (fixture / "recording.wav").read_bytes():
        raise RuntimeError("Archived WAV differs from the source.")
    return hashlib.sha256(audio).hexdigest(), hashlib.sha256(manifest).hexdigest()


def check_case(base, case, result, env):
    run(*base, "-resultBundlePath", str(result),
        "-only-testing:WalkthroughTests/ArchiveWalkthrough/" + case, "test-without-building", env=env)
    summary = json.loads(output("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(result)))
    if (summary["passedTests"], summary["failedTests"], summary["skippedTests"]) != (1, 0, 0):
        raise RuntimeError(f"{case}: expected one pass, zero failures, zero skips.")
    print(f"Passed {case} (zero skips).", flush=True)


def walkthrough(udid, temporary, results):
    base = ["xcodebuild", "-quiet", "-project", "RecordingCompanion.xcodeproj", "-scheme", "RecordingCompanion",
            "-destination", "platform=iOS Simulator,id=" + udid, "-parallel-testing-enabled", "NO",
            "-derivedDataPath", str(temporary / "Build")]
    run("xcrun", "simctl", "boot", udid)
    run(*base, "build-for-testing")
    run("xcrun", "simctl", "bootstatus", udid, "-b")
    source = subprocess.Popen([sys.executable, "-B", str(ROOT / "Fixture/serve.py"), "--port", "0"],
                              stdout=subprocess.PIPE, text=True)
    try:
        port = urlsplit(source.stdout.readline().strip()).port
        if not port:
            raise RuntimeError("The synthetic source failed to start.")
        env = dict(os.environ, TEST_RUNNER_COMPANION_FIXTURE_PORT=str(port))
        check_case(base, "testSaveFromSource", results / "save.xcresult", env)
        before = check_archive(udid)
    finally:
        source.terminate()
        source.wait(timeout=10)
        source.stdout.close()
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=2):
            raise RuntimeError("The sample source is still reachable.")
    except ConnectionRefusedError:
        print("Source stopped; its loopback port refused a new connection.", flush=True)
    check_case(base, "testPlayAfterOfflineRelaunch", results / "offline.xcresult", env)
    if before != check_archive(udid):
        raise RuntimeError("The archive changed during offline replay.")
    print("Offline playback completed. WAV matched the fixture byte for byte; audio and metadata survived relaunch.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", type=Path, help="Keep both XCTest result bundles in a new directory")
    options = parser.parse_args()
    if sys.platform != "darwin":
        parser.exit(2, "Run on macOS with Xcode and an installed iPhone simulator runtime.\n")
    with tempfile.TemporaryDirectory(prefix="recording-walkthrough-") as work:
        temporary = Path(work)
        results = options.results.resolve() if options.results else temporary / "Results"
        results.mkdir(parents=True, exist_ok=False)
        udid = create_simulator()
        try:
            walkthrough(udid, temporary, results)
        finally:
            subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True)
            run("xcrun", "simctl", "delete", udid)


if __name__ == "__main__":
    main()
