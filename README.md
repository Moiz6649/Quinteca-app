# Quinteca – smart home app (Android + iOS)

A Quinteca-branded app for your customers' Home Assistant controllers.
The customer types in the controller address, signs in on a Quinteca screen,
and lands straight in the **Intellect Dashboard** panel. Home Assistant's own
pages (login, sidebar, settings) are never shown.

One Flutter codebase builds both the Android and the iPhone/iPad app.

**The controller needs the Intellect Dashboard integration** installed
(https://github.com/Moiz6649/Intellect-dashboard, via HACS) and added under
Settings → Devices & services. Without it the app shows "The Intellect Dashboard
is not installed on this controller yet". To open a different page, change
`panelPath` in `lib/brand.dart`.

## What the app does

| Feature | Details |
|---|---|
| Address entry | Type an IP, `.local` name, DDNS or Nabu Casa URL. `http`/`https` is added automatically, and the app checks that the address really is a Home Assistant controller. |
| Quinteca sign-in | Username, password and two-step codes on a Quinteca screen (uses Home Assistant's login API). The sign-in is kept in the phone's secure storage and renewed automatically. Settings → Sign out. |
| Intellect panel only | Opens `/intellect` (or `/quint` on older versions) already signed in, hides Home Assistant's sidebar and menu, and always brings the customer back to the panel. A Quinteca loading screen stays up until the panel has drawn. |
| Phone link | Registers the phone with Home Assistant like the official app: battery sensors, location (presence) and `notify.mobile_app_<phone>`. Quint alerts (doorbell, alarm, left open...) show as phone notifications while the app is running; tapping one opens the panel. |
| Phone permissions | Notifications, location, camera, microphone, photos - asked once after sign-in, and under Settings → Phone access. |
| Local / remote switching | Optional local address. At home the app uses it (fast, works without internet), and away it uses the main address. It re-checks every time the app is opened. |
| Several homes | Add, edit, remove and switch between controllers (house, office, holiday home…). |
| Wall tablet mode | "Keep screen on" + "Full screen" for in-wall panels. |
| Quinteca branding | Name, icon, launch screen, colours, loading screen, and a floating Quinteca menu button you can drag anywhere. |
| Status bar colour | Follows the Home Assistant theme (light/dark). |
| Self-signed HTTPS | Can be trusted for a single home only. |
| Links | Links to other websites, phone numbers and e-mails open in the right app. |
| Camera / microphone | Allowed for cameras, intercoms and voice control. |
| Android back button | Goes back inside the dashboard. |

## What you need

* **Flutter** (stable channel): https://docs.flutter.dev/get-started/install
* **Android**: Android Studio (for the Android SDK). Works on Windows, Mac or Linux.
* **iPhone**: a **Mac with Xcode** and an **Apple Developer account** (99 USD/year).
* **Google Play** (optional): a Play Console account (25 USD one-time). You can also install the APK file directly on customer phones without Play.

## First-time setup (5 minutes)

Unzip the project, open a terminal in the `quinteca_home` folder and run:

```bash
flutter pub get
dart run tool/setup.dart
```

The setup script:
1. creates the `android/` and `ios/` folders (`flutter create`),
2. adds the permissions (local network, http, camera, microphone) and the app name "Quinteca",
3. generates the app icon and launch screen from `assets/brand/`.

Then connect a phone (USB debugging on) and run:

```bash
flutter run
```

## Build the apps

**Android – APK to install directly on phones/tablets**
```bash
flutter build apk --release
# -> build/app/outputs/flutter-apk/app-release.apk
```

**Android – Google Play**
```bash
flutter build appbundle --release
```
Before uploading to Play you must sign with your own upload key:
https://docs.flutter.dev/deployment/android#signing-the-app

**iPhone / iPad (on a Mac)**
1. `open ios/Runner.xcworkspace`
2. Runner → *Signing & Capabilities* → choose your Team. The bundle ID is `pt.quinteca.quintecaHome` (change it if you like).
3. Select "Any iOS Device" → *Product → Archive* → *Distribute App* (TestFlight / App Store).

App IDs: Android `pt.quinteca.quinteca_home`, iOS `pt.quinteca.quintecaHome`.

## Changing the branding

* `lib/brand.dart` holds the app name, company, colours, version, and the support website/e-mail (shown in Settings when filled in).
* `assets/brand/` holds the logo images. The ones included are **placeholders** (a "Q" with a house). Replace them with your real logo, keeping the same file names and sizes:

| File | Size | Used for |
|---|---|---|
| `app_icon.png` | 1024×1024, no transparency | iPhone icon / old Android icon |
| `app_icon_foreground.png` | 1024×1024, transparent, logo in the middle ~60% | Android adaptive icon |
| `mark.png` | 512×512 | Logo tile inside the app |
| `mark_white.png` | 512×512, white on transparent | Loading screen and menu button |
| `splash_logo.png` | 768×768, transparent | Launch screen |
| `splash_android12.png` | 1152×1152, transparent, logo inside the middle 768 circle | Android 12+ launch screen |

After replacing them run:
```bash
dart run flutter_launcher_icons
dart run flutter_native_splash:create
```
If you change the main colour, also update `#0E2A47` in `pubspec.yaml`.

## Tips for installers

* On the login page, tick **"Keep me logged in"**, otherwise the customer has to sign in again after closing the app. (The app shows this tip after a home is added.)
* Give each customer their own Home Assistant user, and make it a non-admin user if they shouldn't change settings.
* If you use a local + remote address, the customer signs in once on each, because they are separate websites to the phone.
* Wall panels: turn on *Settings → Keep screen on* and *Full screen*, and use Android "screen pinning" or iOS "Guided Access" to lock the tablet to the app.

## Store review notes

* Don't use the Home Assistant name or logo in the app name, icon or screenshots. Use your Quinteca branding.
* Apple sometimes rejects apps that are "just a website". The native parts here (address check, local/remote switching, several homes, wall-tablet mode) help. In the review notes, give Apple a **demo login** to a test controller that is reachable from the internet.

## Not included yet (possible phase 2)

The official Home Assistant app also registers the phone as a device, which needs extra work and your own cloud services:
* **Push notifications**: needs your own Firebase project plus a push relay.
* **Phone sensors and location** (presence detection, battery, etc.) via the `mobile_app` integration.
* Home-screen widgets, Apple Watch / Wear OS, NFC tags, Siri / shortcuts.

## Project structure

```
lib/
  brand.dart                  name, colours, links  <- edit to re-brand
  main.dart                   start-up
  theme.dart                  colours / fonts
  app_routes.dart             navigation helpers
  models/home_server.dart     a saved home
  services/connection.dart    address cleanup + controller check + local/remote choice
  services/storage.dart       saved homes and settings (on the phone)
  services/display.dart       keep-screen-on / full screen
  services/css_color.dart     reads dashboard colours
  screens/add_server_screen.dart   welcome / add / edit home
  screens/dashboard_screen.dart    the dashboard (web view) + menu
  screens/homes_screen.dart        list of homes
  screens/settings_screen.dart     app settings
  widgets/                    logo + floating menu button
tool/setup.dart               one-time platform setup
test/widget_test.dart         unit tests  (flutter test)
```

## Troubleshooting

* **"Could not reach this address"**: try the same address in the phone's browser. On iPhone, allow *Local Network* access when asked (Settings → Quinteca → Local Network).
* **Certificate error with https on the local network**: open *Advanced* and turn on *Trust self-signed certificate*, or use `http://` for the local address.
* **Build error mentioning `flutter_inappwebview`** with a newer Flutter version: run `flutter pub upgrade --major-versions`, then build again.
