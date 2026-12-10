#!/usr/bin/env python3
"""Read and compare APK evidence offline. This tool never uses ADB."""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path
from zipfile import ZipFile

PACKAGE = "com.salaodalu.salao_da_lu_mobile.qa"
FIXTURE_URL = b"https://lu-qa.invalid/api"
SHA256 = r"[0-9a-f]{64}"


def signed_identity(apk, aapt, apksigner):
    def output(*arguments):
        return subprocess.check_output(arguments, text=True, stderr=subprocess.PIPE)

    badging = output(aapt, "dump", "badging", str(apk))
    manifest = output(aapt, "dump", "xmltree", str(apk), "AndroidManifest.xml")
    cert = output(apksigner, "verify", "--verbose", "--print-certs", str(apk))
    name = re.search(r"^package: name='([^']+)' versionCode='([0-9]+)' versionName='([^']*)'", badging, re.M)
    signers = re.findall(r"^Signer #\d+ certificate SHA-256 digest:\s*([0-9a-fA-F]{64})$", cert, re.M)
    if name is None or len(signers) != 1:
        raise ValueError("Expected a parseable package and one verified signer.")
    with apk.open("rb") as handle:
        checksum = hashlib.file_digest(handle, "sha256").hexdigest()
    with ZipFile(apk) as archive:
        libraries = archive.namelist()
        abis = sorted({lib.split("/")[1] for lib in libraries if re.match(r"^lib/[^/]+/[^/]+\.so$", lib)})
        embedded_fixture = (
            "lib/arm64-v8a/libapp.so" in libraries and
            FIXTURE_URL in archive.read("lib/arm64-v8a/libapp.so")
        )
    flags = {
        field: bool(re.search(r"android:" + field + r"\([^)]*\)=\(type 0x12\)0x0$", manifest, re.M))
        for field in ("usesCleartextTraffic", "allowBackup")
    }
    return {
        "application_id": name[1], "version_code": int(name[2]), "version_name": name[3],
        "apk_sha256": checksum, "certificate_sha256": signers[0].lower(),
        "abis": abis, "debuggable": "application-debuggable" in badging,
        "internet_permission": "uses-permission: name='android.permission.INTERNET'" in badging,
        "manifest_cleartext_disabled": flags["usesCleartextTraffic"],
        "manifest_backup_disabled": flags["allowBackup"],
        "contains_non_live_qa_endpoint": embedded_fixture,
    }


def match_upgrade(candidate, installed):
    for item in (candidate, installed):
        if (item["application_id"] != PACKAGE or item["debuggable"] or
                not re.fullmatch(SHA256, item["certificate_sha256"])):
            return "REJECTED: package/signature policy accepts only verified non-debug Salão da Lu .qa APKs."
    if candidate["certificate_sha256"] != installed["certificate_sha256"]:
        return "REJECTED: different signing certificates; do not replace or uninstall the installed app."
    if candidate["version_code"] <= installed["version_code"]:
        return "REJECTED: candidate versionCode must exceed the installed versionCode."
    return "PASS: identity prerequisites only; no installation or data-retention test was performed."


def require_qa(packet, expected_cert):
    if (
        not re.fullmatch(SHA256, expected_cert) or
        packet["application_id"] != PACKAGE or
        packet["version_code"] != 2 or
        packet["certificate_sha256"] != expected_cert or
        packet["abis"] != ["arm64-v8a"] or packet["debuggable"] or
        not packet["internet_permission"] or
        not packet["manifest_cleartext_disabled"] or
        not packet["manifest_backup_disabled"] or
        not packet["contains_non_live_qa_endpoint"]
    ):
        raise ValueError("Candidate failed the ARM64 QA package, certificate, endpoint or manifest checks.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--aapt", required=True)
    parser.add_argument("--apksigner", required=True)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--expect-qa-cert")
    parser.add_argument("--installed-copy", type=Path)
    parser.add_argument("--prior-ci-copy", type=Path)
    parts = parser.parse_args()
    try:
        candidate = signed_identity(parts.apk, parts.aapt, parts.apksigner)
        if parts.expect_qa_cert:
            require_qa(candidate, parts.expect_qa_cert)
        if parts.installed_copy:
            installed = signed_identity(parts.installed_copy, parts.aapt, parts.apksigner)
            candidate["update_gate"] = match_upgrade(candidate, installed)
        else:
            candidate["update_gate"] = "NOT RUN: no independently verified installed APK copy."
        if parts.prior_ci_copy:
            prior = signed_identity(parts.prior_ci_copy, parts.aapt, parts.apksigner)
            candidate["previous_ci_artifact"] = {
                "apk_sha256": prior["apk_sha256"],
                "certificate_sha256": prior["certificate_sha256"],
                "version_code": prior["version_code"],
                "comparison_only": match_upgrade(candidate, prior),
                "is_installed_copy": False,
            }
        print(json.dumps(candidate, indent=2, sort_keys=True))
        return 2 if candidate["update_gate"].startswith("REJECTED") else 0
    except (OSError, ValueError, subprocess.CalledProcessError, KeyError):
        parser.exit(2, "APK inspection failed; nothing was installed.\n")


if __name__ == "__main__":
    raise SystemExit(main())
