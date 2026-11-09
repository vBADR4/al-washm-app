# Shared Data Verification

Verified on **9 November 2026** with Flutter **3.47.4** and Dart **3.13.3**.

The previous Chrome instance at `http://localhost:52083` stored six published products only in browser preferences. Their JPEG images were embedded in the local records. An ignored local backup was saved before any change. The original tab and its data were retained.

A connected copy was launched at `http://localhost:52100`, using the same Supabase project as Android: `mrlprldyteldwzsnrwcx`. Only the application's local additions were copied into the new origin. The owner signed in with the approved application administrator account and used **نقل الإضافات للأجهزة الأخرى**.

## Completed checks

- The transfer completed for all **6** local products, preserving their IDs, titles, descriptions, prices, purchase links, availability and published state.
- All six images were uploaded to the project's `club-media` storage bucket. An independent anonymous HTTP client fetched every product and image. Each JPEG matched its original bytes exactly.
- The shared database now contains **7 published products**, including the product that was already present before the transfer. All seven use shared HTTPS image URLs.
- The connected Chrome copy cached **253 published content records** and recorded six completed transfers. Original local records remain available as a backup.
- All **67 Flutter tests** passed, including transfer retries after database failure, image reuse on retry, explicit conflict review, concurrent update protection, rejected authorization and cross-client product updates/hiding.
- `flutter analyze` passed. Shared content polling was tested independently from a slow football source request.
- `flutter build apk --release` passed without explicit database definitions. The approximately **62 MB** APK contains the client configuration for the shared project and only the publishable client key.

No Android device was connected, so installation and interactive phone execution were not tested. Release builds still use the development debug signing key, as documented in the README.

## Continuing work

Use the connected Chrome copy for new changes. Sign in through **إدارة المحتوى**, edit the product or information, and publish it when it should be visible to fans. Other connected copies refresh on opening, returning to the app and every 20 seconds while visible. Drafts remain restricted to administrators.

Install the newly built `build/app/outputs/flutter-apk/app-release.apk` on Android. An old build created in explicit local demonstration mode cannot receive shared changes until replaced with a connected build. Building from this workspace now uses `config/supabase.local.json` automatically; another checkout must create that ignored file from the committed example first.

The configuration file and browser backups remain outside Git. No secret service key or administrator password is bundled into the client. Row Level Security and approved administrator checks remain in force; the transfer does not bypass them and does not replay local deletions.
