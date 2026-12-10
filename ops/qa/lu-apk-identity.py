#!/usr/bin/env python3
"""Read and compare APK evidence offline. This tool never uses ADB."""
import argparse
import base64
import hashlib
import json
import re
import subprocess
from pathlib import Path
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile

PACKAGE = "com.salaodalu.salao_da_lu_mobile.qa"
FIXTURE_URL = b"https://lu-qa.invalid/api"
SHA256 = r"[0-9a-f]{64}"


def is_arm64_elf(data):
    return data[:6] == bytes.fromhex("7f454c460201") and int.from_bytes(data[18:20], "little") == 183


def signed_identity(apk, aapt, apksigner, apkanalyzer):
    def output(*arguments):
        return subprocess.check_output(arguments, text=True, stderr=subprocess.PIPE)

    badging = output(aapt, "dump", "badging", str(apk))
    manifest = ElementTree.fromstring(output(apkanalyzer, "manifest", "print", str(apk)))
    application = manifest.find("application")
    if application is None:
        raise ValueError("Manifest has no application element.")
    namespace = "{http://schemas.android.com/apk/res/android}"
    cert = output(apksigner, "verify", "--verbose", "--print-certs-pem", str(apk))
    app_id = manifest.get("package", "")
    version_code = manifest.get(namespace + "versionCode", "")
    version_name = manifest.get(namespace + "versionName", "")
    if not re.fullmatch(r"[A-Za-z0-9_.]+", app_id) or not re.fullmatch(r"(?:[0-9]+|0x[0-9a-fA-F]+)", version_code):
        raise ValueError("Android SDK XML did not report a package and numeric version code.")
    version_code_number = int(version_code, 16) if version_code.startswith("0x") else int(version_code)
    count = re.search(r"^\s*Number of signers:\s*([0-9]+)\s*$", cert, re.M)
    certificates = re.findall(
        r"-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----", cert, re.S,
    )
    signers = {
        hashlib.sha256(base64.b64decode("".join(value.split()), validate=True)).hexdigest()
        for value in certificates
    }
    if count is None or count.group(1) != "1" or len(signers) != 1 or not re.fullmatch(SHA256, next(iter(signers))):
        raise ValueError(f"Expected one verified signer; certificate entries normalized: {len(signers)}.")
    sdk = manifest.find("uses-sdk")
    if sdk is None:
        raise ValueError("Android SDK XML does not identify the minimum/target SDK.")
    with apk.open("rb") as handle:
        checksum = hashlib.file_digest(handle, "sha256").hexdigest()
    with ZipFile(apk) as archive:
        libraries = archive.namelist()
        abis = sorted({lib.split("/")[1] for lib in libraries if re.match(r"^lib/[^/]+/[^/]+\.so$", lib)})
        lib = archive.read("lib/arm64-v8a/libapp.so") if "lib/arm64-v8a/libapp.so" in libraries else b""
        core_lib = "lib/arm64-v8a/libflutter.so"
        with archive.open(core_lib) as engine:
            engine_header = engine.read(20)
        flutter_arm64 = is_arm64_elf(lib) and is_arm64_elf(engine_header)
        embedded_fixture = FIXTURE_URL in lib or FIXTURE_URL.decode().encode("utf-16le") in lib
    return {
        "application_id": app_id, "version_code": version_code_number, "version_name": version_name,
        "apk_sha256": checksum, "certificate_sha256": next(iter(signers)),
        "abis": abis,
        "flutter_engine_and_app_are_arm64_elf": flutter_arm64,
        "debuggable": "application-debuggable" in badging or application.get(namespace + "debuggable") == "true",
        "min_sdk": sdk.get(namespace + "minSdkVersion"),
        "target_sdk": sdk.get(namespace + "targetSdkVersion"),
        "internet_permission": "uses-permission: name='android.permission.INTERNET'" in badging,
        "manifest_cleartext_disabled": application.get(namespace + "usesCleartextTraffic") == "false",
        "manifest_backup_disabled": application.get(namespace + "allowBackup") == "false",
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
    checks = {
        "expected_certificate_format": bool(re.fullmatch(SHA256, expected_cert)),
        "application_id": packet["application_id"] == PACKAGE,
        "version_code": packet["version_code"] == 2,
        "certificate_sha256": packet["certificate_sha256"] == expected_cert,
        "abis": packet["abis"] == ["arm64-v8a"],
        "arm64_elf": packet["flutter_engine_and_app_are_arm64_elf"],
        "not_debuggable": not packet["debuggable"],
        "internet_permission": packet["internet_permission"],
        "cleartext_disabled": packet["manifest_cleartext_disabled"],
        "backup_disabled": packet["manifest_backup_disabled"],
        "qa_endpoint_embedded": packet["contains_non_live_qa_endpoint"],
    }
    failed = [key for key, value in checks.items() if not value]
    if failed:
        raise ValueError("Candidate did not pass checks: " + ", ".join(failed))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--aapt", required=True)
    parser.add_argument("--apksigner", required=True)
    parser.add_argument("--apkanalyzer", required=True)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--expect-qa-cert")
    parser.add_argument("--installed-copy", type=Path)
    parser.add_argument("--prior-ci-copy", type=Path)
    parts = parser.parse_args()
    try:
        candidate = signed_identity(parts.apk, parts.aapt, parts.apksigner, parts.apkanalyzer)
        if parts.expect_qa_cert:
            require_qa(candidate, parts.expect_qa_cert)
        if parts.installed_copy:
            installed = signed_identity(parts.installed_copy, parts.aapt, parts.apksigner, parts.apkanalyzer)
            candidate["update_gate"] = match_upgrade(candidate, installed)
        else:
            candidate["update_gate"] = "NOT RUN: no independently verified installed APK copy."
        if parts.prior_ci_copy:
            prior = signed_identity(parts.prior_ci_copy, parts.aapt, parts.apksigner, parts.apkanalyzer)
            candidate["previous_ci_artifact"] = {
                "apk_sha256": prior["apk_sha256"],
                "certificate_sha256": prior["certificate_sha256"],
                "version_code": prior["version_code"],
                "comparison_only": match_upgrade(candidate, prior),
                "is_installed_copy": False,
            }
        print(json.dumps(candidate, indent=2, sort_keys=True))
        return 2 if candidate["update_gate"].startswith("REJECTED") else 0
    except subprocess.CalledProcessError as error:
        parser.exit(2, f"{Path(error.cmd[0]).name} returned {error.returncode}; nothing was installed.\n")
    except (OSError, ValueError, KeyError, ElementTree.ParseError, AttributeError, BadZipFile) as error:
        parser.exit(2, f"APK inspection failed ({type(error).__name__}): {error}; nothing was installed.\n")


if __name__ == "__main__":
    raise SystemExit(main())
