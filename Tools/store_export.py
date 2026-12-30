#!/usr/bin/env python3
"""Verify and export both Store archives locally. Never upload or install."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

from config import ROOT, settings
from store_check import require


def export_options(archive, team):
    require(archive.suffix == ".xcarchive" and not archive.is_symlink(), "Select an Xcode archive.")
    props = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    require(team and props.get("Team") == team, "Select archives signed with the configured team.")
    return dict(method="app-store-connect", destination="export", teamID=team, signingStyle="automatic",
                manageAppVersionAndBuildNumber=False, uploadSymbols=False)


def explain_failure(log):
    # Report only known categories. Xcode can include personal IDs and team
    # names even in messages about an entirely local export.
    if "only readable by the root user" in log.lower():
        return ("The Mac installer contains files that ordinary users cannot read. "
                "Run Xcode with a 022 file creation mask inside a private directory, "
                "then verify the exported package before retrying.")
    if "your session has expired" in log.lower():
        return ("The Apple Account session in Xcode expired. Sign in again under "
                "Xcode Settings → Apple Accounts before replacing any certificates.")
    if "failed to load credentials" in log.lower() and (
            "-25308" in log or "interaction is not allowed" in log.lower()):
        return ("Xcode could not read its saved Apple sign-in. Unlock the Mac and check "
                "the existing team in Xcode Settings before retrying.")
    if "does not have a program membership that is eligible" in log.lower():
        return ("Apple confirmed the selected team lacks eligible program membership. "
                "Use an enrolled team for App Store distribution.")
    reasons = []
    errors = [line.lower() for line in log.splitlines() if "error:" in line.lower()]
    if any("does not have permission to create" in line and "provisioning profiles" in line
           for line in errors):
        reasons.append("Apple denied profile creation. Check team membership and account permissions.")
    if any("no signing certificate" in line and "mac installer distribution" in line for line in errors):
        reasons.append("Missing Mac Installer Distribution certificate.")
    if any("no signing certificate" in line and "mac installer distribution" not in line for line in errors):
        reasons.append("Missing app distribution signing identity.")
    profiles = sum("no profiles for" in line for line in errors)
    if profiles:
        reasons.append("Missing Store profile for one target." if profiles == 1
                       else f"Missing Store profiles for {profiles} targets.")
    if any("no account" in line for line in errors):
        reasons.append("Check the team under Xcode Settings → Accounts.")
    if any("agreement" in line for line in errors):
        reasons.append("Have the account holder review Apple's agreement status.")
    return " ".join(reasons) or "Review signing and export details in Xcode Organizer."


def export_failure(output):
    # Automatic signing may only surface a missing certificate on stdout.
    # Consult this invocation's Xcode failure category without copying its log.
    root = Path(tempfile.gettempdir()).resolve()
    for path in re.findall(r'"(/[^"\n]+\.xcdistributionlogs)"', output):
        directory = Path(path)
        if directory.is_symlink() or directory.parent.resolve() != root:
            continue
        critical = directory / "IDEDistribution.critical.log"
        if not critical.is_file() or critical.is_symlink():
            continue
        try:
            with critical.open("rb") as stream:
                if b"your session has expired" in stream.read(524288).lower():
                    return explain_failure("Your session has expired")
        except OSError:
            continue
    return explain_failure(output)


def export(archive, options, work, platform, *, allow_provisioning=False):
    require(options.get("destination") == "export" and options.get("uploadSymbols") is False,
            "This tool only supports local exports.")
    config = work / (platform + ".plist")
    config.write_bytes(plistlib.dumps(options))
    output = work / platform
    command = ["xcodebuild", "-exportArchive", "-archivePath", str(archive),
               "-exportOptionsPlist", str(config), "-exportPath", str(output)]
    if allow_provisioning:
        command.append("-allowProvisioningUpdates")
    # Xcode carries the process mask into the signed installer. A private
    # shell mask can make CodeResources and the profile root-readable only.
    # Keep the parent temporary directory private and set only the child mask.
    result = subprocess.run(command, umask=0o022,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    if result.returncode:
        print(f"HOLD {platform} · {export_failure(result.stdout)}", flush=True)
        return None
    return output


def single(paths, description):
    matches = list(paths)
    require(len(matches) == 1 and not matches[0].is_symlink(), f"Expected exactly one {description}.")
    return matches[0]


def check_installer(report, team):
    # Called only after pkgutil verifies the signature and exits successfully.
    # Some macOS versions label a Store installer from Apple's WWDR chain
    # "(Development)". Require the Store installer leaf for our team even then.
    # The apps inside must independently pass the distribution profile checks.
    trusted = re.search(r"(?mi)^\s*Status: signed by a certificate trusted by (macOS|Mac OS X)\s*$", report)
    apple_issued = (
        re.search(r"(?m)^\s*Status: signed by a developer certificate issued by Apple \(Development\)\s*$", report)
        and re.search(r"(?m)^\s*2\. Apple Worldwide Developer Relations Certification Authority\s*$", report)
        and re.search(r"(?m)^\s*3\. Apple Root CA\s*$", report)
    )
    installer = re.search(r"(?m)^\s*1\. (?:3rd Party Mac Developer Installer|Mac Installer Distribution): .+ \("
                          + re.escape(team) + r"\)\s*$", report)
    require((trusted or apple_issued) and installer,
            "Expected a trusted Mac App Store installer for this team.")


def check_installed_permissions(app):
    """Check readability as an ordinary customer, even when the builder owns the files."""
    for path in (app, *app.rglob("*")):
        if path.is_symlink():
            continue
        mode = path.stat().st_mode
        required = 0o005 if path.is_dir() or mode & 0o100 else 0o004
        require(mode & required == required,
                "Mac installer contains resources a standard user cannot read or execute. "
                "Rebuild and export with a standard file creation mask inside a private directory.")


def unpack(pkg, ipa, work, team):
    report = subprocess.check_output(["pkgutil", "--check-signature", pkg], text=True,
                                     env={**os.environ, "LC_ALL": "C"}, stderr=subprocess.STDOUT)
    check_installer(report, team)
    mac, phone = work / "Expanded", work / "Unzipped"
    # Accept only our Xcode exports. Neither path runs the installer or starts an app.
    subprocess.run(["pkgutil", "--expand-full", pkg, mac], check=True, capture_output=True, umask=0o022)
    installed = single(mac.rglob("Horizon.app"), "Mac app")
    check_installed_permissions(installed)
    subprocess.run(["ditto", "-x", "-k", ipa, phone], check=True, capture_output=True)
    return installed, single((phone / "Payload").glob("*.app"), "iPhone app")


def package_sums(packages):
    sums = []
    for target in packages:
        with target.open("rb") as source:
            digest = hashlib.sha256()
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
        sums.append(f"{digest.hexdigest()}  {target.name}\n")
    return "".join(sorted(sums))


def previous_apps(folder, work, team):
    """Check a retained pair before comparing its signed identities with the new export."""
    pkg, ipa, checksum = (folder / f for f in ("Horizon.pkg", "Horizon.ipa", "SHA256SUMS"))
    require(not folder.is_symlink() and all(p.is_file() and not p.is_symlink() for p in (pkg, ipa, checksum)),
            "Use the complete previous local export without symbolic links.")
    require(checksum.stat().st_size <= 512 and checksum.read_bytes() == package_sums([pkg, ipa]).encode("ascii"),
            "Previous packages differ from their release checksums.")
    target = work / "Previous"
    target.mkdir(mode=0o700)
    return unpack(pkg, ipa, target, team)


def retain_release(output, archives, pkg, ipa):
    """Preserve only the checked packages and their symbols before publishing the folder."""
    packages = []
    for package, suffix in ((pkg, ".pkg"), (ipa, ".ipa")):
        target = output / ("Horizon" + suffix)
        shutil.move(package, target)
        packages.append(target)
    (output / "SHA256SUMS").write_text(package_sums(packages), encoding="ascii")
    # Do not carry export logs, provisioning files or unrelated symbols into
    # the deliverable. A later Xcode clean should not erase the crash symbols.
    for archive, platform in zip(archives, ("Mac", "Companion"), strict=True):
        names = ["Horizon.app.dSYM"]
        if platform == "Companion":
            names.append("HorizonHealth.appex.dSYM")
        for name in names:
            source = archive / "dSYMs" / name
            require(source.is_dir() and not source.parent.is_symlink() and not source.is_symlink()
                    and all(not child.is_symlink() for child in source.rglob("*")),
                    "Expected local crash symbols without links.")
            shutil.copytree(source, output / "Symbols" / platform / name, symlinks=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mac", type=Path)
    parser.add_argument("phone", type=Path)
    parser.add_argument("--allow-provisioning-updates", action="store_true",
                        help="Allow Xcode to contact Apple for automatic signing and profile updates.")
    baseline = parser.add_mutually_exclusive_group()
    baseline.add_argument("--upgrade-from", nargs=2, type=Path, metavar=("MAC", "PHONE"),
                          help="Compare final signed apps to the previous signed Mac and phone.")
    baseline.add_argument("--upgrade-from-release", type=Path, metavar="FOLDER",
                          help="Compare to a previous local export containing both packages and SHA256SUMS.")
    args = parser.parse_args()
    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    archives = (args.mac.absolute(), args.phone.absolute())
    team = settings().get("HORIZON_TEAM")
    options = [export_options(path, team) for path in archives]
    check = [sys.executable, str(ROOT / "Tools/store_check.py")]
    previous = ["--upgrade-from", *args.upgrade_from] if args.upgrade_from else []
    # Development signatures are expected before Xcode re-signs the products.
    subprocess.run(check + list(archives), check=True)
    releases = ROOT / "Releases"
    releases.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=releases) as folder:
        work = Path(folder)
        if args.upgrade_from_release:
            previous = ["--upgrade-from", *previous_apps(args.upgrade_from_release, work, team)]
        signing = {"allow_provisioning": True} if args.allow_provisioning_updates else {}
        mac, phone = [export(path, option, work, platform, **signing)
                      for path, option, platform in zip(archives, options, ("Mac", "Companion"), strict=True)]
        if mac is None or phone is None:
            return 1
        pkg = single(mac.glob("*.pkg"), "installer")
        ipa = single(phone.glob("*.ipa"), "mobile package")
        apps = unpack(pkg, ipa, work, team)
        subprocess.run(check + [*apps, "--symbols-from", *archives, "--distribution", *previous], check=True)
        # Never overwrite an earlier export or retain a partially checked pair.
        verified = work / "Verified"
        verified.mkdir(mode=0o700)
        retain_release(verified, archives, pkg, ipa)
        output = releases / ("Store-" + work.name)
        require(not output.exists(), "Choose a new export destination.")
        verified.rename(output)
        print(f"Verified local packages in Releases/{output.name}. Nothing uploaded.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (KeyError, ValueError, OSError, plistlib.InvalidFileException, subprocess.CalledProcessError) as exc:
        raise SystemExit("Store export stopped. " + (str(exc) if type(exc) is ValueError else type(exc).__name__))
