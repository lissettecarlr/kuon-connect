#!/usr/bin/env bash
set -euo pipefail
export PATH="$ANDROID_HOME/build-tools/35.0.0:$PATH"
key=$(mktemp -d)
trap 'rm -f "$key/key.p12" && rmdir "$key"' EXIT
apk="dist/KuonConnect-$1-android-arm64.apk"
if [[ "$GITHUB_REF_TYPE" == tag || "$GITHUB_REF" == refs/heads/main ]]; then
    printf '%s' "${ANDROID_KEYSTORE_BASE64:?}" | base64 -d > "$key/key.p12"
    : "${ANDROID_KEYSTORE_PASSWORD:?}"
else
    apk=${apk%.apk}-test.apk
    if [[ -n "${ANDROID_PREVIEW_KEYSTORE_BASE64:-}" && -n "${ANDROID_PREVIEW_KEYSTORE_PASSWORD:-}" ]]; then
        printf '%s' "$ANDROID_PREVIEW_KEYSTORE_BASE64" | base64 -d > "$key/key.p12"
        export ANDROID_KEYSTORE_PASSWORD="$ANDROID_PREVIEW_KEYSTORE_PASSWORD"
    else
        export ANDROID_KEYSTORE_PASSWORD="$(openssl rand -hex 24)"
        keytool -genkeypair -alias kuon -keyalg RSA -keysize 2048 -validity 30 -dname "CN=Kuon Test" \
          -keystore "$key/key.p12" -storetype PKCS12 -storepass:env ANDROID_KEYSTORE_PASSWORD
    fi
fi
apksigner sign --ks "$key/key.p12" --ks-key-alias kuon --ks-pass env:ANDROID_KEYSTORE_PASSWORD \
  --out "$apk" build/apk/aligned.apk
apksigner verify --verbose --print-certs "$apk" | tee build/apk/cert.txt
if [[ $apk != *-test.apk ]]; then
    grep -F 'certificate SHA-256 digest: e57ee289520cd09cb56b08a05ce0e0baa9ffb0c7c55260aa0699c33a83706bcf' build/apk/cert.txt
elif [[ -n "${ANDROID_PREVIEW_KEYSTORE_BASE64:-}" ]]; then
    grep -F 'certificate SHA-256 digest: 7d35d75684072fe49af40c7c8bc9c363f33fd219b98c5c07a0f7947b62947028' build/apk/cert.txt
fi
zipalign -c -P 16 4 "$apk"
