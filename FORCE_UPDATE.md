# Force Update Implementation & Reuse Guide

Non-skippable **Force Update** enforcement for Android (Google Play Store) and iOS (Apple App Store) with **zero backend or Firebase setup**.

---

## 1. Files Changed & Added in This Repo

### Modified
- `pubspec.yaml` — Added `in_app_update: ^5.0.0` (also uses existing `package_info_plus`, `url_launcher`, and `dio`).
- `lib/main.dart` — Wrapped `OfflineBanner` inside `ForceUpdateGate` within `MaterialApp.router`'s `builder`.
- `lib/l10n/app_en.arb` & `lib/l10n/app_te.arb` (+ regenerated `lib/l10n/generated/app_localizations*.dart`) — Added localization strings:
  - `forceUpdateTitle`
  - `forceUpdateMessage`
  - `forceUpdateVersionLabel`
  - `forceUpdateButton`
  - `forceUpdateStoreOpenFailed`

### Added
- `lib/core/services/force_update_service.dart` — Store update check logic for Android (`InAppUpdate`) and iOS (iTunes Lookup API + version comparison).
- `lib/core/widgets/force_update_gate.dart` — Root-level blocking overlay (`Update Required`) with hardware back-button prevention and lifecycle resume re-checks.
- `test/force_update_test.dart` — Unit & widget tests covering version comparison, reviewer safety, store fallbacks, back-button lock, and resume checks.

---

## 2. How It Works

### Runtime Flow
1. **Launch & Resume Checks (`WidgetsBindingObserver`):**
   - `ForceUpdateGate` runs a check once after the first frame on launch, and again whenever the app returns from background (`AppLifecycleState.resumed`).
   - While up-to-date, resume checks are debounced (once per 30 seconds). While blocked, every resume re-verifies immediately so returning after updating unlocks the app right away.
   - Automatically skipped inside `flutter test` (`TestWidgetsFlutterBinding`) unless `enabled: true` is passed explicitly; runs on both Android Studio / Xcode debug runs and release/sideloaded builds.
2. **Android (Google Play In-App Update + Public Play Listing Fallback):**
   - First calls `InAppUpdate.checkForUpdate()`.
   - When installed from Google Play and Play reports an update, launches Google Play's native full-screen immediate update screen (`InAppUpdate.performImmediateUpdate()`).
   - If the user cancels Play's native prompt, `ForceUpdateGate` shows the non-skippable **Update Required** screen.
   - For **sideloaded APKs, old APKs shared outside Play Store, or Studio runs** (where Play Core throws `ERROR_APP_NOT_OWNED` or returns unavailable), it automatically falls back to checking the public Google Play Store listing (`playStoreUrl`) using `PackageInfo.fromPlatform().version`, and blocks whenever `installedVersion < storeVersion` (`ForceUpdateService.isVersionLower`).
   - Offline devices fail open so users without internet are not locked out.
3. **iOS (App Store Lookup):**
   - Reads the installed version from `PackageInfo.fromPlatform().version`.
   - Queries Apple's public iTunes Lookup endpoint (`https://itunes.apple.com/lookup?id=$iosAppId&country=in`, falling back to the global endpoint `https://itunes.apple.com/lookup?id=$iosAppId`) with cache-busting query params.
   - Blocks **only** when `installedVersion < storeVersion` (`ForceUpdateService.isVersionLower`). Tapping **Update Now** opens `appStoreUrl`.
4. **App Store / Play Store Review Safety:**
   - Because comparisons strictly check `<` (and Play In-App Update only prompts when Play serves a newer `versionCode`), Apple and Google reviewers testing a newer build (for example `1.0.11` while `1.0.10` is live) are **never blocked**.
5. **Non-Skippable Blocking:**
   - Wraps underlying app content in `ExcludeSemantics`, `FocusScope(canRequestFocus: false)`, `IgnorePointer`, and `TickerMode(enabled: false)`.
   - Blocks Android hardware Back above the navigator via `didPopRoute()` returning `true` plus `PopScope(canPop: false)`.

---

## 3. Reusing This in Another Flutter App

### Step 1: Add Dependencies
Ensure your other app's `pubspec.yaml` includes these 4 packages and run `flutter pub get`:

```yaml
dependencies:
  in_app_update: ^5.0.0
  package_info_plus: ^10.2.2
  url_launcher: ^6.3.3
  dio: ^5.11.1
```

### Step 2: Copy the Core Files
Copy these 2 files into the other project:
- `lib/core/services/force_update_service.dart`
- `lib/core/widgets/force_update_gate.dart`

*(Optional)* Copy `test/force_update_test.dart` if you want automated unit/widget coverage there too.

### Step 3: Change Store URLs & Apple App ID
Open `lib/core/services/force_update_service.dart` and update these 3 constants:

```dart
static const String playStoreUrl =
    'https://play.google.com/store/apps/details?id=YOUR_ANDROID_PACKAGE_ID';
static const String appStoreUrl =
    'https://apps.apple.com/in/app/YOUR_APP_SLUG/idYOUR_IOS_APP_ID';
static const String iosAppId = 'YOUR_IOS_APP_ID';
```

> **Important:** You must update **`iosAppId`** along with `appStoreUrl`. iOS version lookup uses `iosAppId` (the numeric ID after `id` in the App Store URL) to call `https://itunes.apple.com/lookup?id=$iosAppId...`.
>
> On Android, `InAppUpdate.checkForUpdate()` automatically checks the app's own `applicationId` on Google Play; `playStoreUrl` is used as the fallback external store link.
>
> *(Optional)* If the other app's primary market is not India, change `country=in` in `_fetchIosStoreVersion()` or keep it (it automatically falls back to the global lookup endpoint).

### Step 4: Adapt Strings & Colors
`force_update_gate.dart` uses `L10n` (`lib/core/localization/locale_provider.dart`) and `AppColors` (`lib/core/design/app_colors.dart`). In another project, choose one of:

- **Option A — Using `.arb` localization files:**
  Copy the 5 keys from `lib/l10n/app_en.arb` into your target app's `.arb` files, replace `"ReadyLocal Partner"` with your app's name, and run `flutter gen-l10n`:
  ```json
  "forceUpdateTitle": "Update Required",
  "forceUpdateMessage": "A new version of YOUR APP is available. Please update to the latest version to continue.",
  "forceUpdateVersionLabel": "Latest version: {version}",
  "@forceUpdateVersionLabel": {
    "placeholders": {
      "version": {
        "type": "String"
      }
    }
  },
  "forceUpdateButton": "Update Now",
  "forceUpdateStoreOpenFailed": "Unable to open the store. Please update YOUR APP directly from the store."
  ```
- **Option B — Plain strings & `Theme` colors (fastest):**
  In `force_update_gate.dart`, remove the `locale_provider.dart` and `app_colors.dart` imports, replace `L10n.current.*` with plain strings, and replace `AppColors.*` tokens:
  - `AppColors.surface` → `Color(0xFFFFFFFF)` (or `Theme.of(context).colorScheme.surface`)
  - `AppColors.primary` → `Color(0xFF344A84)` (or `Theme.of(context).colorScheme.primary`)
  - `AppColors.primaryTint` → `Color(0xFFEDF0F8)`
  - `AppColors.primaryTintBorder` → `Color(0xFFD6DCEC)`
  - `AppColors.ink` → `Color(0xFF141C33)`
  - `AppColors.textSecondary` → `Color(0xFF4B556D)`
  - `AppColors.surfaceMuted` → `Color(0xFFF8F9FD)`
  - `AppColors.border` → `Color(0xFFE5E9F2)`

### Step 5: Wrap Your Root Widget in `main.dart`
Wrap `child` inside `MaterialApp` or `MaterialApp.router`'s `builder` so `ForceUpdateGate` sits inside `MaterialApp` (with access to `Theme`, `Directionality`, `Localizations`, and `ScaffoldMessenger`) and above all routed screens:

```dart
MaterialApp.router(
  routerConfig: _router, // or home: ... if using MaterialApp(...)
  builder: (context, child) {
    return ForceUpdateGate(
      child: child ?? const SizedBox.shrink(),
    );
  },
)
```

---

## 4. Testing & Previewing

### Automated Tests
```bash
flutter test test/force_update_test.dart
```

### Previewing & Live Testing
- **Quick Studio / Sideload Test:** Temporarily lower the `version:` in `pubspec.yaml` below the live store version (e.g. `1.0.9+18` while `1.0.10` is live on Play Store / App Store) and run the app from Android Studio / Xcode or install a sideloaded APK — `ForceUpdateGate` will immediately show the **Update Required** screen with `Latest version: 1.0.10`. *(Restore `pubspec.yaml` version before committing/releasing.)*
- **Forced Mock Override:** You can also inject `playCheckOverride` or `packageVersionOverride` into `ForceUpdateService` during tests without altering `pubspec.yaml`.

### Real End-to-End Store Testing (Android)
1. Upload a build with a lower `versionCode` to Google Play Console **Internal Testing** (or **Internal App Sharing**) and install it from Google Play on a test device signed into a Google account.
2. Upload a build with a higher `versionCode` to the same track.
3. Reopen the installed app — Google Play will trigger the real Immediate Update screen.
