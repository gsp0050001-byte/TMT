#!/usr/bin/env bash
# Run after flutter pub get. Extra arguments may supply a local defines file.
set -euo pipefail
cd "$(dirname "$0")"
tools="${ANDROID_HOME:?Set ANDROID_HOME}/build-tools/35.0.0"
for tool in apksigner aapt zipalign; do
  [[ -x "$tools/$tool" ]] || { echo "Missing $tools/$tool" >&2; exit 1; }
done
flutter build apk --debug --no-pub --target-platform android-arm64 "$@"
cd build/app/outputs/flutter-apk
apk=app-debug.apk
test -s "$apk"
"$tools/apksigner" verify --verbose "$apk"
"$tools/zipalign" -c -P 16 4 "$apk"
"$tools/aapt" dump badging "$apk" > badging.txt
grep -F "package: name='com.tmtcio.app'" badging.txt
grep -F 'application-debuggable' badging.txt
unzip -Z1 "$apk" > files.txt
grep -Fx 'lib/arm64-v8a/libflutter.so' files.txt
grep -Fx 'assets/flutter_assets/kernel_blob.bin' files.txt
sha256sum "$apk" > "$apk.sha256"
sha256sum -c "$apk.sha256"
