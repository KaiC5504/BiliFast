#!/usr/bin/env python3
"""Build on a Mac over SSH (the `mac` host in ~/.ssh/config) and run the result on an iPhone or a simulator.

    python scripts/mac.py phone [--pad] [--build N] # build HEAD, install on the iPhone (or iPad) over Wi-Fi
    python scripts/mac.py build                     # the same build, neither signed nor installed
    python scripts/mac.py sim [--pad] [--wait 8] [--name shot] [--dark] [--glass]
                                                    # build HEAD for the simulator, launch it, screenshot
    python scripts/mac.py stop                      # shut the simulators down
    python scripts/mac.py drive Measure/testDrags [--env VIDEOS=BV1bXsh6vE1m --env MODES=portrait]
                                                    # run a tools/phone_drive UI test on the iPhone

`phone` and `build` are the same in every project, for Feresa, which runs `phone` after a merge. They end with 0, with 75
when the iPhone or the Mac is not there now (the next `phone` then installs what this one built), or with another code
for a fault, and the last line says the build on the iPhone or what to do.

Everything runs headless: nothing opens on the Mac's screen. HEAD's files go to the Mac's own repo,
never through GitHub, so uncommitted changes are left out. Each script goes through the Mac's
own `~/.mac-dev/bin/mac-run`, which every project shares: it sets up that Mac's tools and signing values
(`~/.mac-dev/env.sh`), refuses `sim` where ~/.mac-dev/NO_SIMULATOR is and any build on battery below 30%,
and keeps the Mac awake for the run. Only BiliFast's own steps are here.

The phone build is development-signed, release mode, with DEV_INSTALL so its profile doesn't count as a
sideload; it replaces the TestFlight install and keeps its login and data. The simulator build is debug
with FAKE_ACCOUNT and MUTE: no account traffic and no sound from the Mac's speakers.

Everything signing needs stays on the Mac, outside the repo: the shared values in `~/.mac-dev/signing/signing.env`,
the app's development profile in `~/.mac-dev/bilifast/profiles/`. The signing keychain is off the search list, so
the app is built unsigned and signed afterwards with that keychain named.

`drive` builds tools/phone_drive (XcodeGen, a UI-test bundle with no app of its own) and runs one of its tests on the
iPhone, which drives the official app (or ours) with exact touches; its runner has its own development profile in
`~/.mac-dev/bilifast/drive-profiles/`. The phone must be unlocked and left alone for the run. Each `--env K=V` reaches
the test as DRIVE_K. The run's result bundle is deleted afterwards: only the printed `drive:` lines are kept.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "build" / "mac-shots"
BUNDLE_ID = "com.kaichuan.bilifast"
# Feresa installs this app after a merge that changes: lib, ios, assets, packages, pubspec.yaml, pubspec.lock, scripts/mac.py
# The project's folder in the Mac's ~/.mac-dev.
PROJECT = "bilifast"
REMOTE = f"mac:.mac-dev/{PROJECT}/BiliFast.git"
# What tells Feresa that the iPhone or the Mac is not there now, and that it may try again later.
NOT_NOW = 75
# What the Mac's `mac-install put` ends with when it keeps no app built from these files.
NOT_BUILT = 10
# What `ssh` ends with when it has no connection, or loses it.
NO_SSH = 255
SIMULATORS = {
    "phone": ("BiliFast iPhone", "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"),
    "pad": ("BiliFast iPad", "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M5-12GB"),
}

PREPARE = r"""
set -euo pipefail
export PATH="$TOOLS/flutter-3.47.7/bin:$PATH"
HERE=~/.mac-dev/bilifast
LOGS=$HERE/logs
mkdir -p "$LOGS"
mac-source "$HERE/BiliFast" "$commit"
cd "$HERE/BiliFast"
# Every phone build's number makes a new ~125 MB folder here that nothing reuses; keep the last three builds'.
{ ls -dt .dart_tool/flutter_build/*/ 2>/dev/null || true; } | tail -n +7 | while read -r old; do rm -rf "$old"; done
"""

BUILD = r"""
# A build number from the clock (yymmddHHMM), so the phone shows which install it runs; a release's own number when
# the phone is given that release (--build).
build={build}
if ! nice -n 10 flutter build ios --release --no-codesign --build-number="$build" --dart-define=DEV_INSTALL=true \
    > "$LOGS/build.log" 2>&1; then
  # pipefail would end the script here, silently, when nothing matches.
  grep -iE "error" "$LOGS/build.log" | head -20 || true
  echo "build failed: $LOGS/build.log on the Mac"
  exit 1
fi
echo "built"
"""

PHONE = r"""
app=build/ios/iphoneos/Runner.app
profile=$(ls "$HERE"/profiles/*.mobileprovision | head -1)
cp "$profile" "$app/embedded.mobileprovision"
security cms -D -i "$profile" > build/profile.plist
plutil -extract Entitlements xml1 -o build/entitlements.plist build/profile.plist
rm build/profile.plist
# Xcode signed these builds without the profile's wildcard keychain-access-groups; keeping it out keeps the app's
# keychain group (and the login stored in it) as before.
plutil -remove keychain-access-groups build/entitlements.plist
sign() { mac-sign "$@" >> "$LOGS/sign.log" 2>&1; }
: > "$LOGS/sign.log"
for item in "$app"/Frameworks/*; do
  sign "$item" || { tail -5 "$LOGS/sign.log"; exit 1; }
done
sign --entitlements build/entitlements.plist "$app" || { tail -5 "$LOGS/sign.log"; exit 1; }
codesign --verify --strict "$app" >> "$LOGS/sign.log" 2>&1 || { tail -5 "$LOGS/sign.log"; exit 1; }
echo "signed"
"""

SIM = r"""
name="{name}"; type="{type}"
# simctl boots the device without Simulator.app, so nothing shows on the Mac's screen or in its Dock; a window or Dock
# icon that appears anyway is closed again, unless the app was already open before this run.
gui_before=$(pgrep -x Simulator || true)
udid=$(xcrun simctl list devices available | sed -nE "s/^ *$name \(([0-9A-F-]+)\).*/\1/p" | head -1)
if [ -z "$udid" ]; then
  runtime=$(xcrun simctl list runtimes | sed -nE 's/^iOS .* - (com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+)$/\1/p' | tail -1)
  udid=$(xcrun simctl create "$name" "$type" "$runtime")
fi
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl status_bar "$udid" override --time 9:41 --batteryLevel 100 --batteryState charged \
  --cellularBars 4 --wifiBars 3 > /dev/null 2>&1 || true
if ! nice -n 10 flutter build ios --simulator --debug --dart-define=FAKE_ACCOUNT=true --dart-define=MUTE=true \
    --dart-define=DEV_INSTALL=true --dart-define=DARK={dark} --dart-define=GLASS_BAR={glass} > "$LOGS/build.log" 2>&1; then
  grep -iE "error" "$LOGS/build.log" | head -20 || true
  echo "build failed: $LOGS/build.log on the Mac"
  exit 1
fi
echo "built"
xcrun simctl terminate "$udid" {bundle} > /dev/null 2>&1 || true
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app
xcrun simctl launch "$udid" {bundle} > /dev/null
sleep {wait}
mkdir -p "$HERE/shots"
xcrun simctl io "$udid" screenshot "$HERE/shots/{shot}.png" > /dev/null 2>&1
# Muted already (MUTE), but nothing is left running that could make a sound.
xcrun simctl terminate "$udid" {bundle} > /dev/null 2>&1 || true
if [ -z "$gui_before" ] && pgrep -x Simulator > /dev/null; then
  killall Simulator > /dev/null 2>&1 || true
  echo "warning: Simulator.app opened on the Mac's screen during the run; closed it"
fi
echo "ran on $name"
"""

DRIVE = r"""
shopt -s nullglob
WORK=$HERE/drive
mkdir -p "$WORK"
rm -rf "$WORK/DriveTests"
cp -R tools/phone_drive/project.yml tools/phone_drive/DriveTests "$WORK/"
cd "$WORK"
~/.mac-dev/tools/xcodegen-2.46.0/bin/xcodegen generate --quiet > /dev/null
rm -rf dd/Build/Products
nice -n 10 xcodebuild build-for-testing -project PhoneDrive.xcodeproj -scheme PhoneDrive -destination generic/platform=iOS \
  -derivedDataPath dd CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= > build.log 2>&1 \
  || { grep -E " error:" build.log | head; echo "build failed: $WORK/build.log on the Mac"; exit 1; }
runner=dd/Build/Products/Debug-iphoneos/PhoneDrive-Runner.app
profile=$(ls "$HERE"/drive-profiles/*.mobileprovision | head -1)
rm -rf "$runner"/PlugIns/*.dSYM
# Xcode names the runner <test bundle>.xctrunner; the profile is for the plain id.
plutil -replace CFBundleIdentifier -string com.kaichuan.phonedrive "$runner/Info.plist"
cp "$profile" "$runner/embedded.mobileprovision"
security cms -D -i "$profile" > profile.plist
plutil -extract Entitlements xml1 -o entitlements.plist profile.plist
rm profile.plist
sign() { mac-sign "$@" >> sign.log 2>&1; }
: > sign.log
for item in "$runner"/PlugIns/*.xctest/Frameworks/* "$runner"/PlugIns/*.xctest "$runner"/Frameworks/*; do
  sign "$item" || { tail -5 sign.log; exit 1; }
done
sign --entitlements entitlements.plist "$runner" || { tail -5 sign.log; exit 1; }
codesign --verify --strict --deep "$runner" >> sign.log 2>&1 || { tail -5 sign.log; exit 1; }
echo "signed"
xctestrun=$(ls dd/Build/Products/*.xctestrun | head -1)
sed -i "" "s/com.kaichuan.phonedrive.tests.xctrunner/com.kaichuan.phonedrive/" "$xctestrun"
rm -rf runs out
{env}
if timeout 2400 xcodebuild test-without-building -xctestrun "$xctestrun" -destination "id=$PHONE_UDID" \
    -only-testing:"PhoneDrive/{test}" -resultBundlePath runs/last.xcresult > test.log 2>&1; then
  result="passed"
else
  result="failed"
fi
grep -E "drive:" test.log || true
grep -E " error:|Restarting after" test.log | head -5 || true
# The result bundle can hold screenshots of the phone; nothing of it is kept.
rm -rf runs
echo "test $result"
"""

STOP = r"""
xcrun simctl shutdown all
echo "simulators shut down"
"""


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()


def sources() -> tuple[str, str]:
    """The tree to build, and what to call it."""
    if git("status", "--porcelain", "--untracked-files=no"):
        print("note: uncommitted changes are not in this build", file=sys.stderr)
    return git("rev-parse", "HEAD^{tree}"), git("rev-parse", "--short", "HEAD")


def send(tree: str, label: str) -> str:
    """Sends the files as one commit with no history, which is all a build needs, and answers the commit."""
    commit = git("commit-tree", tree, "-m", f"build of {label}")
    push = ["git", "push", "-q", REMOTE, f"{commit}:refs/builds/{commit}"]
    if subprocess.run(push, cwd=ROOT).returncode:
        # Ends here when the Mac is away. One that dropped the connection and is back gets it once more.
        on_mac("true", "plain")
        if subprocess.run(push, cwd=ROOT).returncode:
            sys.exit(1)
    return commit


def source(tree: str, label: str) -> str:
    return f"commit={send(tree, label)}\n"


def run_on_mac(script: str, kind: str = "build") -> int:
    # `plain` never waits for another run: it touches nothing the runs share.
    turn = [] if kind == "plain" else [PROJECT]
    # A Mac that falls asleep would otherwise hold the run up for hours.
    command = ["ssh", "-o", "BatchMode=yes", "-o", "ServerAliveInterval=15", "mac", "~/.mac-dev/bin/mac-run", kind, *turn]
    # Bytes, not text: on Windows a text pipe sends \r\n, and bash then reads `set -e\r`.
    code = subprocess.run(command, input=script.encode()).returncode
    if code == NO_SSH:
        print("the Mac cannot be reached: is it on and awake?", flush=True)
        return NOT_NOW
    return code


def on_mac(script: str, kind: str = "build") -> None:
    code = run_on_mac(script, kind)
    if code:
        sys.exit(code)


def main() -> None:
    # --help holds Chinese, which Windows' cp1252 can't encode when the output is captured.
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("build")
    phone = commands.add_parser("phone")
    phone.add_argument("--pad", action="store_true", help="onto the iPad (the Mac's PAD_UDID) instead of the iPhone")
    phone.add_argument("--build", type=int, metavar="N", help="a release's build number, in place of the clock's")
    sim = commands.add_parser("sim")
    sim.add_argument("--pad", action="store_true", help="the iPad simulator instead of the iPhone's")
    sim.add_argument("--wait", type=int, default=8, help="seconds between launch and the screenshot")
    sim.add_argument("--name", default="launch", help="the screenshot's file name, without .png")
    sim.add_argument("--dark", action="store_true", help="深色模式 for the run, as the PC's --dark")
    sim.add_argument("--glass", action="store_true", help="液态玻璃底栏 for the run, as the PC's --glass")
    commands.add_parser("stop")
    drive = commands.add_parser("drive")
    drive.add_argument("test", help="Class/testMethod in tools/phone_drive, e.g. Measure/testDrags")
    drive.add_argument("--env", action="append", default=[], metavar="K=V", help="reaches the test as DRIVE_K")
    args = parser.parse_args()

    if args.command == "stop":
        # Not "sim": the Mac refuses that on a low battery, when a simulator should go most of all.
        on_mac(STOP, "plain")
        return
    if args.command == "sim":
        # Asked before HEAD is pushed, so a Mac that runs no simulator turns it down at once.
        on_mac("true", "sim")
    tree, label = sources()
    clock = "$(date +%y%m%d%H%M)"
    if args.command == "phone":
        key = f"{tree}-{args.build or 'clock'}"
        install = f"export DEVICE={'iPad' if args.pad else 'iPhone'}\nmac-install put {PROJECT} {key}\n"
        # What an earlier run built from the same files and could not install.
        code = run_on_mac(install)
        if code != NOT_BUILT:
            sys.exit(code)
        build = BUILD.replace("{build}", str(args.build or clock))
        keep = f'mac-install keep {PROJECT} {key} "$app"\n'
        on_mac(source(tree, label) + PREPARE + build + PHONE + keep + install)
        return
    if args.command == "build":
        on_mac(source(tree, label) + PREPARE + BUILD.replace("{build}", clock))
        return
    if args.command == "drive":
        exports = []
        for pair in args.env:
            key, _, value = pair.partition("=")
            if not key.isidentifier() or not all(c.isalnum() or c in ",._:-/" for c in value):
                parser.error(f"--env {pair!r}: K=V with a plain name and value")
            # xcodebuild hands TEST_RUNNER_-prefixed variables to the test, without the prefix.
            exports.append(f"export TEST_RUNNER_DRIVE_{key}={value}")
        if not all(c.isalnum() or c in "/_" for c in args.test):
            parser.error("test: Class/testMethod")
        on_mac(source(tree, label) + PREPARE + DRIVE.replace("{env}", "\n".join(exports)).replace("{test}", args.test))
        return
    name, device_type = SIMULATORS["pad" if args.pad else "phone"]
    on_mac(source(tree, label) + PREPARE + SIM.format(
        name=name, type=device_type, bundle=BUNDLE_ID, wait=args.wait, shot=args.name, dark=str(args.dark).lower(),
        glass=str(args.glass).lower()
    ), "sim")
    SHOTS.mkdir(parents=True, exist_ok=True)
    target = SHOTS / f"{args.name}.png"
    subprocess.run(["scp", "-q", "-o", "BatchMode=yes", f"mac:.mac-dev/bilifast/shots/{args.name}.png", str(target)],
                   check=True)
    print(target)


if __name__ == "__main__":
    main()
