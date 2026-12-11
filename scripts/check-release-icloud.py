#!/usr/bin/env python3
"""Check the iCloud Drive capability in a signed macOS release."""
from pathlib import Path
import plistlib
import subprocess
import sys


def check(bundle, info, entitlements):
    container = "iCloud." + bundle
    if info.get("CFBundleIdentifier") != bundle:
        raise ValueError(f"expected release bundle {bundle}")
    documents = info.get("NSUbiquitousContainers", {}).get(container, {})
    if documents.get("NSUbiquitousContainerIsDocumentScopePublic") is not True:
        raise ValueError(f"{container} is missing from the app's public iCloud Documents containers")
    if entitlements.get("com.apple.developer.icloud-container-environment") != "Production":
        raise ValueError("the signed iCloud environment must be Production")
    for name, required in (("icloud-services", "CloudDocuments"),
                           ("icloud-container-identifiers", container),
                           ("ubiquity-container-identifiers", container)):
        granted = entitlements.get("com.apple.developer." + name)
        if not isinstance(granted, list) or required not in granted:
            raise ValueError(f"the signed {name} entitlement must include {required}")


if __name__ == "__main__":
    app, bundle = sys.argv[1:]
    contents = Path(app) / "Contents"
    if not (contents / "embedded.provisionprofile").is_file():
        sys.exit("The release app needs an embedded Developer ID provisioning profile")
    subprocess.run(["codesign", "--verify", "--strict", app], check=True)
    signed = subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", app])
    try:
        check(bundle, plistlib.loads((contents / "Info.plist").read_bytes()), plistlib.loads(signed))
    except ValueError as error:
        sys.exit(str(error))
    print(f"Verified production iCloud Drive for {bundle}")
