# Motobaze

A messenger. You sign up with a **phone number and a password**, and that's it.
Then you start a chat by typing someone's phone number, and messages arrive instantly.

| Sign up | Chats | Conversation |
|---|---|---|
| ![Sign up](docs/signup.png) | ![Chats](docs/chats.png) | ![Chat](docs/chat.png) |

Motobaze runs on **Android, Windows and Linux**. (The app is built with Flutter, so an iPhone or Mac
version is possible later; the project files for it are in `app/ios` and `app/macos`.)

**Download page:** https://server-production-80944ac1.up.railway.app (Windows installer, Linux .deb and
AppImage). Its buttons always point at the newest GitHub release, so publishing a new version is just
creating a release on GitHub (*Releases > Draft a new release*, new tag like `v1.0.1`): the files
are built and attached by themselves in about 10 minutes.

## What's in this folder

| Folder | What it is |
|---|---|
| `app/` | The Motobaze app (Flutter). One codebase for every platform. |
| `server/` | The Motobaze server (Node.js). Stores accounts and messages and delivers them live, and serves the download page (`server/public/`). |
| `.github/workflows/build.yml` | Builds the app for every platform automatically on GitHub. |

Features: sign up / log in with phone + password, stay logged in, chat list, one-to-one
real-time chat, start a chat by phone number, block, report, log out, delete account
(the last three are required by Apple and Google).

---

## How to get Motobaze into the stores

The apps all talk to **your** server, so the server goes online first.

### 1. Put the server online (Railway)

> **Already done:** the server runs on Railway at
> `https://server-production-80944ac1.up.railway.app` (project `motobaze`, service `server`,
> disk mounted at `/data`). It redeploys by itself when anything in `server/` changes on `main`,
> and every app built by GitHub connects to it. The steps below are for setting it up again elsewhere.

The apps need your server at an `https://` address. [Railway](https://railway.com) runs it straight
from this GitHub repo, gives it an https address, and redeploys whenever you push. A trial is free;
keeping it running all the time needs their Hobby plan (about US$5 a month at the time of writing:
check their pricing page).

1. Go to railway.com and **log in with GitHub**.
2. **New Project > Deploy from GitHub repo**, pick `motobaze-messegnder`.
   If Railway asks for access to your repositories, allow it for this one.
3. Click the new service, open **Settings**, and set **Root Directory** to `server`.
   Railway then finds `server/Dockerfile` and builds it.
4. Open **Variables** and add `PORT` with the value `8080`.
5. Add a **Volume** (right-click the service on the project canvas, or use the **Create** button)
   and set its **mount path** to `/data`. This disk holds every account and message:
   without it, each redeploy starts with an empty database.
6. In **Settings > Networking**, click **Generate Domain** (enter port `8080` if asked).
   You get an address like `https://motobaze-production.up.railway.app`.
7. Open that address in a browser. You should see `{"name":"motobaze","ok":true}`.

That address is your `SERVER_URL` for step 2. Real-time messages use WebSockets over the same address.

Using another host instead? Anything that runs Docker works: build the `server/` folder,
give it a persistent disk mounted at `/data`, and put HTTPS in front of port 8080.
To run it on your own machine: `docker build -t motobaze-server server` then
`docker run -p 8080:8080 -v motobaze-data:/data motobaze-server`.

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

The Windows installer isn't code-signed, so Windows shows "Windows protected your PC" the first
time: click **More info > Run anyway**. Buying a code-signing certificate removes that warning.

The version number comes from `version:` in `app/pubspec.yaml`.

### 3. Google Play (Android)

**Signing key.** Every Play upload must be signed with the same "upload key". GitHub signs the
builds with it once these four repository secrets exist (*Settings > Secrets and variables >
Actions*): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`,
`ANDROID_KEY_ALIAS`. Without them the build still works but is signed with a throwaway debug
key that Play rejects (the build shows a warning). Keep a private backup of the key: never commit it.
To make a new one: `keytool -genkeypair -keystore upload-keystore.jks -storetype PKCS12 -alias upload
-keyalg RSA -keysize 4096 -validity 10000`, then `base64 -w0 upload-keystore.jks` for the first secret.

**Version numbers.** Each GitHub build gets a higher version code (the run number), which Play needs
for every new upload. The version name shown to users comes from `version:` in `app/pubspec.yaml`.

**Publishing:**

1. Create a Google Play developer account at play.google.com/console (US$25 once; Google checks
   your identity, which can take a few days).
2. *Create app*: name `Motobaze`, app, free.
3. Download `Motobaze-…-android.aab` from the newest GitHub build (*Actions* tab > newest run >
   *Artifacts*), or from a release.
4. Upload it to a **closed testing** track first. New personal developer accounts must run a closed
   test with at least 12 testers for 14 days before they can publish to everyone (Google's rule at
   the time of writing). Testers join through a link Play gives you.
5. Fill in the *App content* section:
   - Privacy policy: `https://server-production-80944ac1.up.railway.app/privacy`
   - App access: **all functionality requires an account**; give reviewers a test phone number and
     password (sign one up in the app).
   - Ads: no. Target audience: 13 and older.
   - Data safety: you collect **phone number** (account management) and **messages** (app
     functionality), both encrypted in transit, not shared, not used for ads. Users can delete their
     account in the app or at
     `https://server-production-80944ac1.up.railway.app/delete-account`.
   - Content rating questionnaire: it's a messaging app where users can talk to each other.
6. Store listing: everything is ready in `store/google-play/`: the 512×512 icon, the 1024×500
   feature graphic and phone screenshots.
7. After the closed test, apply for production access and send the release to *Production*.

### 4. Apple App Store

Not set up. The iPhone builds were removed from the GitHub workflow; the iOS project files are
still in `app/ios` if you want them later (it needs the Apple Developer Program and a Mac or a
cloud Mac).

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
