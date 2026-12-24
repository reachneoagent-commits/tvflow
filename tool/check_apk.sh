#!/bin/bash
# Run before publishing an Android release: tool/check_apk.sh <new.apk> [previous.apk]
# Installed copies on Android TV, Fire TV and phones can only update themselves to a package with the
# same signing key and a higher build number. Stops when that is not so.
set -euo pipefail
KEY=63c6d3bcb8b68e75458dec00a8e3e09b222d57afa99cada505ced2cdec4cc7db # public fingerprint of the release key
cd "$(dirname "$0")/.."
SDK=${ANDROID_HOME:-$(sed -n 's/^sdk.dir=//p' android/local.properties)}
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
info() { "$BT/aapt" dump badging "$1" | sed -n "s/^package: name='\([^']*\)' versionCode='\([^']*\)' versionName='\([^']*\)'.*/\1 \2 \3/p"; }
signer() { "$BT/apksigner" verify --print-certs "$1" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p'; }
read -r id code name <<< "$(info "$1")"
[ "$(signer "$1")" = "$KEY" ] || { echo "STOP: not signed with the TVflow release key. Installed copies could not update."; exit 1; }
[ "$id" = com.tvflow.app ] || { echo "STOP: unexpected app id $id"; exit 1; }
files=$(unzip -l "$1") # not piped: grep -q ends early, which pipefail counts as a failure
for abi in arm64-v8a armeabi-v7a x86_64; do
  grep -q "lib/$abi/libtvflowvpn.so" <<< "$files" || { echo "STOP: no VPN engine for $abi. Run tool/build_vpn.sh android."; exit 1; }
done
if [ $# -gt 1 ]; then
  read -r _ old oldname <<< "$(info "$2")"
  [ "$(signer "$2")" = "$KEY" ] || { echo "STOP: the previous version was signed with another key."; exit 1; }
  [ "$code" -gt "$old" ] || { echo "STOP: build number $code is not higher than $old ($oldname)."; exit 1; }
  echo "OK: $oldname ($old) can update itself to $name ($code)."
else
  echo "OK: $name ($code), signed with the release key."
fi
