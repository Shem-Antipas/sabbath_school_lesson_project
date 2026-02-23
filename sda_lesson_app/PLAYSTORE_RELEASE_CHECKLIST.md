# Play Store Release Checklist

## 1) Versioning
- Update `version` in `pubspec.yaml` (`x.y.z+buildNumber`).
- Keep `buildNumber` increasing on every upload.

## 2) Signing (required for Play Store)
1. Generate upload keystore:
   ```bash
   keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Place keystore at `sda_lesson_app/upload-keystore.jks`.
3. Create `sda_lesson_app/android/key.properties` from `sda_lesson_app/android/key.properties.example`.
4. Fill real values in `key.properties`.

## 3) Release Build Validation
```bash
cd sda_lesson_app
flutter clean
flutter pub get
flutter analyze
flutter build appbundle --release --obfuscate --split-debug-info=build/debug-info
```

## 4) Size & Stability Checks
- Confirm app starts on a physical Android device.
- Open key flows: Lessons, Reader, Bible modal, Hymns audio, Notifications.
- Verify no missing assets and no red error screen in release mode.

## 5) Upload
- Upload `build/app/outputs/bundle/release/app-release.aab` to Play Console.
- Keep `build/debug-info` archive for symbolized crash reports.

