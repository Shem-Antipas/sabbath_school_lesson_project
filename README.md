# Advent Study Hub

Advent Study Hub is a Flutter-based Sabbath School study app with offline-first reading, Bible integration, EGW reading, devotionals, hymnals, mission quarterlies, reader highlights, reminders, and a small proxy service for backend extensions.

This repository contains:

- `sda_lesson_app/`: the main Flutter mobile application
- `sda-proxy/`: a lightweight Node/Cloudflare Worker proxy for AI/search/backend extensions

## Core Features

- Adult Sabbath School lessons
- Alive in Jesus resources
- Youth and children lessons
- Mission quarterlies
- EGW book library
- Devotional library
- Built-in Bible reader with multiple translations
- Hymnal support
- Daily lesson reminders
- Weekly Sabbath reminder
- Offline lesson/devotional/EGW reading
- Text highlighting with account sync
- Theme-aware reading experience

## Project Structure

### Flutter app

Main application folder:

```text
sda_lesson_app/
```

Important subfolders:

```text
sda_lesson_app/lib/
  models/         Data models
  providers/      Riverpod state + data providers
  screens/        UI screens
  services/       APIs, notifications, sync, TTS, mission parsing
  theme/          Shared theme tokens and app theme
  utils/          Parsers, search helpers, update logic
  widgets/        Shared UI components and loaders
```

### Proxy service

Backend extension folder:

```text
sda-proxy/
```

Current use cases:

- future study assistant endpoint
- embeddings/RAG expansion
- secure server-side key handling

## Tech Stack

### App

- Flutter
- Riverpod
- Hive
- SharedPreferences
- Firebase Auth
- Firebase Storage
- Flutter Local Notifications
- Syncfusion PDF
- Cached network image
- Connectivity Plus

### Backend

- Node.js
- Hono
- Wrangler / Cloudflare Worker runtime

## Data Sources

The app pulls study content from multiple sources, including:

- Adventech Sabbath School APIs
- Adventech resource endpoints
- EGW content endpoints
- bundled offline Bible datasets
- bundled hymn datasets

## Offline-First Design

Several parts of the app are designed to remain useful without an internet connection.

### Cached resources

- downloaded EGW books
- downloaded devotional books
- downloaded lesson days/weeks
- highlight data
- Bible data from bundled assets

### Current offline behavior

- Highlights are stored locally first, then synced to cloud when possible.
- Lesson reader can open locally cached day JSON files.
- EGW and devotional downloads are stored in Hive for offline reuse.
- Bible reading works from bundled assets.

## Highlights

Highlights support:

- Adult lessons
- Bible verses
- EGW books
- devotionals

Highlights are:

- cached locally for offline access
- synced to Firebase Storage when the user is signed in
- accessible through profile-driven highlight discovery

## Notifications

The app includes:

- Daily lesson reminder
- Weekly Sabbath reminder

Notification flow is handled in:

```text
sda_lesson_app/lib/services/notification_service.dart
```

Android manifest wiring lives in:

```text
sda_lesson_app/android/app/src/main/AndroidManifest.xml
```

### Notification troubleshooting

On some Android OEM devices, especially Xiaomi, Redmi, Poco, Tecno, Infinix, and some Samsung battery saver profiles, scheduled notifications may be blocked by system power management.

If notifications do not fire:

1. Allow notifications for the app
2. Disable battery optimization for the app
3. Allow background activity / autostart if your device exposes that setting
4. Allow exact alarms if Android requests it
5. Reopen the app after changing notification settings so reminders can be rescheduled

## Setup

### 1. Flutter prerequisites

Install:

- Flutter SDK
- Android Studio or VS Code
- Android SDK / emulator or a physical Android device

### 2. Clone

```bash
git clone <your-repo-url>
cd sabbath_school_lesson_project
```

### 3. Install Flutter dependencies

```bash
cd sda_lesson_app
flutter pub get
```

### 4. Firebase setup

Make sure the following are correctly configured:

- `android/app/google-services.json`
- package name matches Firebase Android app registration
- SHA-1 and SHA-256 are added in Firebase Console for Google Sign-In

If Google login fails with `ApiException: 10`, this usually means the package/SHA setup in Firebase is incomplete or mismatched.

### 5. Run the app

```bash
flutter run
```

## Release Commands

### Debug APK

```bash
cd sda_lesson_app
flutter build apk --debug
```

### Release APK

```bash
cd sda_lesson_app
flutter build apk --release
```

### Release App Bundle

```bash
cd sda_lesson_app
flutter build appbundle --release
```

## Android Signing

Release signing files typically include:

- `android/key.properties`
- `android/app/upload-keystore.jks`

Make sure:

- `build.gradle.kts` points to the correct keystore
- `key.properties` is valid
- version code is incremented before every Play Console upload

## Versioning

Current app version is defined in:

```text
sda_lesson_app/pubspec.yaml
```

Example:

```yaml
version: 1.0.6+9
```

Format:

- `1.0.6` = version name
- `9` = version code/build number

## Main App Screens

- `dashboard_screen.dart`
- `home_screen.dart`
- `reader_screen.dart`
- `alive_in_jesus_screen.dart`
- `egw_library_screen.dart`
- `egw_book_detail_screen.dart`
- `devotionals_library_screen.dart`
- `devotional_reader_screen.dart`
- `bible_screen.dart`
- `bible_reader_screen.dart`
- `hymnal_screen.dart`
- `mission_quarterly_library_screen.dart`
- `profile_screen.dart`
- `settings_screen.dart`

## Search

Current search coverage includes:

- EGW library search
- devotional library search
- book-specific TOC/content search
- Bible lookup

Design goals:

- fast local-first search
- downloaded content should remain searchable offline
- online mode can broaden available metadata and cloud-backed resource discovery

## Proxy / Study Assistant Foundation

The `sda-proxy` folder is intended for backend-assisted features such as:

- AI study assistant
- retrieval-augmented generation
- embeddings search
- secure server-side API orchestration

Typical future architecture:

- Bible chunks indexed verse-by-verse
- EGW chunks indexed paragraph-by-paragraph
- lesson chunks indexed day-by-day
- vector search in Supabase / pgvector or similar
- AI responses generated from retrieved passages with citation-first answers

## Useful Development Notes

### Formatting

```bash
cd sda_lesson_app
dart format lib test
```

### Analyze

```bash
cd sda_lesson_app
flutter analyze
```

### Clean build

```bash
cd sda_lesson_app
flutter clean
flutter pub get
```

## Known Focus Areas / Current UX Goals

Ongoing areas of improvement include:

- notification reliability across OEM Android devices
- faster keyword search for large EGW/devotional datasets
- stronger offline lesson-week caching
- adult lesson “original layout” support
- richer search result confidence labels
- unified design system and loading states

## Repository Notes

There is also an older scaffold-style `README.md` inside `sda_lesson_app/`. The root README is intended to be the main repository-level guide.

## Contributing

Recommended workflow:

1. Create a branch
2. Make focused changes
3. Run formatter
4. Run analyzer
5. Test on device
6. Build release bundle before publishing

## License

This repository currently has no explicit top-level license file. Add one before public distribution if needed.
