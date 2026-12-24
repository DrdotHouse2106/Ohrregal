# Ohrregal

[![Buy me a coffee](https://img.shields.io/badge/☕_Buy_me_a_coffee-PayPal-0070ba?style=for-the-badge&logo=paypal&logoColor=white)](https://paypal.me/DrdotHouse)

> [!TIP]
> **Testers wanted!** Want to try my apps before everyone else – on iPhone, Android, Fire TV, Android TV or LG webOS? Send a short e-mail to **tester.entwickler@zockerdb.de** with your name, your devices and the e-mail address of your Apple ID or Google account. I'll add you and let you know whenever there is a new app or version to test. Your details stay private and are only used for this.

Music, audiobooks and podcasts from your own servers in one iPhone app that feels like Apple Music. Plus an app for the TV.

- **Music** and internet radio from [Navidrome](https://www.navidrome.org/) (Subsonic / OpenSubsonic API)
- **Audiobooks, radio plays and podcasts** from [Audiobookshelf](https://www.audiobookshelf.org/)
- **CarPlay**, offline listening and recommendations based on your listening
- **TV:** a separate app for Fire TV and Android TV that the iPhone can control ([TV/LIESMICH.md](TV/LIESMICH.md), German)

Status: iPhone app 1.0 via TestFlight (App Store in preparation), TV app 0.1.x, server service 2.11. The running build is shown in TestFlight on the iPhone, under “Einstellungen” on the TV and at `/wunsch-api/status` for the service. Changes are listed in [CHANGELOG.md](CHANGELOG.md), the plan in [KONZEPT.md](KONZEPT.md) (both German). The app itself is in German.

Deutsche Version: [README.md](README.md)

## Features

**Music**
- Home with greeting and “For you”: your mix and a mix per favourite artist with cover collages. Plus quick picks, recently played, most played, not heard in a while, recently added and liked albums.
- Library, search, gapless player with queue, synced lyrics, likes, AirPlay and lock screen.
- Create and edit playlists on the phone (stored in Navidrome). Radio from any song.
- **Internet radio** with the stations from Navidrome.
- **Your own radio stations:** playlists whose name ends in “Radio” play endlessly shuffled under Radio.
- **Identify a song:** the iPhone listens briefly and names the track. If it is on your server you can play it or add it to your library, otherwise request it right away.
- **Request music** via Ohrwurm, your own music collection service on the server: search artists, see what is there and what is missing, request single songs, whole albums or everything missing, follow artists, new releases, wish list. If you run Lidarr instead, single albums are requested through it. Without either, the app shows none of this.

**Audiobooks**
- Continue listening, recently added, genres, libraries with search. **Progress bars and time left** on the cards, the audiobook page and in the player.
- Player with chapters, 15 s back and 30 s forward, speed 0.75× to 2×, sleep timer (also until the end of the chapter). Progress is synced with Audiobookshelf.
- **Sleep marks:** when you set the sleep timer and when it switches off, Ohrregal places a bookmark each. The next day the app asks where to continue: from “timer set”, 5 minutes before it switched off, or where you left off.
- **Next part of the series:** at the end of an audiobook Ohrregal offers the next part (also in CarPlay). It never starts by itself; with automatic downloads on, it is already on the iPhone.
- **Request audiobooks:** search Audible, detail page with sample, request a book or **follow a whole series**.
- **Discover** (based on your listening) and **browse** Audible categories, including radio plays.

**Podcasts**
- Subscribed podcasts from Audiobookshelf, new episodes with their state (new, started, played).
- Mark podcasts as favourites; “play all” plays the new episodes of your favourites one after another.
- With the server service: search and subscribe to podcasts.

**TV**
- A separate app for **Fire TV and Android TV** with music, audiobooks, podcasts and radio, for several people (“Who is listening?”).
- **From the iPhone to the TV:** the TV continues at the same position. It is set up by QR code from the iPhone, without typing on the remote.
- **Remote control:** the iPhone shows what is playing on the TV, controls play/pause, skipping and the position, and takes playback back to the iPhone.
- **Several TVs at once** (group): in rooms with more than one TV, all play the same thing at the same position.
- Installation and details: [TV/LIESMICH.md](TV/LIESMICH.md) (German).

**Everywhere**
- **CarPlay** with home, music and audiobooks.
- **Offline:** audiobooks you listen to are downloaded automatically (optionally Wi-Fi only). Albums and playlists on demand. Positions are kept offline and synced later.
- **Prepared content:** the home screen appears instantly from storage and is refreshed overnight.
- Notifications “audiobook ready” and “album ready”.
- **Listening statistics** (Start → profile → “Hörstatistik”): hours per week and month, most played artists, audiobooks and series, days in a row, year in review. Counted on the iPhone only, without a server.
- **What Ohrregal knows about me:** view and delete your listening log.

## Server service (optional)

Requests, discover, browse, series, podcast subscriptions, notifications and the listening log run through a small service next to Audiobookshelf and Navidrome. It fetches audiobooks via Prowlarr and SABnzbd and passes music requests on to Ohrwurm (or Lidarr). See [Dienst/README.md](Dienst/README.md) and [Dienst/API.md](Dienst/API.md) (German). Without it, music, audiobooks, podcasts, radio, CarPlay, the TV app, offline listening and the on-device mixes still work.

## Privacy

Credentials stay on the iPhone (passwords in the Keychain). The listening log only goes to your own server, is used for recommendations only and can be viewed and deleted in the app. Played tracks go to Last.fm via Navidrome only if you set that up there.

Full privacy policy: [DATENSCHUTZ.en.md](DATENSCHUTZ.en.md)

## Setup

Step-by-step guide (use the app, prepare servers, build your own app): **[EINRICHTUNG.en.md](EINRICHTUNG.en.md)**.

## Troubleshooting

- **“User name or password wrong” although it is correct:** enter only the domain as the address, without `/app`. The app removes a trailing space after the user name itself.
- **No “audiobook/album ready” notification:** tap **Profile → “Mitteilungen”** once; the message tells you the reason if it fails. Notifications for Ohrregal must be allowed in the iPhone settings.
- **“Entdecken” (discover) is missing or shows a hint:** the server was briefly unreachable or is still calculating. Pull down to reload.
- **Missing parts of a series do not arrive at once:** intended. The server downloads them at night.
- **A requested album opens “Noch nicht in Navidrome”:** Navidrome has not scanned it yet. Try again a little later.
- **Something behaves differently from this description:** check in TestFlight that the latest build is installed (turn on automatic updates). On the TV the app offers “Neue Version installieren” at the top.
- **The TV does not show up on the iPhone:** Ohrregal must be open on the TV and both must be in the same home network. If needed, type in the address the TV shows under “Einstellungen”.

## Build

GitHub builds and tests automatically (Actions tab), depending on what changed:

| Changed | Workflow | Result |
|---|---|---|
| `App/`, `Kern/`, `project.yml` | “Bauen und testen” and “TestFlight” | tests, then upload to TestFlight (only if the tests pass) |
| `TV/` | “TV-App” | tests, APK in the release “tv”, draft in the Amazon Appstore |
| `Dienst/` | “Dienst-Image” | tests, Docker image in the GitHub Container Registry |
| docs only | – | nothing |

Dependabot proposes new versions of the actions, the TV libraries and the Docker base image on Mondays. The iPhone app locally on a Mac:

```sh
brew install xcodegen
xcodegen          # creates Ohrregal.xcodeproj
open Ohrregal.xcodeproj
```

## License

[MIT](LICENSE) – free to use, including commercially, without warranty.
