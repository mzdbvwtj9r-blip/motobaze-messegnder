# Motobaze

A messenger. You sign up with a **phone number and a password**, and that's it.
Then you start a chat by typing someone's phone number, and messages arrive instantly.

| Sign up | Chats | Conversation |
|---|---|---|
| ![Sign up](docs/signup.png) | ![Chats](docs/chats.png) | ![Chat](docs/chat.png) |

One app runs on **iPhone/iPad, Android, Windows, Linux** (and Mac).

## What's in this folder

| Folder | What it is |
|---|---|
| `app/` | The Motobaze app (Flutter). One codebase for every platform. |
| `server/` | The Motobaze server (Node.js). Stores accounts and messages and delivers them live. |
| `.github/workflows/build.yml` | Builds the app for every platform automatically on GitHub. |

Features: sign up / log in with phone + password, stay logged in, chat list, one-to-one
real-time chat, start a chat by phone number, block, report, log out, delete account
(the last three are required by Apple and Google).

---

## How to get Motobaze into the stores

The apps all talk to **your** server, so the server goes online first.

### 1. Put the server online

The server must be reachable at an `https://` address (the stores' apps refuse plain `http`).
Any host that runs Docker works, such as Railway, Render, Fly.io or a small VPS.

```bash
cd server
docker build -t motobaze-server .
docker run -p 8080:8080 -v motobaze-data:/data motobaze-server
```

Keep the `/data` volume: it holds the database (`motobaze.db`) with every account and message.
Put it behind HTTPS (most hosts do this for you) and note the address, e.g. `https://api.motobaze.com`.

### 2. Put this code on GitHub

Create a repository, push this folder, then in **Settings > Secrets and variables > Actions**
add a variable `SERVER_URL` with your server's address.

Every push now builds all platforms (see the **Actions** tab). Push a tag such as `v1.0.0`
and the files are also attached to a GitHub **Release**:

| File | For |
|---|---|
| `Motobaze-1.0.0-android.apk` | Android: open it on the phone to install (allow "install unknown apps" when asked) |
| `Motobaze-1.0.0-android.aab` | Upload to Google Play |
| `Motobaze-1.0.0-windows-setup.exe` | Windows installer: adds Motobaze to the Start menu, uninstall from Settings > Apps |
| `Motobaze-1.0.0-windows-portable.zip` | Windows without installing: unzip and run `motobaze.exe` |
| `Motobaze-1.0.0-x86_64.AppImage` | Any Linux: make it executable (`chmod +x`) and double-click it |
| `motobaze_1.0.0_amd64.deb` | Ubuntu, Debian, Mint: double-click, or `sudo apt install ./motobaze_1.0.0_amd64.deb` |
| `Motobaze-1.0.0-linux-x64.tar.gz` | Linux by hand: unpack and run `motobaze/motobaze` |
| `Motobaze-1.0.0-ios-unsigned.ipa` | Proof the iPhone build works (App Store upload is step 4) |

The Windows installer isn't code-signed, so Windows shows "Windows protected your PC" the first
time: click **More info > Run anyway**. Buying a code-signing certificate removes that warning.

The version number comes from `version:` in `app/pubspec.yaml`.

### 3. Google Play (Android)

1. Sign up at the Google Play Console (one-time US$25 fee).
2. Make an upload key once, on any computer with Java:
   ```bash
   keytool -genkey -v -keystore upload.keystore -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   Keep this file and its password safe forever: you need it for every update.
3. Add these GitHub secrets: `ANDROID_KEYSTORE_BASE64` (output of `base64 -w0 upload.keystore`),
   `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`upload`), `ANDROID_KEY_PASSWORD`.
4. Push a new tag, download `motobaze-android.aab` and upload it in the Play Console.
5. Fill in the store listing, a **privacy policy URL**, the Data safety form
   (you collect phone numbers and messages) and content rating.
   New personal developer accounts must first run a closed test (Google currently asks for
   12 testers over 14 days) before going public.

### 4. Apple App Store (iPhone)

Apple only allows uploads that are signed on a Mac, so you need:

- The Apple Developer Program (US$99 a year).
- A Mac with Xcode, or a cloud Mac service (e.g. Codemagic or GitHub's macOS runners with your signing certificate).

Then:

1. Install Flutter on the Mac, open `app/ios/Runner.xcworkspace` in Xcode.
2. In **Signing & Capabilities** pick your Team. The bundle ID is `com.motobaze.motobaze`
   (change it if Apple says it's taken).
3. Build: `cd app && flutter build ipa --dart-define=SERVER_URL=https://your-server`.
4. Upload the `.ipa` with Apple's **Transporter** app, or from Xcode (Product > Archive > Distribute).
5. In App Store Connect add screenshots, a privacy policy URL, and a **demo phone number and
   password** for Apple's reviewers (create one on your server).

### 5. Windows

`Motobaze-…-windows-setup.exe` from step 2 is a normal installer people can download and run.
For the Microsoft Store, package it as MSIX (the `msix` Flutter package does this) and submit it
in Microsoft Partner Center.

### 6. Linux

The `.AppImage` runs on almost any desktop Linux without installing; the `.deb` installs on
Ubuntu/Debian with a menu entry and a `motobaze` command. Both need GTK 3, which desktop Linux
has. Snap Store or Flathub are optional next steps.

---

## Try it on your own computer

Needs Node.js 22.13+ and Flutter 3.50+.

```bash
cd server && npm install && npm start
```

```bash
cd app && flutter run
```

The app uses `http://localhost:8080` by default (`http://10.0.2.2:8080` in the Android emulator).
To point it elsewhere: `flutter run --dart-define=SERVER_URL=https://your-server`.
Run the server's tests with `cd server && npm test`.

## Good to know before launch

- **Nobody checks that a phone number is really yours.** That's what you asked for (number +
  password, nothing else), but it means anyone can sign up with someone else's number.
  Adding an SMS code later (e.g. with Twilio Verify) fixes that.
- **Messages are not end-to-end encrypted.** They travel over HTTPS but are stored readable on
  your server. Say so in your privacy policy.
- Passwords are stored hashed (scrypt), never in plain text. After 10 wrong passwords a
  number is locked for 15 minutes.
- Reports are printed in the server log (lines starting with `REPORT:`) and saved in the
  `reports` table of `motobaze.db`. Apple and Google expect you to act on them.
- To change the app icon, replace `app/assets/icon.png` and run
  `cd app && dart run flutter_launcher_icons`.
