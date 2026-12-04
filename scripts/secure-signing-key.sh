#!/usr/bin/env bash
# Move the "EdgePad Dev" signing identity out of the login keychain (which is unlocked
# whenever you're logged in, so any program could sign with it) into its own keychain
# that locks after 10 minutes idle and on sleep. Signing while it's locked brings up a
# macOS password dialog. Installed copies trust this exact certificate for updates, so the
# certificate itself is moved, not replaced.
#
# Run once, yourself (it asks for a new password, and macOS asks you to allow the export):
#   scripts/secure-signing-key.sh
# Keep the password: it unlocks the keychain and the backup file this writes.
set -euo pipefail
NAME="EdgePad Dev"
LOGIN="$HOME/Library/Keychains/login.keychain-db"
KC="$HOME/Library/Keychains/edgepad-signing.keychain-db"
BACKUP_DIR="$HOME/Library/Application Support/EdgePad Signing"
cd "$(dirname "$0")/.."

[ -t 0 ] || { echo "run this in a terminal: it asks for a password" >&2; exit 2; }
if [ -e "$KC" ]; then echo "$KC already exists; nothing to do." >&2; exit 0; fi
sha1="$(security find-identity -v -p codesigning "$LOGIN" | awk -v n="\"$NAME\"" 'index($0, n) {print $2; exit}')"
[ -n "$sha1" ] || { echo "no \"$NAME\" identity in the login keychain" >&2; exit 1; }

read -rs -p "New password for the signing keychain: " P12_PASS; echo
read -rs -p "Again: " again; echo
[ "$P12_PASS" = "$again" ] && [ ${#P12_PASS} -ge 8 ] || { echo "passwords differ or are under 8 characters" >&2; exit 1; }
export P12_PASS

umask 077
WORK="$(mktemp -d)"; trap '/bin/rm -rf "$WORK"' EXIT; trap 'exit 130' INT TERM HUP

echo "Exporting \"$NAME\" (macOS asks you to allow it)…"
swift scripts/export-identity.swift "$sha1" "$WORK/id.p12"

security create-keychain -p "$P12_PASS" "$KC"
security set-keychain-settings -l -u -t 600 "$KC"           # lock on sleep and after 10 min idle
security import "$WORK/id.p12" -k "$KC" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$P12_PASS" "$KC" >/dev/null
# Keep the current search list and add the new keychain to it.
list=()
while IFS= read -r k; do k="${k#"${k%%[![:space:]]*}"}"; list+=("${k//\"/}"); done < <(security list-keychains -d user)
security list-keychains -d user -s "${list[@]}" "$KC"

# Prove it signs, with the same certificate, before touching the login keychain.
command cp /usr/bin/true "$WORK/probe"
/usr/bin/codesign -f -s "$NAME" --keychain "$KC" "$WORK/probe"
/usr/bin/codesign -d -r- "$WORK/probe" 2>&1 | grep -qi "certificate leaf = H\"$sha1\"" \
  || { echo "test signature doesn't match the certificate; the login keychain was left as it was" >&2; exit 1; }

mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
command cp "$WORK/id.p12" "$BACKUP_DIR/edgepad-dev.p12"; chmod 600 "$BACKUP_DIR/edgepad-dev.p12"

security delete-identity -Z "$sha1" "$LOGIN"
security lock-keychain "$KC"
echo "Done. \"$NAME\" now lives in $KC (locks after 10 minutes and on sleep)."
echo "Backup, encrypted with the same password: $BACKUP_DIR/edgepad-dev.p12"
echo "Copy that backup somewhere safe (e.g. your password manager); without it no update can ever be signed again."
