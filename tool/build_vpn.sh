#!/bin/bash
# Builds the VPN engine (vpn/) for the app. Usage: tool/build_vpn.sh [macos] [android]
# Windows builds it in .github/workflows/windows.yml. Needs Go, and the Android NDK for Android.
set -euo pipefail
cd "$(dirname "$0")/../vpn"
build() { go build -trimpath -ldflags "-s -w" -o "$1" .; }
for target in "${@:-macos}"; do
  case "$target" in
    macos)
      T=$(mktemp -d)
      export MACOSX_DEPLOYMENT_TARGET=12.0
      CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 build "$T/arm64"
      CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 build "$T/amd64"
      mkdir -p ../macos/vpn
      lipo -create -output ../macos/vpn/tvflow-vpn "$T/arm64" "$T/amd64"
      rm -r "$T"
      ls -la ../macos/vpn/tvflow-vpn ;;
    android)
      SDK=${ANDROID_HOME:-$(sed -n 's/^sdk.dir=//p' ../android/local.properties)}
      BIN=$(ls -d "$SDK"/ndk/*/toolchains/llvm/prebuilt/*/bin | tail -1)
      # Android only lets an app run programs that were installed as one of its libraries.
      for a in arm64-v8a:arm64:aarch64-linux-android24 armeabi-v7a:arm:armv7a-linux-androideabi24 x86_64:amd64:x86_64-linux-android24; do
        IFS=: read -r abi arch cc <<< "$a"
        mkdir -p "../android/app/src/main/jniLibs/$abi"
        CGO_ENABLED=1 GOOS=android GOARCH=$arch GOARM=7 CC="$BIN/$cc-clang" build "../android/app/src/main/jniLibs/$abi/libtvflowvpn.so"
      done
      ls -la ../android/app/src/main/jniLibs/*/libtvflowvpn.so ;;
    *) echo "Unknown target: $target"; exit 1 ;;
  esac
done
