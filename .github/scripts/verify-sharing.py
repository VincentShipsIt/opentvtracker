"""Check the actual exported app before TestFlight validation and upload."""

import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path


def verify(info, entitlements):
    expected = {
        "application-identifier": "C76R5DRH64.dev.opentvtracker.app",
        "com.apple.developer.icloud-container-environment": "Production",
        "com.apple.developer.icloud-container-identifiers": ["iCloud.dev.opentvtracker.app"],
        "com.apple.developer.icloud-services": ["CloudKit"],
        "aps-environment": "production",
    }
    for key, value in expected.items():
        if entitlements.get(key) != value:
            raise ValueError(f"Missing or incorrect distribution entitlement {key}")
    if info.get("CKSharingSupported") is not True:
        raise ValueError("CKSharingSupported must be enabled")
    if "_opentv-pair._tcp" not in info.get("NSBonjourServices", []):
        raise ValueError("Missing nearby pairing Bonjour service")
    if not info.get("NSLocalNetworkUsageDescription", "").strip():
        raise ValueError("Missing local network permission description")
    if "remote-notification" not in info.get("UIBackgroundModes", []):
        raise ValueError("Missing remote notification background mode")


def check_ipa(ipa):
    with tempfile.TemporaryDirectory() as directory:
        subprocess.run(["ditto", "-x", "-k", ipa, directory], check=True)
        app, = (Path(directory) / "Payload").glob("*.app")
        subprocess.run(["codesign", "--verify", "--strict", app], check=True)
        signed = subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", app])
        verify(plistlib.loads((app / "Info.plist").read_bytes()), plistlib.loads(signed))
        print("Verified exported CloudKit Production, push and nearby pairing settings.")


if __name__ == "__main__":
    check_ipa(sys.argv[1])
