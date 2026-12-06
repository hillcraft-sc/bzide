# Milestones

The source of truth for project progress: tick a milestone off when it is done, and check the repo itself rather than assuming.

- [x] **M1: Foundation.** Repo, package layout, API client with auth, Keychain storage, unit tests, integration test against the real server.
- [x] **M2: Playback engine.** Background audio, lock screen controls, interruptions, route changes, gapless, queue persistence, tested through a bare debug screen. Stress-test on a real device before moving on.
  - *Done 2026-10-11:* device checklist (`docs/BEHAVIOR.md`) passed, including media services reset. A real phone call resumed correctly on retest (one earlier failure not reproduced, see `docs/ISSUES.md`). Wired headphones passed on 2026-11-08. Async audio session activation was deferred to M6 (see `docs/ISSUES.md`).
- [x] **M3: Library UI.** Artists, albums, playlists, search, now playing.
  - *Done 2026-10-11:* plain, system-styled screens: Library and Search tabs, mini player, Now Playing, plus Random Mix, Play Next, repeat and play history. The Library device checklist in `docs/BEHAVIOR.md` passed in full.
- [x] **M4: Offline and caching.** Downloads, cover art cache, cellular transcoding settings.
  - *Done 2026-10-11:* per-connection streaming quality, background downloads of albums and playlists, cover art disk cache with covers kept for downloads. On device: the Downloads checklist, offline artwork, Wi-Fi to cellular handoff, and seeking within a transcoded stream on cellular all passed. Not separately confirmed: hearing the 96 kbps drop, changing quality mid-track, and searching Downloaded (added later).
- [x] **M5: CarPlay (simulator) and widgets.**
  - *Done 2026-10-24:* CarPlay used on real drives with no issues; the owner tested everything, including #27 (the car no longer starts the music on connecting). Widgets and controls in since #8. Follow-ups are their own issues (#28 CarPlay UX, #34 CarPlay Siri).
- [ ] **Audiobooks (Gitea #47).** Audiobookshelf: connect (password, API key or any single sign-on), a Music | Audiobooks switch, shelves, all books, search, book pages, a player with chapters, speed, skip, bookmarks and sleep timer, progress sync, downloads and offline listening.
  - *Built 2026-12-06,* package tests passing and the first device checks done (browsing, playing, bookmarks). Still to do: the Audiobooks device checklist in `docs/BEHAVIOR.md`, and the open items in `docs/ISSUES.md`. Not in this version: CarPlay, Siri and widgets for books, podcasts.
- [ ] **macOS app (Gitea #48).** A native macOS target (not Catalyst) sharing `NavidromeCore`. Steps: (1) the core builds and tests on macOS; (2) a Mac app that signs in, browses and plays, with media keys and Now Playing; (3) the Mac layout (sidebar, menu bar, shortcuts, mini player); (4) queue, downloads, audiobooks, radio and the visualizer; (5) Mac extras; (6) docs, privacy, signing.
  - *Step 1 done 2026-12-06:* the package declares macOS 27 and its 1,298 tests pass there (1,302 on iOS; the 4 that parse `AVAudioSession` notifications are iOS-only). `SystemAudioSession` is an empty stand-in on Mac, which has no audio session.
  - *Step 2 built 2026-12-06:* target `BzideMac` (folder `BzideMac/`, `Config/BzideMac.entitlements`: App Sandbox and outgoing network, bundle ID `com.erichebert.musicapp.mac`). Signs in (password or API key, saved in the Keychain), browses Artists, Newest, Recently Played, Random and Favorites, plays an album (double-click a song, Play, Shuffle), a player bar, a Playback menu (space, ⌘P, ⌘←, ⌘→) and the media keys and Control Center through `MacNowPlaying`. Not yet: artwork, search, queue screen, downloads, audiobooks, radio and settings (it uses the default streaming settings). Owner checked it on a Mac 2026-12-06: all of the macOS checklist passed.
  - *Step 3 started 2026-12-06:* artwork (`MacArtworkCache`: memory, then `CoverArtStore` on disk in Caches, then the server over a private session; covers in lists, the album page, the player bar and Control Center).
- [ ] **M6: Daily-drive period.** Fix issues from `docs/ISSUES.md`.
- [ ] **Later:** web client, then Android client, ported from `docs/BEHAVIOR.md`.
