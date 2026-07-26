#!/usr/bin/env bash
# Creates a stable self-signed code-signing identity in a DEDICATED keychain
# whose password we control, so macOS TCC permissions (Accessibility, Screen
# Recording, Microphone) persist across rebuilds AND codesign never shows a
# keychain-unlock prompt (the login keychain locks and prompts; this one won't).
set -e

NAME="Companion Signing"
KC_NAME="companion-signing.keychain"
KC_PASS="companion"
KC_PATH="$HOME/Library/Keychains/${KC_NAME}-db"

# Create the dedicated keychain if missing.
if [ ! -f "$KC_PATH" ]; then
    security create-keychain -p "$KC_PASS" "$KC_NAME"
fi
# Never auto-lock, and unlock now.
security set-keychain-settings "$KC_NAME"
security unlock-keychain -p "$KC_PASS" "$KC_NAME"

# Ensure it's in the user search list (alongside login).
EXISTING=$(security list-keychains -d user | sed -e 's/"//g' -e 's/^[[:space:]]*//')
if ! echo "$EXISTING" | grep -q "$KC_NAME"; then
    security list-keychains -d user -s $EXISTING "$KC_PATH"
fi

if security find-identity -p codesigning "$KC_PATH" 2>/dev/null | grep -q "$NAME"; then
    echo "✓ Signing identity ready: $NAME"
    exit 0
fi

echo "▸ Creating self-signed code-signing certificate: $NAME"
TMP="$(mktemp -d)"
cat > "$TMP/cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $NAME
[v3]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -x509 -days 3650 \
    -out "$TMP/cert.pem" -config "$TMP/cfg" -extensions v3 >/dev/null 2>&1
# -legacy: macOS `security` can't read OpenSSL 3's default PKCS12 MAC.
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/cert.p12" -passout pass:companion -name "$NAME" >/dev/null 2>&1

security import "$TMP/cert.p12" -k "$KC_PATH" -P companion -A -T /usr/bin/codesign >/dev/null 2>&1
# We own this keychain's password, so we can set the partition list
# non-interactively — this is what stops codesign from prompting.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KC_PATH" >/dev/null 2>&1 || true

rm -rf "$TMP"

if security find-identity -p codesigning "$KC_PATH" 2>/dev/null | grep -q "$NAME"; then
    echo "✓ Created signing identity: $NAME"
else
    echo "⚠ Could not create signing identity; builds will fall back to ad-hoc."
    exit 1
fi
