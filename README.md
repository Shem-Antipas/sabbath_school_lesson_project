# Advent Study Hub

A comprehensive Seventh-day Adventist study platform consisting of a Flutter mobile app and a Next.js web companion.

## Overview

Advent Study Hub is a full-featured Sabbath School study app with offline-first reading, Bible integration with 10 translations, Ellen G. White book library (33 books), devotionals, a multi-language hymnal with MIDI playback, mission quarterlies, reader highlights with cloud sync, reading streaks, and push notifications.

## Repository Structure

```text
sabbath_school_lesson_project/
├── sda_lesson_app/           # Main Flutter mobile application
├── advent-study-hub-web/     # Next.js web companion
├── tools/                    # Build/ingestion scripts
├── docs/                     # Project documentation
└── assets/                   # Root-level project assets
```

---

## Flutter Mobile App (`sda_lesson_app/`)

**Version:** 2.1.0+24
**Package:** `adventist.study.hub`
**Min SDK:** Flutter default (compileSdk 36, targetSdk 36)
**Kotlin/Java:** JVM target 11

### Core Features

- Adult Sabbath School lessons (with original layout support)
- Alive in Jesus children's resources
- Youth and children's lessons
- Mission quarterlies
- Ellen G. White book library (33 books)
- Devotional library (18 devotionals)
- Built-in Bible reader with 10 translations (NKJV, NIV, KJV, AMP, ASV, BSB, NASB, YLT, Swahili, Luo)
- Multi-language hymnal with 696 MIDI files
- Daily lesson reminders and weekly Sabbath reminders
- Offline lesson/devotional/EGW reading
- Text highlighting with Firebase cloud sync
- Reading streaks and achievement system
- Text-to-speech for lesson content
- M-Pesa payment integration for donations
- Theme-aware reading experience (light/dark)

### Project Structure

```text
sda_lesson_app/
├── lib/
│   ├── screens/          35 screens
│   ├── services/         26 services
│   ├── providers/         9 Riverpod providers
│   ├── models/            7 data models
│   ├── widgets/          11 shared UI components
│   ├── theme/             3 theme files
│   ├── utils/             9 utility files
│   └── Database/          SQLite helpers
├── assets/
│   ├── bible.db           SQLite Bible database
│   ├── bibles/            10 Bible translations (JSON)
│   ├── data/              EGW books, hymn JSONs, app data
│   ├── hymnals/           English hymnal config
│   ├── images/            Covers, icons (120+ images)
│   ├── images/egw/        82 EGW book covers
│   ├── images/devotionals/ 18 devotional covers
│   ├── midi/              696 hymn MIDI files
│   └── json/devotionals/  Devotional content JSON
└── pubspec.yaml
```

### Screens

| Screen | Purpose |
|---|---|
| `splash_screen.dart` | App launch/splash |
| `onboarding_intro_screen.dart` | First-time onboarding |
| `login_screen.dart` / `register_screen.dart` | Authentication |
| `main_navigation.dart` | Bottom navigation shell |
| `home_screen.dart` | Home entry point |
| `dashboard_screen.dart` | Dashboard overview |
| `lesson_list_screen.dart` | Quarterly lesson list |
| `reader_screen.dart` | Lesson day content reader |
| `original_lesson_layout_screen.dart` | Original lesson layout |
| `study_screen.dart` | Study companion |
| `bible_screen.dart` | Bible book/chapter browser |
| `bible_chapter_screen.dart` / `bible_reader_screen.dart` | Bible reading |
| `bible_verse_screen.dart` | Individual verse detail |
| `hymnal_screen.dart` / `hymn_detail_screen.dart` | Hymnal browsing |
| `devotionals_library_screen.dart` / `devotional_reader_screen.dart` | Devotionals |
| `alive_in_jesus_screen.dart` / `alive_in_jesus_reader_screen.dart` | Children's lessons |
| `egw_library_screen.dart` / `egw_book_detail_screen.dart` | EGW library |
| `mission_quarterly_library_screen.dart` / `mission_quarterly_reader_screen.dart` | Mission quarterlies |
| `library_hub_screen.dart` | Central library hub |
| `all_highlights_screen.dart` | Highlights/bookmarks |
| `downloads_screen.dart` | Downloaded content |
| `profile_screen.dart` / `settings_screen.dart` | Profile and settings |
| `donate_screen.dart` | M-Pesa donations |

### Key Services

| Service | Purpose |
|---|---|
| `api_service.dart` | Main Adventech API communication |
| `bible_api_service.dart` / `bible_database_helper.dart` | Bible fetching and local SQLite |
| `egw_api_service.dart` | EGW book content API |
| `hymn_audio_handler.dart` | MIDI hymn audio playback |
| `notification_service.dart` | FCM push notifications |
| `tts_voice_service.dart` | Text-to-speech |
| `highlight_sync_service.dart` | Highlight cloud sync |
| `reading_streak_service.dart` / `streak_achievements_service.dart` | Streaks and achievements |
| `sync_service.dart` / `cloud_backup_service.dart` | Data sync and backup |
| `mpesa_service.dart` / `payment_service.dart` | M-Pesa payments |
| `mission_quarterly_service.dart` | Mission quarterly fetching |
| `analytics_service.dart` | Firebase Analytics |

### Hymnal Languages

| Language | File |
|---|---|
| English | `hymns.json` |
| Kiswahili | `hymns_sw.json` |
| Dholuo | `hymns_lu.json` |
| Ekegusii | `hymns_ek.json` |
| Gikuyu | `hymns_gk.json` |
| Kinyarwanda | `hymns_rw.json` |
| Shona | `hymns_sn.json` |
| Kalenjin | `hymns_kln.json` |
| Old Hymns | `hymns_old_en.json` |

### Tech Stack

- **State Management:** Flutter Riverpod
- **Local Storage:** Hive, SQLite (sqflite), SharedPreferences
- **Firebase:** Auth, Storage, Firestore, Analytics, Messaging, App Distribution
- **Audio:** just_audio, audio_service, audioplayers, flutter_tts
- **Networking:** Dio, http, cached_network_image, connectivity_plus
- **PDF:** Syncfusion Flutter PDF, flutter_cached_pdfview
- **UI:** Google Fonts, flutter_widget_from_html, flutter_html, font_awesome_flutter
- **Payments:** mpesa_flutter_plugin
- **Notifications:** flutter_local_notifications, timezone
- **Other:** share_plus, url_launcher, path_provider, image_picker

---

## Next.js Web App (`advent-study-hub-web/`)

A TypeScript/Tailwind CSS web companion with internationalization support (i18n via `messages/` directory).

---

## Data Sources

- **Adventech Sabbath School APIs** (v1 and v2) — lesson content, quarterlies, devotionals
- **Adventech resource endpoints** — EGW content, Bible data
- **Bundled offline Bible datasets** — 10 translations in JSON + SQLite
- **Bundled hymn datasets** — Multiple languages with MIDI files
- **EGW books JSON** — 33 pre-processed Ellen G. White books

---

## Offline-First Design

### Cached Resources

- Downloaded EGW books
- Downloaded devotional books
- Downloaded lesson days/weeks
- Highlight data (local first, cloud sync)
- Bible data from bundled SQLite database
- Mission quarterly PDFs

### Offline Behavior

- Highlights stored locally, synced to Firebase Storage when signed in
- Lesson reader opens locally cached day JSON files
- EGW and devotional downloads stored in Hive for offline reuse
- Bible reading works entirely from bundled assets
- Hymn MIDI playback from bundled asset files

---

## Highlights

Supported across: Adult lessons, Bible verses, EGW books, devotionals.

- Cached locally for offline access
- Synced to Firebase Storage when user is signed in
- Accessible through profile-driven highlight discovery

---

## Notifications

- **Daily lesson reminder** — configurable time
- **Weekly Sabbath reminder** — Saturday notification
- **FCM push notifications** — weekly lesson push from server-side cron

Notification implementation:
- `sda_lesson_app/lib/services/notification_service.dart`
- `sda_lesson_app/lib/services/notification_history_service.dart`
- Android manifest: `android/app/src/main/AndroidManifest.xml`

### Notification Troubleshooting

On some Android OEM devices (Xiaomi, Redmi, Poco, Tecno, Infinix, Samsung battery saver), scheduled notifications may be blocked by system power management.

If notifications do not fire:

1. Allow notifications for the app
2. Disable battery optimization for the app
3. Allow background activity / autostart
4. Allow exact alarms if Android requests it
5. Reopen the app after changing settings so reminders can be rescheduled

---

## Setup

### Prerequisites

- Flutter SDK
- Android Studio or VS Code
- Android SDK / emulator or physical device

### Clone and Install

```bash
git clone <your-repo-url>
cd sabbath_school_lesson_project

# Flutter app
cd sda_lesson_app
flutter pub get
```

### Firebase Setup

Ensure the following are correctly configured:

- `android/app/google-services.json`
- Package name matches Firebase Android app registration
- SHA-1 and SHA-256 added in Firebase Console for Google Sign-In

If Google login fails with `ApiException: 10`, the package/SHA setup in Firebase is incomplete or mismatched.

### Run

```bash
cd sda_lesson_app
flutter run
```

---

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

---

## Android Signing

Release signing files:

- `android/key.properties`
- `android/app/upload-keystore.jks`

Ensure:

- `build.gradle.kts` points to the correct keystore
- `key.properties` is valid
- Version code is incremented before every Play Console upload

---

## Versioning

Current version defined in `sda_lesson_app/pubspec.yaml`:

```yaml
version: 2.1.0+24
```

Format: `version_name` + `build_number`

---

## Search

Current search coverage:

- EGW library search
- Devotional library search
- Book-specific TOC/content search
- Bible lookup

Design goals:

- Fast local-first search
- Downloaded content remains searchable offline
- Online mode broadens metadata and cloud-backed resource discovery

---

## Useful Development Commands

### Format

```bash
cd sda_lesson_app
dart format lib test
```

### Analyze

```bash
cd sda_lesson_app
flutter analyze
```

### Clean Build

```bash
cd sda_lesson_app
flutter clean
flutter pub get
```

---

## Known Focus Areas / Current UX Goals

- Notification reliability across OEM Android devices
- Faster keyword search for large EGW/devotional datasets
- Stronger offline lesson-week caching
- Adult lesson "original layout" support
- Richer search result confidence labels
- Unified design system and loading states
- Multi-language hymnal expansion

---

## Contributing

Recommended workflow:

1. Create a branch
2. Make focused changes
3. Run formatter (`dart format`)
4. Run analyzer (`flutter analyze`)
5. Test on device
6. Build release bundle before publishing

---

## License

This repository currently has no explicit top-level license file. Add one before public distribution if needed.
