# App Store listing

The text for Bzide's App Store page, to paste into App Store Connect. Keep it
true to `USER-GUIDE.md` and `PRIVACY.md`: change it when they change. Limits
are Apple's.

## Name (23 of 30)

Bzide: Navidrome Player

Putting "Navidrome" in the name helps search, but ties the name to another
project. Plain "Bzide" is the safer alternative.

## Subtitle (26 of 30)

Music from your own server

## Promotional text (146 of 170)

Editable without a new review.

Your Navidrome library, done right: gapless playback, offline downloads, real CarPlay, widgets, lyrics and radio. No server yet? Tap Try the Demo.

## Keywords (86 of 100)

Comma-separated, no spaces. The name and subtitle are indexed already, so
"navidrome", "music", "server" and "player" are left out.

subsonic,opensubsonic,self-hosted,streaming,gapless,flac,lyrics,radio,scrobble,offline

## Description (2,105 of 4,000)

Bzide is a music player for your own Navidrome server. Your library, your files, no subscription, with playback built to just work.

NO SERVER YET? Tap Try the Demo on the sign-in screen to explore a sample library hosted by the Navidrome project. No account needed.

PLAYBACK YOU CAN TRUST
• Keeps playing with the screen locked and in the background
• Gapless playback; the next song is ready before the current one ends
• Recovers when you move between Wi-Fi and cellular or lose signal for a moment
• Pauses properly for calls, Siri and unplugged headphones
• Your queue and place are saved, so it picks up where you left off
• Continue a queue you started on another device

BUILT FOR THE CAR AND THE LOCK SCREEN
• CarPlay with Recents, your Library, Radio and downloads
• Home Screen and Lock Screen widgets, plus a Control Center button to favorite the song playing
• Siri (with Apple Intelligence): "Play Miles Davis in Bzide"
• Full lock screen and Control Center controls

OFFLINE
• Download albums, playlists or single songs
• Downloaded playlists stay up to date
• Choose streaming and download quality separately for Wi-Fi and cellular

YOUR LIBRARY, YOUR WAY
• Artists, albums, genres, playlists and fast search with filters
• Favorites and ratings that sync with your server
• Random Mix, Mix My Cuts (your best-rated songs) and endless Spin Off from any song or artist
• Sleep timer and ten-band equalizer
• Synced, word-by-word lyrics
• Internet radio, with Spin the Dial to discover stations
• A full-screen music visualizer with twelve styles that moves to the beat
• Themes: Catppuccin, Gruvbox, Nord, Dracula, Tokyo Night, and your choice of accent color

PRIVATE BY DESIGN
• Your login stays in the iPhone's Keychain, and your password is never sent. Sign in with an API key if your server supports it.
• No ads, no tracking, no analytics
• Anything that talks to another service (lyrics lookup, station search and so on) is off until you turn it on

Bzide works with Navidrome and other Subsonic-compatible servers. It is not affiliated with Navidrome. The source code is available under the GPL-3.0 license.

## Before pasting

- The last sentence ("The source code is available…") is only true once the
  repository is public. Leave it out until then.
- "Other Subsonic-compatible servers": CLAUDE.md targets Navidrome and
  OpenSubsonic. Say "OpenSubsonic-compatible" if that's safer.
- Screenshots matter as much as the text. Lead with CarPlay.
- iPhone audiobook screenshots (`08-books`, `09-book-player`): `scripts/screenshots.sh` takes them when `SCREENSHOT_BOOKS_SERVER`, `SCREENSHOT_BOOKS_USER` and `SCREENSHOT_BOOKS_PASSWORD` are set. Use a throwaway Audiobookshelf (Docker, `ghcr.io/advplyr/audiobookshelf`, reachable from the Simulator as `http://127.0.0.1:<port>`) with public-domain LibriVox recordings and Wikimedia Commons covers (taken 2026-12-06 with The Time Machine, Alice's Adventures in Wonderland and The War of the Worlds), never a real library.
- Screenshot library (2026-12-09, after App Review rejected the Mac app under 5.2.1 for third-party album covers): all screenshots come from a made-up library, never Navidrome's demo server. `scripts/demo-library/` generates it (invented artists and albums, synthesized music, drawn covers, one synced `.lrc` lyric): `python build.py <folder>` (needs numpy and Pillow in a venv, and ffmpeg), then a throwaway Navidrome (Docker, `deluan/navidrome`, the folder mounted read-only on `/music`, bound to `127.0.0.1:4540`) scans it. Give it some play history through the Subsonic API (`scrobble` with `time`, `star`, `setRating`) or Recently Played and Spin It Back are empty. The scripts' album ids are from that library; a rebuilt one may need new ids. Clear Bzide and the Simulator's keychain first (`simctl uninstall`, `simctl keychain <id> reset`), or a Simulator that is still signed in to another server ignores `SCREENSHOT_SERVER` and shoots its old library.
- Mac screenshots: `scripts/mac-screenshots.sh <folder>` (that server, a separate copy of the app, so your own is untouched) takes seven at 2880 x 1800, one of the Mac App Store's sizes, and writes the headline versions to `<folder>/upload`.

## What's New

### Version 1.2

Short version:

New: audiobooks. Connect your Audiobookshelf server and listen in Bzide, on the lock screen, in CarPlay and with Siri.

Full version:

**Audiobooks**
Bzide now plays audiobooks from your own Audiobookshelf server, next to your music. Switch between Music and Audiobooks at the top of the library, or use Bzide with only an Audiobookshelf server and no music server at all.
- Browse Listen Now, All Books, Authors and Series, and search
- Chapters, bookmarks, a sleep timer and playback speed
- Your place is saved and synced with Audiobookshelf, so you pick up where you left off on any device
- Download books for offline listening
- Skip buttons on the lock screen, a book on the Now Playing widget, an Audiobooks tab in CarPlay, and Siri to play a book or carry on with it
- Sign in with a password, an API key or single sign-on

**Also new**
- The Shelf: albums you own but have never played
- Stats for Nerds in Settings, with charts in your theme's colors
- Skip back and forward 10 seconds on Now Playing
- CarPlay: choose the tab order in Settings > CarPlay > Tab Order

Audiobooks are optional. Bzide still works with just a Navidrome server, and nothing changes until you connect Audiobookshelf.

### Version 1.1

Short version:

New: Try the Demo. No Navidrome server yet? Tap Try the Demo on the sign-in screen to explore Bzide with a sample library.

Full version:

**Try the Demo**
Don't have a Navidrome server yet? Tap **Try the Demo** on the sign-in screen to explore Bzide with a sample library hosted by the Navidrome project. No account needed. Play music, try the visualizer, lyrics, the equalizer and the themes, then sign out and connect your own server whenever you're ready.

The demo library is shared with everyone who tries it, so favorites, ratings and playlists you change are visible to others.

Bzide's source code is now open under the GPL-3.0 license.

### Review notes

Tap **Try the Demo** on the sign-in screen. No credentials needed. Audiobooks need an Audiobookshelf server and are optional; the demo covers everything else.

Mac, added after App Review asked twice (2026-12-09 and 2026-12-30) about WeatherKit's attribution (5.2.5) and the location entitlement (2.4.5(i)). Keep it in the Notes field, with the recording attached:

WeatherKit and location are used by one optional feature, the Weather (Live) visualizer. It is off by default. To see it:
1. Click Try the Demo Server on the sign-in screen and play any song.
2. Choose Bzide > Settings > Visualizer. Under Weather (Live), turn on Live Weather. Leave Source on Apple Weather and Use My Location on.
3. In the player's More (...) menu, choose Visualizer, then pick Weather (Live) from the style menu at the top. macOS asks for location; allow it.
4. The Apple Weather trademark and the "Legal" link appear at the bottom of the visualizer (bottom left on the Mac), and in the Weather Data row of the settings in step 2. The link opens Apple's legal attribution page.

The com.apple.security.personal-information.location entitlement is used only for step 3, to get the weather where the user is. The location is rounded to about a kilometer, sent only to the chosen weather service, and not stored. Without location access, the user can type a place in the same settings.

### Release together

Version 1.1 goes out with the public repository, the GitHub mirror and the
updated Navidrome catalog entry. The "source code is open" lines in the
description and above are true only once the repository is public.
