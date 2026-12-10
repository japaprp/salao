#!/usr/bin/env bash
set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true ||
      ${GITHUB_REF_NAME:-} != qa/lu-arm64-identity-20261210 ]]; then
  echo 'Build allowed only on the disposable ARM64 QA runner.' >&2
  exit 2
fi
umask 077
temp=$(mktemp -d "${RUNNER_TEMP:?}/lu-arm64-proof.XXXXXX")
mkdir -p "${RUNNER_TEMP}/lu-arm64-evidence"
manifest=android/app/src/main/AndroidManifest.xml
gradle=android/app/build.gradle.kts
apk=build/app/outputs/flutter-apk/app-release.apk
test ! -e android/key.properties
cp "$manifest" "$temp/AndroidManifest.xml"
cp "$gradle" "$temp/build.gradle.kts"
trap 'cp "$temp/AndroidManifest.xml" "$manifest"; cp "$temp/build.gradle.kts" "$gradle"; rm -f android/key.properties "$apk"; rm -rf -- "$temp"' EXIT

sed -i 's/applicationId = "com.salaodalu.salao_da_lu_mobile"/applicationId = "com.salaodalu.salao_da_lu_mobile.qa"/; /defaultConfig {$/a\        ndk { abiFilters.clear(); abiFilters.add("arm64-v8a") }' "$gradle"
sed -i 's/android:label="salao_da_lu_mobile"/android:label="Salão da Lu QA"/; /<application$/a\        android:allowBackup="false"\n        android:usesCleartextTraffic="false"' "$manifest"
test "$(grep -Fc 'applicationId = "com.salaodalu.salao_da_lu_mobile.qa"' "$gradle")" = 1
test "$(grep -Fc 'ndk { abiFilters.clear(); abiFilters.add("arm64-v8a") }' "$gradle")" = 1
test "$(grep -Fc 'android:usesCleartextTraffic="false"' "$manifest")" = 1
test "$(grep -Fc 'android:allowBackup="false"' "$manifest")" = 1
export LU_TEMP_KEY_PASS
LU_TEMP_KEY_PASS="$(openssl rand -hex 24)"
key="$temp/lu-qa.jks"
keytool -genkeypair -keystore "$key" -storetype JKS -storepass:env LU_TEMP_KEY_PASS \
  -keypass:env LU_TEMP_KEY_PASS -alias lu-qa -keyalg RSA -keysize 2048 -validity 7 \
  -dname "CN=Salao da Lu QA Run ${GITHUB_RUN_ID:?}, OU=Disposable QA"
keytool -exportcert -keystore "$key" -storepass:env LU_TEMP_KEY_PASS -alias lu-qa \
  -file "$temp/certificate.der"
expected_cert="$(sha256sum "$temp/certificate.der" | cut -d' ' -f1)"
printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=lu-qa\nkeyPassword=%s\n' \
  "$key" "$LU_TEMP_KEY_PASS" "$LU_TEMP_KEY_PASS" > android/key.properties
unset LU_TEMP_KEY_PASS

flutter build apk --release --no-pub --target-platform android-arm64 \
  --build-number=2 --dart-define=API_BASE_URL=https://lu-qa.invalid/api
build_tools="$(find "$ANDROID_HOME/build-tools" -type f -name apksigner | sort -V | tail -1 | xargs dirname)"
apkanalyzer="$ANDROID_HOME/cmdline-tools/latest/bin/apkanalyzer"
test -x "$build_tools/apksigner" && test -x "$build_tools/aapt" && test -x "$apkanalyzer"
evidence="$RUNNER_TEMP/lu-arm64-evidence/apk-identity.json"
baseline="$RUNNER_TEMP/lu-baseline/app-release.apk"
baseline_args=()
if [[ -f "$baseline" ]]; then
  printf '%s  %s\n' 45d7015189d6e401847f2940dc7d3214e262a65d823bb75c2ae21de13022dc49 \
    "$baseline" | sha256sum --check
  baseline_args=(--prior-ci-copy "$baseline")
fi
python3 ../ops/qa/lu-apk-identity.py --apk "$apk" \
  --aapt "$build_tools/aapt" --apksigner "$build_tools/apksigner" --apkanalyzer "$apkanalyzer" \
  --expect-qa-cert "$expected_cert" "${baseline_args[@]}" > "$evidence"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d.update(git_commit=sys.argv[2], github_run=sys.argv[3]); print(json.dumps(d, indent=2, sort_keys=True))' \
  "$evidence" "$GITHUB_SHA" "$GITHUB_RUN_ID" > "$temp/report"
mv "$temp/report" "$evidence"
cat "$evidence"
# EXIT removes the APK and private key. Only evidence is eligible for upload.
