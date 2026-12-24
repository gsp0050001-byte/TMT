# TMT CIO for Android

Flutter 3.35.7, Dart 3.9, Java 17 or 21, Android SDK 36, Android build tools 35.0.0, Gradle 8.12. Package `com.tmtcio.app`. Minimum Android 7.0 (API 24).

## Installation

On GitHub open Actions → TMT CIO Android → a successful run → Artifacts → TMT-CIO-debug. Sign in to download, extract the ZIP, and open app-debug.apk on Android using the device's normal installer. Follow your device policies. A debug build uses a development signing key. Different runners may generate different keys, so updates across builds may require uninstalling the previous debug app, which removes local data. A signed release is needed for production.

## Local development

Run from apps/android with Flutter on PATH and ANDROID_HOME set.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

The APK is under build/app/outputs/flutter-apk/. For an ARM64 phone add `--target-platform android-arm64`. A local Gradle property `prebuiltEngineOnly=true` omits Flutter's empty CMake project when no native C++ compilation is needed. Remove the property if adding native CMake code. The secondary web dashboard remains in the repository's public folder.

## Services and data boundaries

* Onboarding, display preferences, guest profile, and alert rules persist locally. Guest mode needs no credentials. Sample index prices, CIO values, option chains, OI and replay frames are illustrative. The displayed sample PCR divides put OI by call OI for 11 strikes, and shows a dash for zero call OI. CIO uses exactly 11 strikes centered at the nearest strike. Each side subtracts previous session OI from current OI. The unrounded score is 100 × (put change − call change) / max(abs(call change), abs(put change)), or zero if both are zero. The ring displays absolute magnitude divided by 200. Sample replay covers three illustrative March 2024 sessions with 76 five-minute frames per day. The date menu lists only available sessions. No sample reading should be used for trading.
* For Upstox open Settings → Upstox. Use a short-lived access token from your own authorized Upstox session. The token stays in memory. The client queries Upstox v2 option contracts and chains for three indices, falling back to spot LTP if option data is unavailable. It polls every 15 seconds. Verify prev_oi semantics, symbol entitlements and limits against your subscription before relying on the analytics. It does not place orders, perform OAuth exchange or retrieve historical candles. Live charts aggregate received snapshots only. Candles describe observed samples, not exchange OHLC bars. Timestamps mark receipt in IST. Disconnect in Settings to stop polling. Alert rules run locally and are one-shot until re-enabled. Personal rules do not run on a backend. Sample replay remains isolated.
* Apply supabase/migrations/001_profiles.sql to a dedicated Supabase project. Enable email authentication and the Google provider. Allow com.tmtcio.app://auth-callback in Supabase redirect settings for OAuth, recovery and email confirmation. Provide SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY as GitHub Actions variables. Locally pass --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_KEY=... to run or build. Use only a publishable key. Row policies scope profile writes to the signed-in user. No service role key belongs in a client build.
* Register com.tmtcio.app in Firebase. Supply google-services.json via the GOOGLE_SERVICES_BASE64 Actions secret or put it in android/app for local builds with --dart-define=FIREBASE=true. The Alerts switch requests notification permission and subscribes to the market_updates topic. Send notification messages from Firebase to reach background subscribers. This does not run personal alert rules in the background. The optional services require testing with configured projects.

## Release

Configure Actions secrets KEYSTORE_BASE64, KEY_ALIAS, KEY_PASSWORD and STORE_PASSWORD with your Android signing key. Use Run workflow on main with the release option. The workflow signs APK and AAB outputs and uploads TMT-CIO-release. Keep signing files and private credentials out of version control. Release builds have not been verified until a signed workflow succeeds.


## Visual QA

Run `flutter test test/capture.dart` from this directory after `flutter pub get`. Set SHOT_DIR to a writable directory to collect 393dp Flutter renders. The screenshots exclude device status bars and system dialogs. Layout tests run at 360, 393, 412 and 800 logical pixels. Use a physical Android device for TalkBack, native sign-in links, notification delivery, long sessions, connection recovery, cutouts and frame timing before distribution.

The Android preview supplies short privacy and terms notices for testing. Review these with the publisher before production use. Firebase general notifications, Supabase authentication and Upstox are optional external services. Without configuration the APK opens as a local guest with sample data. The browser dashboard is independent.
