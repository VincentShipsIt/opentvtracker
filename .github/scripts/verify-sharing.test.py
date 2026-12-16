import plistlib
import runpy
import unittest
from pathlib import Path

root = Path(__file__).resolve().parents[2]
verify = runpy.run_path(str(root / ".github/scripts/verify-sharing.py"))["verify"]


class SharingReleaseTests(unittest.TestCase):
    def setUp(self):
        self.info = plistlib.loads((root / "Config/Info.plist").read_bytes())
        self.signed = plistlib.loads((root / "Config/OpenTVTracker.entitlements").read_bytes())
        self.signed.update({
            "application-identifier": "C76R5DRH64.dev.opentvtracker.app",
            "aps-environment": "production",
            "com.apple.developer.icloud-container-environment": "Production",
        })

    def test_release_settings(self):
        verify(self.info, self.signed)

    def test_missing_capabilities(self):
        for key in ("CKSharingSupported", "NSBonjourServices", "NSLocalNetworkUsageDescription", "UIBackgroundModes"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                verify({k: v for k, v in self.info.items() if k != key}, self.signed)

    def test_wrong_distribution_settings(self):
        for key, value in {
            "application-identifier": "wrong.app",
            "com.apple.developer.icloud-container-environment": "Development",
            "com.apple.developer.icloud-container-identifiers": ["iCloud.other"],
            "com.apple.developer.icloud-services": [],
            "aps-environment": "development",
        }.items():
            with self.subTest(key=key), self.assertRaises(ValueError):
                verify(self.info, {**self.signed, key: value})


if __name__ == "__main__":
    unittest.main()
