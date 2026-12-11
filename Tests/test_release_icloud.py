import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).resolve().parents[1] / "scripts/check-release-icloud.py"
spec = importlib.util.spec_from_file_location("release_icloud", path)
release_icloud = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release_icloud)


class ReleaseICloudTests(unittest.TestCase):
    bundle = "com.zrr1999.weft"
    container = "iCloud." + bundle

    def setUp(self):
        self.info = {"CFBundleIdentifier": self.bundle, "NSUbiquitousContainers": {
            self.container: {"NSUbiquitousContainerIsDocumentScopePublic": True}
        }}
        self.entitlements = {
            "com.apple.developer.icloud-container-environment": "Production",
            "com.apple.developer.icloud-services": ["CloudDocuments"],
            "com.apple.developer.icloud-container-identifiers": [self.container],
            "com.apple.developer.ubiquity-container-identifiers": [self.container],
        }

    def test_production_documents(self):
        release_icloud.check(self.bundle, self.info, self.entitlements)

    def test_another_bundle_or_unpublished_container(self):
        for info in ({**self.info, "CFBundleIdentifier": "org.example.weft"},
                     {**self.info, "NSUbiquitousContainers": {}}):
            with self.subTest(info=info), self.assertRaises(ValueError):
                release_icloud.check(self.bundle, info, self.entitlements)

    def test_rejects_missing_or_incorrect_signed_entitlements(self):
        for key, wrong in (
            ("icloud-container-environment", "Development"),
            ("icloud-services", ["CloudKit"]),
            ("icloud-container-identifiers", ["iCloud.org.example"]),
            ("ubiquity-container-identifiers", []),
        ):
            key = "com.apple.developer." + key
            with self.subTest(key=key), self.assertRaises(ValueError):
                release_icloud.check(self.bundle, self.info, {**self.entitlements, key: wrong})
        with self.assertRaises(ValueError):
            release_icloud.check(self.bundle, self.info, {})


if __name__ == "__main__":
    unittest.main()
