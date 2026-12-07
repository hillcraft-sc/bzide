# Bzide User Guide

Bzide plays the music on your own Navidrome (or other Subsonic) server. This guide walks through everything it does, from signing in to widgets and CarPlay. It's also in the app, under Settings > Help.

## Getting started

### What you need

Bzide plays from your own servers: **music** from a Navidrome (or other Subsonic-compatible) server, **audiobooks** from an Audiobookshelf server. You need at least one. Only audiobooks? That works: see "Using Bzide for audiobooks only" below.

- **A music server** running Navidrome or another Subsonic-compatible server, with your music on it.
- **Its address**, the one you'd type into a web browser to reach it, such as `https://music.example.com`. Ask whoever runs the server if you're not sure.
- **Your username and password** for that server. Or, if your server offers them, an **API key** from its settings.

### Signing in

1. Open Bzide. It asks what to connect: **Music** or **Audiobooks**. Tap **Music**; the sign-in screen appears.
2. Type the server's full address, starting with `https://` (or `http://`).
3. Choose **Password** and enter your username and password, or choose **API Key** and paste a key from your server's settings.
4. Tap **Sign in**.

Your login is saved securely on this iPhone, so you only do this once. If the address starts with `http://` and isn't on your home network, Bzide warns you: that connection isn't encrypted, so use `https://` if your server supports it.

**Tip:** an API key is the most private option. Your password never touches the phone.

**No server yet?** Tap **Try the Demo** under the sign-in form. It signs you in to a sample library hosted by the Navidrome project, so you can see how Bzide plays, searches and looks before setting up your own. The demo is shared with everyone who tries it: favorites, ratings and playlists you change are seen by others, and your queue and plays aren't saved to it. To switch to your own server, go to **Settings > Sign Out**, then sign in as usual.

### Using Bzide for audiobooks only

On the first screen, tap **Audiobooks** and sign in to your Audiobookshelf server (see Audiobooks, Connecting). You don't need a music server. Bzide opens to your audiobooks, with the usual Library and Search tabs, the mini player and Now Playing. Settings is shorter: Appearance, Audiobooks, Download over Cellular, Help, Privacy and About.

The **Music | Audiobooks** switch is still there. On Music it says **Connect a Music Server**; tap it (or use Settings > **Connect a Music Server**) and sign in as in "Signing in" above, and the whole music app appears, with your audiobooks as they were. Music can be added at any time, and signing out of music leaves the audiobooks connected. To start over, go to Settings > Audiobooks > **Disconnect**, which returns you to the first screen.

## Finding your way around

Bzide has two tabs at the bottom:

- **Library:** your music, organized (and, once you've connected an Audiobookshelf server, a **Music | Audiobooks** switch at the top, see Audiobooks): Artists, Albums, Playlists, Favorites, Genres, Radio, Downloaded, History and Wishlist, plus quick ways to start music (Random Mix, Mix My Cuts, Spin the Dial).
- **Search:** find anything by name. Before you type, it shows your genres as colored tiles.

Above the tabs sits the **mini player**: what's playing, with play/pause and next. Tap it to open **Now Playing**, the full-screen player with the cover, controls, and your queue. Swipe it down or tap the arrow to close it.

**Settings** is the gear (or your profile picture) at the top of Library.

## Playing music

- **Tap a song** to play its album or playlist from that song.
- **Play** and **Shuffle** buttons at the top of an album, playlist, genre or Favorites start them in order or shuffled.
- **Long-press** almost anything (a song, album, artist, playlist, genre) for a menu: **Play**, **Shuffle**, **Play Next** (right after the current song), **Add to Queue** (at the end), **Add to Playlist…**, **Download**, **Favorite**, **Rate**, and **Go to Album** or **Go to Artist**.
- **Random Mix** (top of Library) plays 50 random songs from your library.
- **Mix My Cuts** plays the songs you've rated Love or Like, or 3 stars and up (and your favorites), shuffled, without end.
- **Spin Off** (in a song's or artist's long-press menu, or Now Playing's ••• menu) plays endless music that grows from a song or artist: similar songs if your server knows them, otherwise songs from the same genre.

### Now Playing

- **Controls:** previous, skip back, play/pause, skip forward and next. **Shuffle** and **Repeat** are in the **Queue** heading, below. Previous restarts the song if it has played for more than 3 seconds; tap again to go back a song.
- **The progress bar:** drag it to jump to any point.
- **Skip Back 10 Seconds and Skip Forward 10 Seconds:** the round arrow buttons on either side of Play. Skipping forward in the last 10 seconds of a song goes to the next song. Not shown for a radio station.
- **The row of buttons** under the controls: the **heart** (favorite), the **rating**, **AirPlay** (choose speakers, headphones or a TV), **Lyrics**, and the **visualizer**.
- **The status line** shows whether it's playing, and the song's format and quality. Tap the quality to hide it.
- **The moon** (top right) is the **sleep timer**: 15, 30 or 45 minutes, 1 hour, or End of Song. The music fades out and pauses.
- **The ••• menu:** Spin Off, Song Info, Album Info, Equalizer, Go to Album, Go to Artist, and Save Queue as Playlist.

### The queue

The list under the controls in Now Playing is your **queue**: the current song, then what's coming up.

- **Tap** a song to jump to it.
- **Swipe left** on an upcoming song to remove it.
- **Long-press and drag** to move it.
- **Long-press** for Song Info, Go to Album and Go to Artist.
- **Clear Up Next** removes everything after the current song.
- **Save Queue as Playlist** (••• menu) keeps it for later.

Your queue is saved, so after closing Bzide it's waiting where you left off, paused.

**Continue on another device.** Bzide also saves your queue on your server. When you open Bzide on another iPhone or iPad, or come back after listening in another app that uses your server's queue (such as Feishin), a banner asks **Continue “<song>”?**: tap **Continue** to pick up from that song and spot, or **Not Now** to keep what's here. Radio stations aren't saved. To turn it off: **Settings > Playback > Sync Queue with Server**.

### Keep the music going

Turn on **Settings > Playback > Keep Spinning**, and when a queue reaches its last song, Bzide carries on with similar music instead of stopping.

## Favorites and ratings

- **Favorites:** tap the heart on a song, album or artist (in Now Playing, or its long-press menu). They're saved on your server, so they show in your other apps too. Library > **Favorites** lists them all.
- **Ratings:** rate a song, album or artist **Meh** 😩, **Like** 👌 or **Love** 😈. Choose the same rating again to clear it. Ratings drive Mix My Cuts, and Meh songs are left out of the mixes (unless you turn on Settings > Playback > Include Meh Songs).
- **Prefer stars?** Turn off **Settings > Ratings > Use Simplified Rating** to rate 1 to 5 stars, as in Navidrome. The Rate menu then shows a row of five stars: tap one to set it, tap it again or choose **Clear Rating** to clear it. Your server keeps the same ratings either way: Meh, Like and Love are saved as 1, 3 and 5 stars, and 1–2 stars count as Meh in the mixes (Include 1–2 Star Songs).

Favorited and rated songs show a small heart, and a face or their stars (such as 4★), in song lists.

## Searching and browsing

- **Search** finds artists, albums and songs as you type. Use the bar at the top (All, Artists, Albums, Songs) to narrow it down.
- **The funnel** filters by rating, favorites, or what's downloaded. With a filter on and nothing typed, Search lists everything in your library that matches.
- **Genres:** tap a genre tile to see its albums, or long-press it to play the whole genre.
- **History** (in Library) lists what you've played on this iPhone, by day. Filter by text or dates; set how long it's kept in Settings > Play History.
- **Make Library yours:** tap **Edit** (top of Library) to show, hide and reorder what's there, including the rows of covers at the top: Recently Added, Recently Played, and Spin It Back (albums you love but haven't played in a while). They start collapsed: tap a heading to open it.
- **The Shelf** (a row at the top of Library) suggests albums you own but have never played, a few each day. It uses the play counts your server keeps and what's in History on this iPhone; if your server doesn't report plays, the row stays empty. To include albums you haven't played for a while too, turn on **Include Albums Not Played in Years** in Settings > The Shelf and choose how many years.
- **Stats for Nerds:** Settings > **Stats for Nerds** shows your library (songs, albums, artists, total length) and your listening (plays, time listened this week and in the last 30 days, your busiest time of day) with charts of plays per day and by time of day, and your top artists and albums. It counts plays from History on this iPhone. Turn on **Include Server Play Counts** at the bottom to use your server's counts, which cover every app and all time, for the play total and the top lists.

## Playlists

- **Add to a playlist:** long-press a song, album, artist or playlist and choose **Add to Playlist…**. Pick a playlist, or **New Playlist**. Songs already in the playlist aren't added twice.
- **Save the queue** as a playlist from Now Playing's ••• menu.
- **Rename, share or delete** one of your playlists: long-press it in Playlists, or use the **•••** menu on its page. **Share Playlist** makes it public, so everyone with an account on your server can see and play it (tap again to stop sharing). **Delete Playlist…** asks first; the songs stay in your library.
- **Remove a song** from one of your playlists: on the playlist's page, swipe the song left, or long-press it and choose **Remove from Playlist**. It only leaves that playlist.
- **Reorder songs:** on the playlist's page, long-press a song and drag it to a new place.
- Playlists are saved on your server, so they're in your other apps too. Playlists other people shared with you can be played but not changed.

## Downloads and offline listening

1. Long-press an album, playlist or song and choose **Download**.
2. Watch progress in Library > **Downloaded**.
3. Downloaded music plays from the phone, with or without a connection, and stays there until you remove it.

- **Downloaded playlists stay up to date:** add a song to the playlist (in any app) and Bzide downloads it too.
- **Quality and data:** Settings > Downloads > **Download Quality** (Original, or smaller files), and **Download over Cellular** (off by default, so downloads wait for Wi-Fi).
- **Streaming quality:** Settings > Streaming Quality, one for Wi-Fi and one for Cellular. Lower qualities use less data; Original is best.
- **Space:** Settings > Downloads shows the space used, and **Remove All Downloads**. To remove one, long-press it and choose **Remove Download**.

## Radio

- **Your stations:** Library > **Radio** lists the internet radio stations saved on your server. Tap one to play it.
- **Add a station:** tap **+**, then enter a name and the stream's address. It's saved on your server (if you're its admin) or on this iPhone.
- **Find stations online:** turn on **Settings > Radio > Find Stations Online**, then tap the magnifying glass in Radio to search thousands of stations by name, country or genre. Tap **+** on a station to save it.
- **Station Info:** tap the info button in Now Playing for a station's details: country, genre, quality and website.

### Spin the Dial

**Spin the Dial** (in Library) tunes to a random station you'll probably like, based on what you listen to. Tap **Next** while it plays to spin again. If you like one, tap **Save Station**. Settings > Spin the Dial chooses how it picks, and can limit it to your country, chosen genres, or a minimum quality. It needs Find Stations Online.

### What's playing on the station

When a station announces the song it's playing:

- If the song is in your library, Now Playing shows **In Your Library**. Tap it to play your copy or open the album.
- If it isn't, tap **Tag Song** to remember it. It goes on your **Wishlist** (Library > Wishlist), under Found on Radio, which marks the ones that show up in your library later.
- With **Settings > Radio > Look Up Songs Online** on, Bzide also shows the song's album cover and details.

## Lyrics

Tap the **speech bubble** in Now Playing.

- **Synced lyrics** follow along, the current line lit up word by word. Tap a line to jump the song there.
- **Out of step?** Tap the **timer** button (top right) to show them earlier or later. The fix is remembered for that song.
- **No lyrics?** If your server doesn't have them, turn on **Settings > Lyrics > Find Lyrics Online** to look them up on LRCLIB, a free lyrics database.
- **Wrong version?** Turn on **Settings > Lyrics > Wrong Lyrics Button**. Then, for lyrics from LRCLIB, tap **Wrong lyrics?** to try the next match, or stop using LRCLIB for that song. Your choice is remembered, and the button turns your accent color while a changed version shows.

**For server owners:** with Navidrome 0.63 or later, install the [Navidrome Lyrics Plugin](https://github.com/J0R6IT0/navidrome-lyrics-plugin) (nd-lyrics). The server then finds lyrics online itself, for every app, and Bzide shows them with no setup.

## The visualizer

Tap the **waveform** in Now Playing for a full-screen visualizer that moves with the music. **Swipe** left or right, or tap its name at the top, to change the style: Bars, Waveform, Plasma, Polygraph, Groove, Living Cover, Tapestry, Storm, Weather (Live), Chrome, Spectrum and Violent Sphere. Choose colors from the same menu.

- **Weather (Live)** can show the real weather where you are. Turn on **Settings > Weather (Live) > Live Weather**.
- The visualizer works for songs on this iPhone. It isn't available for radio stations or over AirPlay.
- **Prefer less motion?** With Reduce Motion on (iPhone Settings > Accessibility > Motion), the visualizer asks before it starts. To hide it completely, turn off **Settings > Visualizer**.

## The equalizer

**Settings > Equalizer** (or Now Playing's ••• menu) shapes the sound: turn it on, then choose a preset (Bass Boost, Vocal, Rock, Late Night…) or move the ten bands yourself.

- It works for songs played on this iPhone's speaker, headphones and Bluetooth.
- It can't change **radio stations** or **AirPlay**, whose audio doesn't pass through the app.
- Now Playing's status line says **EQ** while you're hearing it, and **EQ unavailable** when what's playing can't be equalized.

## Artists

An artist's page shows their picture, a short biography and their albums. Turn on **Settings > Artists > Look Up Artists Online** for a longer biography from Wikipedia, and the albums, singles and live releases you don't have yet (under **Not Owned**; tap one to see it on MusicBrainz).

- **Similar Artists** at the bottom of an artist's page lists artists like them (from your server, usually via Last.fm). Tap one you have to open their page; tap one with an arrow, which isn't in your library, to look them up on MusicBrainz.
- **Your Wishlist** (Library > Wishlist) keeps what you'd like to get, in sections:
  - **Found on Radio:** songs you tagged while a station played them.
  - **Missing Songs:** on an album you only partly have, tap ••• > **Add Missing Songs to Wishlist** (needs Look Up Artists Online, which knows the song titles).
  - **Albums:** long-press an album under **Not Owned** > **Add to Wishlist**.
  - **Artists:** long-press an artist with an arrow under **Similar Artists** > **Add to Wishlist**.

  Bzide checks your library for each one: anything that turns up there is marked, and tapping it plays it or opens it. Swipe to remove one, or turn on **Settings > Wishlist > Remove Found Items** to have them leave by themselves once they're in your library.

  To **buy** something on your Wishlist, long-press it and choose **Buy**: Apple Music, Bandcamp, Qobuz or Amazon opens its search for it. To choose the stores, or hide Buy altogether, go to **Settings > Wishlist** (**Show Buy Menu**, and a switch for each store). To **share** the list, tap the share button at the top: as text, or as a CSV file for a spreadsheet.
- **Albums you don't have all of** are marked in the artist's album list: **Missing tracks** when there's a gap in the track numbers, or **9 of 12 tracks** when the full count is known. The album's page says how many you have, and its **Album Info** has **View on MusicBrainz** to see the full track list. With Look Up Artists Online on, the album's page also lists the songs you're missing under **Missing Tracks**, below its songs: tap it to open the list, and long-press a song to add it to your Wishlist. Bzide can always spot gaps; to catch tracks missing from the end, turn on Look Up Artists Online, which gets each album's full track count from MusicBrainz. Deluxe editions don't count against a standard album. To do this, Bzide reads each of an artist's albums from your server the first time you open them; to save data, turn off **Settings > Artists > Mark Incomplete Albums**.

## Make it yours

- **Themes:** Settings > Appearance > **Theme**. Pick System (follows your iPhone), Light, Dark, or a color theme: Catppuccin, Gruvbox, Nord, Dracula or Tokyo Night. Then choose an **Accent** color. Each theme family remembers its own accent.
- **Profile picture:** Settings > Profile. Choose a photo, a contact card, or Gravatar. It replaces the Settings gear.
- **Library layout:** tap **Edit** at the top of Library.

## Widgets, controls and shortcuts

- **Widgets:** long-press your Home Screen, tap **Edit > Add Widget**, and search for Bzide.
  - **Now Playing:** what's playing, with play/pause (and previous, next and favorite on the medium size).
  - **Shortcuts:** Continue, Random Mix, Mix My Cuts and Favorite, without opening the app.
  - Both follow your Bzide theme.
  - **With an audiobook playing,** Now Playing shows the book (title, author and cover) with skip back and skip forward on the medium size, using the skip lengths you chose in Settings > Audiobooks > Listening, and no favorite heart. Tapping it opens the book's player. It works with only Audiobookshelf connected, too. Shortcuts and the Favorite Song control are for music.
- **Favorite Song control:** add it to Control Center, or to the Lock Screen in place of the flashlight or camera (Lock Screen > Customize). It hearts the song playing.
- **Quick actions:** long-press the Bzide icon for Continue, Random Mix, Mix My Cuts and Search.
- **Siri** (with Apple Intelligence): say "Play [an artist, album or playlist] in Bzide", "Shuffle [something] in Bzide", "Add this to my [playlist] in Bzide", or "Favorite this song in Bzide". "Play music in Bzide" carries on with what you were listening to, or starts a Random Mix; "Play Random Mix in Bzide" works too. This works in CarPlay as well. For audiobooks: "Play [a book] in Bzide" (or "Play the audiobook [a book] in Bzide"), and "Continue my audiobook in Bzide". With only an Audiobookshelf server connected, "Play music in Bzide" carries on with your book.

## CarPlay

Connect to CarPlay and open Bzide. The tabs are **Recents** (albums you've played lately), **Library** and **Radio**, then **Audiobooks** if you've connected an Audiobookshelf server. A car shows only as many tabs as it has room for, from the first. To change which come first, go to **Settings > CarPlay > Tab Order** and drag (Reset Order puts them back).

- **Library** starts with buttons for **Random Mix** and **Mix My Cuts**, then your **Top Rated** albums, then buttons for **Artists**, **Albums**, **Playlists**, **Favorites**, **Genres** and **Downloaded** (downloaded music plays even without a signal).
- Lists start with **Shuffle**.
- **Now Playing** has shuffle and repeat, a heart to favorite the song, **•••** to Spin Off from the song or its artist, and the **list** button at the top right to see what's next and jump to a song. Tap the album's name to open it.
- While you're driving, CarPlay shortens long lists for safety; Shuffle, the mixes and Top Rated are the quickest ways to music then.

- **Audiobooks** shows Continue Listening and your other shelves, then **All Books**, **Authors**, **Series** and **Downloaded**. Choose a book and it plays from where you left off. With only Audiobookshelf connected, Audiobooks is the only tab. On Now Playing, the **chapters** button (top right) lists the chapters to jump to, and the **speed** button steps through the speeds from Settings. Books you've downloaded play without a signal.
- **Getting in the car doesn't start the music** unless you want it to. Some cars tell the music or audiobook app to play as soon as they connect; Bzide ignores that, and plays when you press play. To let the car start Bzide where you left off, turn on **Settings > CarPlay > Play When CarPlay Connects**. It covers car stereos connected by Bluetooth too.

## Bzide on the Mac

Bzide for the Mac plays the same libraries with a Mac layout. It has everything the iPhone app has except CarPlay, the Lock Screen, widgets and Siri shortcuts.

- **Signing in:** the Mac keeps its own login and settings, separate from your iPhone's. Sign in as in "Signing in", with a Navidrome server, or with only an Audiobookshelf server.
- **Sidebar:** Library (Home, Albums, Artists, Favorites, Genres, Recently Played), Mixes (Random Mix, Mix My Cuts, Spin the Dial), Discover (Radio, Downloads, Wishlist), Audiobooks (once connected), and your Playlists. **Home** shows Recently Added, Recently Played, Spin It Back and The Shelf; use **Shelves** in its toolbar to choose which show. Search is at the top of the sidebar.
- **Player bar:** along the bottom: shuffle, previous, play/pause, next and repeat; the song with its heart and a position slider; then a volume slider (Bzide's own level, on top of the Mac's volume), the song's "…" menu, Lyrics, Up Next and AirPlay. Click the cover to open the full player screen.
- **Mini Player:** Window > **Mini Player** is a small player that stays on top of other windows.
- **Keyboard:** the space bar plays and pauses (not while you're typing). In the **Controls** menu: Play/Pause (⌘P), Next (⌘→), Previous (⌘←) and Go to Search (⌘F).
- **Radio:** **Find Stations…** searches Radio Browser (after you turn on Find Stations Online in Settings > Radio). **+** adds a station by hand, and double-click or right-click a station to play, edit, delete or see its info.
- **Settings:** Bzide > Settings (⌘,). The tabs follow the iPhone's: General (which includes **Appearance**), Playback, Library, Downloads, Lyrics, Radio, Visualizer, Equalizer, Wishlist, Data, Audiobooks and Help.
- **Themes:** Settings > General > **Appearance** has the same themes and accents as the iPhone, applied to the window, sidebar and bars.

## Audiobooks

Bzide can also play the audiobooks on your own **Audiobookshelf** server. This is optional: until you connect one, nothing about it shows.

### Connecting

1. Go to Settings > **Audiobooks**.
2. Type your Audiobookshelf server's address and tap **Continue**. Bzide asks the server how it signs people in, and shows only what it offers: a **Password** or **API Key** form, and/or a single sign-on button named by your server (for example "Login with authentik").
3. Sign in. A single sign-on opens your identity provider's own page in Apple's sign-in sheet; Bzide never sees your password there.

**Single sign-on needs one setting on the server:** an Audiobookshelf admin must add `bzide://oauth` to **Allowed Mobile Redirect URIs** (Settings > Authentication > OpenID Connect). Without it, sign-in stops with a message that says so.

Your login is kept in the iPhone's Keychain, like your music server's. **Disconnect** (same screen) forgets it and removes books you downloaded to this iPhone; your books and places stay on the server.

### Listening

- At the top of Library, choose **Audiobooks**. You get **Continue Listening**, **Recently Added** and the server's other shelves, **All Books** (sort by title, author, recently added or length; tap the same sort again to flip it), **Authors**, **Series** (a series' books are in series order). The Settings button is there as in the music Library. The **Search** tab follows the same switch: with Audiobooks chosen it searches your books and authors.
- Tap a book to see its details, then **Play** (or **Resume**). The mini player and Now Playing work for the book: chapters, skip back and forward, and a **speed** from 0.5× to 3×, which Bzide remembers.
- Bzide keeps your place on the server as you listen, so Audiobookshelf's web page and apps show it, and picks up wherever you left off in any of them. Listening without a connection is saved and sent later.
- **Chapters and bookmarks:** the list button in Now Playing opens them. **Add Bookmark** saves the place, named for the chapter; tap a bookmark to play from it, swipe to delete, long-press to rename. Bookmarks are on the server, so other apps see them. Made without a connection, a bookmark waits on the iPhone (marked with a crossed-out cloud) and is sent when you're back online.
- **Skip lengths and speed:** Settings > Audiobooks > **Listening** sets how far Skip Back (10 to 60 seconds) and Skip Forward (10 to 90) jump, in the player and on the lock screen, and the speed.
- **Sleep timer:** the moon button offers 15, 30, 45 minutes, 1 hour, or **End of Chapter**.
- Starting a book pauses your music (the queue stays), and starting music pauses the book where it was. The lock screen shows the chapter and cover, with skip back, skip forward and speed.
- Siri can play a book or carry on with it, but not bookmark, change the speed or skip chapters by voice yet.

### Offline

Open a book and tap **Download**. It saves on this iPhone, with its cover (Settings > Downloads > **Download over Cellular** applies), and plays without a connection. **Library > Audiobooks > Downloaded** lists saved books and opens them even when the server can't be reached. Swipe a book to remove it, or tap **Remove Download** on its page.

## Your account

- **Sign out:** Settings > Sign Out. Bzide goes back to its default settings (including the System theme) until you sign in again. When you sign back in, your settings, history, queue and downloads are all as you left them.
- **Switching to another account:** Bzide asks first. Each account keeps its own settings, history and queue, and they come back when it signs in again. Downloads are removed, as they belong to the other server.
- **Same server, different address** (say, your home network instead of the internet): choose **Same Server, Keep Everything** when asked.
- **Back up and restore:** Settings > Backup > **Back Up Bzide Data** saves your settings, Wishlist, stations saved on this iPhone and (with **Include Play History** on) your play history in one file, wherever you choose in Files. On a new iPhone or iPad, sign in, then tap **Restore from Backup** and pick the file: it replaces what's there with the backup. The file isn't encrypted, and never has your login or server address in it.
- **Start over:** Settings > **Restore Default Settings** puts every setting back as it was, keeping your downloads, history and favorites.

## Privacy

Bzide has no ads, no tracking and no accounts of its own. Your music and listening go only to your server, and every outside service is off until you turn it on. Settings > **Privacy** explains exactly what goes where.

- **Scrobbling:** Bzide tells your server what you play (for play counts, and Last.fm or ListenBrainz if you've linked them on your server). Turn it off in Settings > Scrobbling > **Send Plays to Server**.

## Troubleshooting

- **Can't sign in:** check the address (with `https://` or `http://`, and any port such as `:4533`) by opening it in Safari. Check the username and password on your server's website. If your server refuses passwords, use an API key.
- **A station won't play:** some stations give a playlist file over plain `http://`, which iPhones won't load. Use the station's direct stream address instead.
- **No lyrics:** turn on Settings > Lyrics > Find Lyrics Online, or ask your server's admin about the lyrics plugin (see Lyrics).
- **The lyrics are for a different version:** turn on the Wrong Lyrics Button (see Lyrics).
- **Spin Off says similar songs aren't available:** your server needs a music-information service (in Navidrome, Last.fm) for similar songs. Bzide plays songs from the same genre instead.
- **"EQ unavailable" or no visualizer:** you're playing radio or using AirPlay. Both work for songs on the iPhone, headphones and Bluetooth.
- **Audiobook sign-in says the return address isn't allowed:** ask the Audiobookshelf admin to add `bzide://oauth` to Allowed Mobile Redirect URIs (see Audiobooks).
- **There's no password box for Audiobookshelf:** the server only allows single sign-on (or an API key); Bzide shows what the server offers.
- **Downloads aren't starting:** they wait for Wi-Fi unless Settings > Downloads > Download over Cellular is on.
- **Siri doesn't understand:** Siri needs Apple Intelligence, and the phrase must say "in Bzide" (say it "Bee-zide"). If Siri plays something from Apple Music instead, it probably misheard the app's name: try again, stressing "in Bee-zide".
- **Everything looks wrong after changing lots of settings:** Settings > Restore Default Settings.
- **Something else, or a bug:** Settings > About shows Bzide's version (handy to include when you get in touch), **Source Code** (Bzide is open source) and **Report a Problem**, which opens GitHub in your browser. Reports there are public, so leave out anything private; or email the address on the Support page.
- **Still stuck?** Ask whoever runs your server, or the person who gave you Bzide.
