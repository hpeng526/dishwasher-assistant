#!/usr/bin/env bash
# Sign only after compilation. Gradle and Flutter never need the release key.
set +x
set -euo pipefail
umask 077

: "${ANDROID_KEYSTORE_BASE64:?Missing ANDROID_KEYSTORE_BASE64}"
: "${ANDROID_KEYSTORE_PASSWORD:?Missing ANDROID_KEYSTORE_PASSWORD}"
: "${ANDROID_KEY_ALIAS:?Missing ANDROID_KEY_ALIAS}"
: "${ANDROID_KEY_PASSWORD:?Missing ANDROID_KEY_PASSWORD}"
: "${ANDROID_HOME:?Missing ANDROID_HOME}"

input=build/app/outputs/flutter-apk/app-release.apk
tools=$(find -L "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/dishwasher.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | tr -d '[:space:]' | base64 --decode > "$work/release.jks"
unset ANDROID_KEYSTORE_BASE64

"$tools/zipalign" -f -P 16 4 "$input" "$work/aligned.apk"
"$tools/apksigner" sign --ks "$work/release.jks" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$work/app-release.apk" "$work/aligned.apk"
unset ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_PASSWORD ANDROID_KEY_ALIAS
"$tools/zipalign" -c -P 16 4 "$work/app-release.apk"
certs=$("$tools/apksigner" verify --print-certs "$work/app-release.apk")
digest=$(printf '%s\n' "$certs" | awk '/^Signer #[0-9]+ certificate SHA-256 digest:/ {print $NF}')
[[ "$digest" =~ ^[a-f0-9]{64}$ ]] || { echo 'Expected one verified Android signer.' >&2; exit 1; }
echo "Android signing certificate SHA-256: $digest"
mkdir -p build/signed
mv "$work/app-release.apk" build/signed/app-release.apk
