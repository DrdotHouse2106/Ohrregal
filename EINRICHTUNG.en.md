# Setting up Ohrregal

This guide is written for people without AI help. It has three parts. Read only what you need:

| You want to … | Read |
|---|---|
| just **use** the app, someone else runs the servers | [Part A](#part-a--use-the-app) |
| **prepare** your own servers for music and audiobooks | [Part B](#part-b--prepare-the-servers) |
| **build** the app with your own Apple account | [Part C](#part-c--build-your-own-app) |

Deutsche Version: [EINRICHTUNG.md](EINRICHTUNG.md)

The app itself is in German. Names of buttons and menus are therefore given in German, as they appear on screen.

---

## Part A – Use the app

Ohrregal is not in the App Store (yet). You get the app via **TestFlight**, Apple's app for test versions.

1. The person running Ohrregal invites you. They need the e-mail address of your **Apple ID**.
2. You receive two e-mails from Apple:
   - **“App Store Connect”**: accept it once.
   - **“TestFlight”**: follows afterwards, often only after a few minutes.
3. Install the app **TestFlight** from the App Store.
4. Open the TestFlight e-mail on the iPhone and tap **“View in TestFlight”**. If you open it on a computer, it shows a code. Enter that in TestFlight under **“Redeem”**.
5. Install Ohrregal. In TestFlight, turn on **“Automatic Updates”** for Ohrregal.
6. Open Ohrregal and enter what you got from the person running it:
   - **Navidrome** (music): address, user name, password. Required.
   - **Audiobookshelf** (audiobooks and podcasts): address, user name, password. Optional.
7. Tap **Start → profile icon at the top right → “Mitteilungen”** and allow notifications.

Done. Later you change the credentials under **Profil → “Zugänge”**. If something does not work, see “Troubleshooting” in the [README](README.en.md#troubleshooting).

**TV (optional):** there is a separate app for Fire TV and Android TV. Installation, setup by QR code from the iPhone and the remote control are described in [TV/LIESMICH.md](TV/LIESMICH.md) (German).

---

## Part B – Prepare the servers

Ohrregal needs **no server of its own**. The app talks to software you may already be running:

| Software | Purpose | Required? |
|---|---|---|
| [Navidrome](https://www.navidrome.org/docs/installation/) | music | **yes** |
| [Audiobookshelf](https://www.audiobookshelf.org/docs#install) | audiobooks, radio plays and podcasts | no |
| Last.fm in Navidrome | mixes, “radio from this song”, autoplay | recommended |
| server service “Hörbuchwunsch” ([Dienst/README.md](Dienst/README.md), German) | requests, discover, browse, series, podcast subscriptions, notifications, listening log | no |
| Ohrwurm or Lidarr | requesting music | no (service only) |
| Prowlarr and SABnzbd | requesting audiobooks | no (service only) |

### B1 – Navidrome

1. Install Navidrome (see the link above) and let it scan your music.
2. **Make it reachable from outside:** through a reverse proxy with HTTPS, e.g. `https://music.example.com`. Without HTTPS, Ohrregal only works in your home network.
3. **Create a separate account for each person** (Navidrome → Users). Then everyone has their own favourites, playlists, library and recommendations.
4. **Set up Last.fm (recommended):** enter `LastFM.ApiKey` and `LastFM.Secret` in the Navidrome configuration. An API key is free at [last.fm/api](https://www.last.fm/api/account/create). Without Last.fm there are no similar tracks. The mixes then consist of random tracks.
5. **Internet radio (optional):** add stations in the Navidrome web interface under “Radios”.
6. **Important:** if you use authentication at the reverse proxy (e.g. Authelia), every account still needs its **own Navidrome password**. Apps sign in with it.

### B2 – Audiobookshelf (optional)

1. Install Audiobookshelf, create a library of type **“Books”** and let it scan your audiobooks.
2. Make it reachable in the same way as Navidrome, e.g. `https://audiobooks.example.com`.
3. Create an account for each person.
4. For good metadata, choose the provider **“Audible.de”** (or the Audible store of your country) in the settings.
5. **Podcasts (optional):** create a second library of type **“Podcasts”**. You subscribe in Audiobookshelf or, with the server service, directly in Ohrregal.

### B3 – Server service (optional)

For requests, discover, browse, following series, podcast subscriptions, the notifications “audiobook/album ready” and the listening log. Without the service the app hides these areas. Requesting music only appears if the service has Ohrwurm or Lidarr configured. The setup with **Docker Compose** is described step by step in [Dienst/README.md](Dienst/README.md#einrichtung-mit-docker-empfohlen) (German). In short:

1. Take `docker-compose.yml` and `beispiel.env` from `Dienst/`, fill in the values (the README says where to find them) and run `docker compose up -d`.
2. In the reverse proxy of Audiobookshelf **and** Navidrome, forward the path `/wunsch-api/` to the service. Ohrregal looks for it at the Audiobookshelf address + `/wunsch-api`. If there is no Audiobookshelf, at the Navidrome address.
3. For notifications, provide the Apple push key (.p8) from [Part C, step C4](#c4--push-key-for-the-service).

---

## Part C – Build your own app

Needed if you want to distribute Ohrregal with **your** Apple account, for example to your family. You need:
- a **paid Apple Developer account** (99 € per year)
- a **GitHub account**. Building is free on GitHub, no Mac is needed.

### C1 – Take over the repository

1. **Fork** the repository on GitHub (“Fork” at the top right). Keep it **public**, otherwise the Mac runners on GitHub cost money.
2. In `project.yml`, change the line `PRODUCT_BUNDLE_IDENTIFIER: de.drdothouse.Ohrregal` to your own identifier, e.g. `com.myname.Ohrregal`. This is the only place in the code. Everything else is derived from it.

### C2 – Apple: create the App ID and the app

At [developer.apple.com](https://developer.apple.com/account):

1. **Membership details:** note the **Team ID** (10 characters).
2. **Certificates, Identifiers & Profiles → Identifiers → “+” → App IDs → App:**
   - Bundle ID **Explicit** with your identifier from C1
   - under Capabilities, tick **Push Notifications**
   - under **App Services**, tick **ShazamKit** (for identifying songs)
3. **Request CarPlay:** [developer.apple.com/contact/carplay](https://developer.apple.com/contact/carplay/), category **Audio**. Apple reviews this, and it can take a few days. Afterwards tick **“CarPlay Audio App”** on the App ID.
   - **Until the approval arrives**, delete the entry `com.apple.developer.carplay-audio` in `App/Ohrregal.entitlements`. Otherwise Apple rejects the upload.

In [App Store Connect](https://appstoreconnect.apple.com/apps): **“+” → New App**, platform iOS, your bundle ID, any SKU.

### C3 – Connect GitHub with Apple

1. App Store Connect → **Users and Access → Integrations → App Store Connect API → Team Keys** → create a new key with **“Admin”** access.
   - Note the **Issuer ID** and the **Key ID**.
   - Download the **.p8 file**. This works only once, so keep it safe.
2. In your GitHub fork: **Settings → Secrets and variables → Actions → New repository secret**, four of them:

| Name | Content |
|---|---|
| `APPLE_TEAM_ID` | Team ID from C2 |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_ID` | Key ID |
| `ASC_KEY_P8` | the complete content of the .p8 file, including `-----BEGIN PRIVATE KEY-----` and `-----END PRIVATE KEY-----` |

3. **Actions → TestFlight → Run workflow.** After about 5 minutes the app is at Apple, after another 5 to 15 minutes in TestFlight. From then on, every push to `main` that changes the app (`App/`, `Kern/`, `project.yml`) builds a new version automatically. The tests run before the upload; if one fails, nothing is uploaded.

### C4 – Push key for the service

Only if you run the server service with notifications:

1. developer.apple.com → **Keys → “+”**, name e.g. “Ohrregal Push”, tick **Apple Push Notifications service (APNs)**, environment **Sandbox & Production**.
2. Download the .p8 file (possible only once!) and note the **Key ID**.
3. Give the file, Key ID, Team ID and bundle ID to the service (see [Dienst/README.md](Dienst/README.md)).

This is a **different key** from the one in C3.

### C5 – Invite testers

App Store Connect → **Users and Access → “+”**:
- Role **“Marketing”**, access only to your app.
- After the person has accepted: in the app under **TestFlight → Internal Testing**, create a group (e.g. “Family”), turn on “Automatic Distribution” and add the person.
- Then continue with [Part A](#part-a--use-the-app).

### Common problems when building

| Message | Solution |
|---|---|
| “Entitlement … not found and could not be included in profile” | The capability (CarPlay, Push) is not ticked on the App ID (C2), or the CarPlay approval is still missing. |
| “maximum number of certificates” | Under Certificates, revoke the old entries “Created via API”. The workflow no longer creates new ones itself. |
| Upload rejected because of the SDK version | The workflow builds on `macos-26`. If Apple requires something newer, raise the runner in `.github/workflows/*.yml`. |
| TestFlight does not run after a push | Intended if only documentation, `TV/` or `Dienst/` changed. By hand: Actions → TestFlight → Run workflow. |

Building locally also works, with a Mac and Xcode: `brew install xcodegen`, `xcodegen`, `open Ohrregal.xcodeproj`.
