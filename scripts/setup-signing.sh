#!/bin/bash
set -euo pipefail

# Creates a persistent local self-signed Code Signing certificate ("Glint Local Dev")
# in your login keychain so macOS Screen Recording permission stays valid across rebuilds.
NAME="Glint Local Dev"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
    printf 'Certificate "%s" already exists.\n' "$NAME"
    exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/cert.cfg" <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[ dn ]
CN = Glint Local Dev

[ v3_codesign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -config "$tmp/cert.cfg" 2>/dev/null
openssl pkcs12 -export -legacy -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/cert.p12" -passout pass:glint 2>/dev/null

security import "$tmp/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
    -P glint -T /usr/bin/codesign
security add-trusted-cert -p codeSign -k "$HOME/Library/Keychains/login.keychain-db" "$tmp/cert.pem"

printf 'Created "%s". Now run ./scripts/build.sh once; after granting Screen Recording once, future rebuilds will keep permission.\n' "$NAME"
