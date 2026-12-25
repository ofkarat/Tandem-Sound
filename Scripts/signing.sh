#!/bin/bash
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
# Tandem Sound's own code signing certificate, in a keychain of its own next to the repository (../Signing).
#
#   signing.sh identity                 prints "<SHA-1 of the certificate>" and creates everything on the first run
#   signing.sh sign <path> <identifier> signs
#
# Nothing here asks for the Mac's password, touches the login keychain or changes the keychain search list.
# The key never goes into git: ../Signing is outside the repository.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGNING="$(cd "$ROOT/.." && pwd)/Signing"
KEYCHAIN="$SIGNING/Tandem Sound.keychain-db"
PASSWORD_FILE="$SIGNING/keychain-password.txt"
NAME="Tandem Sound Signing"

create() {
  mkdir -p "$SIGNING"; chmod 700 "$SIGNING"
  local tmp; tmp="$(mktemp -d)"
  ( umask 077
    openssl rand -hex 24 > "$PASSWORD_FILE"
    cat > "$tmp/cert.conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
O = Tandem Sound
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
    /usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 -config "$tmp/cert.conf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$NAME" -out "$tmp/id.p12" -passout "file:$PASSWORD_FILE" )
  local pw; pw="$(cat "$PASSWORD_FILE")"
  security create-keychain -p "$pw" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"            # no auto-lock timeout
  security unlock-keychain -p "$pw" "$KEYCHAIN"
  security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$pw" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$KEYCHAIN" >/dev/null 2>&1
  cp "$tmp/cert.pem" "$SIGNING/certificate.pem"
  rm -rf "$tmp"
}

identity() {
  [ -f "$KEYCHAIN" ] || create
  security unlock-keychain -p "$(cat "$PASSWORD_FILE")" "$KEYCHAIN"
  security find-identity -p codesigning "$KEYCHAIN" | awk -v n="\"$NAME\"" 'index($0, n) {print $2; exit}'
}

case "${1:-}" in
  identity) identity ;;
  sign)
    HASH="$(identity)"
    [ -n "$HASH" ] || { echo "no signing identity" >&2; exit 1; }
    codesign --force --timestamp=none --keychain "$KEYCHAIN" --sign "$HASH" --identifier "$3" "$2" ;;
  *) echo "usage: signing.sh identity | sign <path> <identifier>" >&2; exit 2 ;;
esac
