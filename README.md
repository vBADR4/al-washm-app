# Al Washm Club Fan App

An Arabic Flutter application for supporters of Al Washm Saudi Club. It brings club news, fixtures, results, standings, player information, club history and merchandise into a mobile interface with right-to-left layout and bundled Tajawal fonts. This is an independent fan application.

The Flutter package is `alwashm_app`, version `1.0.0+1`. Android, iOS and web project files are included. The main delivery target is Android; the web version is useful for previewing the same mobile layout.

## Features

- Home page with news, the current match state, an upcoming-match countdown and the latest result.
- Fixtures and results by season, with match details, source links and available goalscorer information.
- League standings with Al Washm highlighted, optional full statistics and source verification times.
- Documented player information, club history, achievements, photo albums and club contact links.
- Product catalogue with images, prices and availability; purchases open an external Blue Store link.
- Administrator tools for editing content, standings and products, including image upload and draft/published states.
- System sharing and calendar integration for confirmed future fixtures.
- Shared products and information across Chrome and Android, transfer of earlier local additions and images, an explicit local demonstration mode, and cached published content when a configured backend becomes unavailable.

Connected mode uses Supabase Auth, PostgreSQL and Storage. Fans can read published content without creating an account. Editing requires an approved administrator account enforced by database policies.

## Requirements

| Requirement | Purpose |
| --- | --- |
| Flutter **3.47.4** with Dart **3.13.3** | Development toolchain verified for this project and pinned in its Flutter CI workflow. `pubspec.yaml` requires Dart `^3.13.3`. |
| Android Studio, Android SDK, Android SDK Platform-Tools and a compatible JDK | Building and running Android; the project compiles Java/Kotlin for Java 17. Use `flutter doctor -v` to check the installed toolchain. |
| Android emulator or Android phone with USB debugging | Running and reviewing the application. |
| Git | Cloning and version control. |
| Chrome | Optional web preview. |
| Supabase project | Optional connected content, authentication and image storage. |
| Python 3.11+ and Node.js 20+ | Optional content import and validation tools; these are not required by the installed Android app. |

iOS builds require macOS and Xcode. They cannot be built or signed on Windows.

## Setup and Quick Start

Open the project directory that contains `pubspec.yaml`, then run:

```powershell
flutter --version
flutter doctor -v
flutter pub get
flutter devices
```

To obtain the project on another computer, accept the repository invitation first, then clone it with an authenticated GitHub account:

```powershell
git clone https://github.com/vBADR4/al-washm-app.git
cd al-washm-app
flutter pub get
```

For a local demonstration, use a device ID from `flutter devices`:

```powershell
flutter run -d <ANDROID_DEVICE_ID> --dart-define=ALWASHM_LOCAL_DEMO=true
```

For a browser preview:

```powershell
flutter run -d chrome --dart-define=ALWASHM_LOCAL_DEMO=true
```

Ordinary launches automatically read the ignored `config/supabase.local.json` file bundled with the application, so Chrome and Android use the same shared database. Set up that file as described below before building or running a connected copy. Explicit `--dart-define` values override the bundled configuration. Missing or invalid settings show a read-only preview and prevent accidental local saves.

The commands above explicitly enable the local demonstration, which reads `assets/data/content.json`. Local demonstration changes are stored on that device only. Clearing application data or uninstalling the app removes those changes.

## Application Deployment Method

### Run on Android

1. Install the Android SDK through Android Studio. Check `flutter doctor -v`, resolve its Android toolchain findings and accept the SDK licenses with `flutter doctor --android-licenses` if requested.
2. Start an emulator in Android Studio, or enable Developer options and USB debugging on a phone, connect it and approve its debugging prompt.
3. From the project root, run `flutter pub get` and `flutter devices`.
4. Replace `<ANDROID_DEVICE_ID>` with the listed emulator or phone ID:

```powershell
flutter run -d <ANDROID_DEVICE_ID>
```

To list and start an existing emulator from the terminal:

```powershell
flutter emulators
flutter emulators --launch <EMULATOR_ID>
```

### Configure the Database Connection

Database configuration is optional for a local demonstration. For connected operation, obtain the Supabase Project URL and **publishable key** from the project owner or from your own Supabase project. Create a local configuration file without overwriting an existing one:

```powershell
if (-not (Test-Path -LiteralPath config/supabase.local.json)) {
  Copy-Item -LiteralPath config/supabase.example.json -Destination config/supabase.local.json
}
```

Edit `config/supabase.local.json`:

```json
{
  "SUPABASE_URL": "https://YOUR_PROJECT_REF.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "YOUR_PUBLISHABLE_KEY"
}
```

The local file is included as a Flutter asset for normal runs and builds. You can also pass it explicitly to override the bundled settings:

```powershell
flutter run -d <ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.local.json
```

The app uses HTTPS and a public client key. Do not place a database password, administrator password, secret key or `service_role` key in Flutter, in this JSON file or in Git. The local JSON file is excluded by `.gitignore`; the committed example contains placeholders. Build definitions are compiled into the application, so only client-safe values belong there. See the [official Supabase Flutter quickstart](https://supabase.com/docs/guides/getting-started/quickstarts/flutter).

The existing backend setup is documented in [Supabase Setup](docs/SUPABASE.md). For a **new, separate database**, run [schema.sql](supabase/schema.sql) as the database owner, followed by [products.sql](supabase/products.sql) and [seed.sql](supabase/seed.sql). Keep `public` available to the Data API, retain Row Level Security and keep `private` outside exposed schemas. The schema creates the content table, access policies, administrator membership checks and the `club-media` image bucket. Create an Auth user and approve its UUID using [admin_setup.example.sql](supabase/admin_setup.example.sql); account creation alone does not grant editing permissions. Follow the existing-database upgrade instructions in the setup guide if applicable.

Automatic fixture and standings updates additionally require the server components described in [SAFF Synchronization](docs/SAFF_SYNC.md) and [SAFF+ Match Tracking](docs/SAFF_PLUS.md): `saff_refresh.sql`, `live_matches.sql`, `live_health.sql`, the corresponding Edge Functions and their schedules. They are separate from the Flutter build. Use those guides when provisioning a new backend; running the client with a URL and key does not deploy server functions.

The project pins `supabase_flutter` to **2.18.3**. Do not apply the [Supabase Flutter v3 migration](https://supabase.com/changelog/supabase-flutter-v3) without reviewing its breaking changes and testing the application.

### Share Existing Chrome Additions

Sign in to **إدارة المحتوى** with an approved application administrator account. If that browser contains earlier local additions, the transfer card lists them. Click **نقل الإضافات للأجهزة الأخرى** to upload their images to `club-media` and save the content in `content_items`, preserving IDs and publication status. Published items appear to other connected clients; drafts remain restricted to administrators.

The transfer retains the original local data and records progress per project, so failed uploads or database writes can be retried. It does not copy the bundled dataset or replay local deletions. An existing, different shared record requires explicit review before replacement; concurrent changes are protected. Moving to another browser origin requires transferring the local additions to that origin first; the repository does not read another site's browser storage.

Connected copies refresh shared content on opening, returning to the app and every 20 seconds while visible. Product and information refreshes do not wait for the football source request. A save to the shared backend must succeed; a failed connected save does not silently become a local save.

### Build and Install an APK

Build an APK for a local demonstration:

```powershell
flutter build apk --debug --dart-define=ALWASHM_LOCAL_DEMO=true
```

Output: `build/app/outputs/flutter-apk/app-debug.apk`.

Build a release-mode APK using the configured backend:

```powershell
flutter build apk --release --dart-define-from-file=config/supabase.local.json
```

Output: `build/app/outputs/flutter-apk/app-release.apk`. With the local configuration in place, `flutter build apk --release` also builds a connected copy automatically. Add `--dart-define=ALWASHM_LOCAL_DEMO=true` for an explicit local demonstration. To install the release APK on a connected device using Android Platform-Tools:

```powershell
adb -s <ANDROID_DEVICE_ID> install -r build/app/outputs/flutter-apk/app-release.apk
```

**Signing status:** `android/app/build.gradle.kts` currently signs release builds with the development debug key. This supports evaluation on a device. Before distribution through an app store, configure an owner-controlled release keystore and signing configuration using the [official Android deployment guide](https://docs.flutter.dev/deployment/android). Keystores, signing passwords and `key.properties` must remain outside Git. APKs and other generated build outputs are excluded from this source repository.

### Verification Status

The existing [Verification Record](docs/VERIFICATION.md), [Store Verification](docs/STORE.md) and [SAFF+ Verification](docs/SAFF_PLUS.md) describe checks performed on **8 November 2026**, including Flutter tests, web/Android debug builds, database policies and connected HTTP operations. These records distinguish actual source responses from synthetic live-match test data. A running live-match clock was tested with synthetic data; the source confirmed no active match during the recorded check. iOS signing and production Android signing are not verified by those checks.

Handover checks performed on **9 November 2026**, using Flutter **3.47.4** and Dart **3.13.3** on Windows:

| Check | Result |
| --- | --- |
| `flutter pub get` | Passed using the committed dependency constraints. |
| Dart formatting and `flutter analyze` | Passed; no formatting changes or analysis issues. |
| `flutter test` | All **67** tests passed, including shared connection, local transfer and independent-client regressions. |
| Python importer and synchronization self-tests | All **15** tests passed. |
| Content generation check and Node content validation | Passed for the **246** bundled records. |
| Node Edge Function parser and handler tests | All **24** tests passed using local fixtures and mocked responses. |
| Anonymous Supabase published-content read | Passed over HTTPS with the local publishable-key configuration. |
| Actual Chrome product transfer | All **6** local products transferred successfully; all **7** shared products are published. |
| Independent public product/image read | All 6 transferred products matched their original fields; all 6 shared JPEG files matched the original image bytes. |
| Android release build | Passed with the automatically bundled shared connection; APK size approximately **62 MB**. The packaged configuration was checked against the shared project. |

No Android phone or emulator was connected during these checks, so installation and interactive execution on Android were not retested for this handover. Production signing and iOS deployment were not tested. The backend read check did not modify database records.

See the [Shared Data Verification](docs/SHARED_DATA_VERIFICATION.md) for the completed transfer and device setup.

## Actual Project Folders

The table describes the folders present in this repository. Application Dart files are stored directly in `lib/`; this project does not use separate `models/`, `services/` or `screens/` directories.

| Folder | Actual contents and purpose |
| --- | --- |
| `lib/` | Application source: `main.dart` initializes storage and optional Supabase; `app.dart` provides navigation; `data.dart` handles content, persistence and backend access; `screens.dart` and `widgets.dart` build the interface; the remaining files implement administration, standings, live matches, products, sharing/calendar features, club identity and team logos. |
| `assets/data/` | Bundled JSON content, football and club snapshots, plus the legacy snapshot used for local-data migration. |
| `assets/fonts/` | Tajawal Regular and Bold fonts and their license. |
| `assets/images/` | App/club image assets; `club/` contains club media and `teams/` contains team logos. |
| `android/` | Android Gradle project, manifest, Kotlin entry point and launcher resources. |
| `ios/` | iOS Runner project, platform configuration and image assets. |
| `web/` | Flutter web entry page, manifest and icons. |
| `config/` | Committed Supabase configuration example; the real `*.local.json` files are ignored by Git. The local client configuration is bundled into web/Android builds and must contain only the URL and publishable key. |
| `supabase/` | Database schema, seed data, upgrade scripts, scheduling scripts and administrator setup example. |
| `supabase/functions/saff-refresh/` | Hosted current-season fixture/standings importer, parser and Node tests. |
| `supabase/functions/saff-live/` | Hosted match-state importer, parser, handler and Node tests. |
| `supabase/tests/` | SQL checks for content policies, products, hosted refresh and match tracking. |
| `test/` | Flutter tests covering content migration, navigation, layouts, standings, live matches, refresh and store behavior. |
| `tool/` | Python, Node.js and PowerShell tools for importing/validating content and generating icons. |
| `docs/` | Backend, import, store and source documentation; JSON content counts and verification records. |
| `docs/screenshots/` | Android and web screenshots from recorded interface reviews, including redesign and store previews. |
| `.github/workflows/` | Flutter checks and an optional, manually triggered SAFF synchronization workflow requiring server-side repository secrets. |
| `.vscode/` | Shared VS Code launch configurations. |

Local working folders such as `build/`, `.dart_tool/`, `.idea/`, `.backups/` and `imported/` contain generated files, IDE state, backups or downloaded source caches. They are intentionally excluded from Git. `.git/` stores local version history and is not an application folder. The root also contains `pubspec.yaml`, the committed dependency lockfile and Dart analysis settings.

## Content, Sources and Limitations

The bundled dataset is a reviewed snapshot rather than a guarantee of current results. Its documented initial content has **246 records**: 225 matches across eight seasons, eight standings tables, six documented players, two news items, two achievements, one album and two club information/link records. See [Content Counts](docs/CONTENT_COUNTS.json). The six players are a documented subset, not a complete registered squad. The store contains no seeded demonstration products.

Match state requires explicit source evidence; passing kickoff time does not manufacture a score or mark a match as live. Connected clients attempt refreshes while visible, but source availability and server schedules determine freshness. There are no goal push notifications. External checkout takes place outside the application.

Source documentation: [Football](docs/FOOTBALL_SOURCES.md), [Club News, Players and Images](docs/CLUB_CONTENT_SOURCES.md), and [Club History](docs/SOURCES.md). Screenshots of temporary test products in the verification documents are historical; those products were removed after testing.

No separate analysis and design report was found in the supplied project. The technical documents already present in `docs/` are linked above; they are not presented as a substitute for an academic report.

## Development Checks

Run these from the project root:

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
py tool/saff_import.py --self-test
py tool/saff_sync.py --self-test
py tool/build_content.py --check
node tool/import_content.mjs --validate
node --test supabase/functions/saff-refresh/parser_test.mjs supabase/functions/saff-live/parser_test.mjs supabase/functions/saff-live/handler_test.mjs
git diff --check
```

See [Import Instructions](docs/IMPORT.md) before fetching fresh source data or generating SQL. Database tests belong on an appropriate test project and use transaction rollback. The optional GitHub synchronization workflow requires `SUPABASE_URL` and `SUPABASE_SECRET_KEY` as **repository secrets**; it is separate from the existing hosted Supabase schedules.

## Repository Hygiene

Before the GitHub handover, the existing 110 tracked files, 142 new publication candidates and all reachable history (one earlier commit with 99 unique file blobs) were reviewed for credentials and generated output. No real credentials were found in that review; credential-like matches were test fixtures. No history rewrite was required.

`.gitignore` excludes environment files, local Supabase settings, service configuration files, signing keys and properties, APK/AAB/IPA files, generated build folders, caches and local backups. The committed configuration examples contain placeholders. Changes to ignore rules also cover Kotlin build state generated during the Android build.

## Access for Academic Review

For a private GitHub repository, its owner can open **Settings → Collaborators → Add people**, enter the instructor's GitHub username or email, and send an invitation. The instructor must accept the invitation while signed in to the invited GitHub account before the repository and README links will open. A source-code invitation does not grant access to the Supabase dashboard or an administrator login inside the application.
