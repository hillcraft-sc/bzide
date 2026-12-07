# Accessibility in Bzide

Bzide is built to work with the accessibility features in iOS. You can sign in (or try the demo library), browse your library, search, play music and control playback using any of the features below. If something doesn't work for you, please tell us (see Contact on the Support page).

## VoiceOver

- Every button says what it does, including the icon buttons in Now Playing and the mini player.
- Headings are announced as headings, so you can jump between sections with the rotor. Decorative pictures are skipped.
- The progress bar reads the time, such as "0:05 of 3:36". Swipe up or down on it to move 15 seconds forward or back.
- Synced lyrics are read line by line. Double-tap a line to jump the song there.
- Messages that appear on screen, such as one saying a song was added to a playlist, are read aloud.
- Color choices in Settings say their name and whether they're chosen.
- On the Welcome screen each choice reads as one item ("Music, Navidrome server, or try the demo"). The audiobook-only app reuses the same lists, switch, mini player and player, so their spoken names and tap areas are the ones described here.
- In audiobooks, each book reads as one item with its title, author and length. The player's buttons say their skip lengths ("Skip Back 15 Seconds"), the position slider reads the time in the book, the speed reads as a value, and bookmarks offer Rename and Delete as actions. Adding a bookmark is announced. The Now Playing widget's skip buttons say their lengths too, and its buttons keep 44-point tap areas.

## On the Mac

Bzide for the Mac uses the same names and the same rules where they apply:

- **VoiceOver:** every button, the volume and position sliders, and the sidebar's rows have spoken names. The sidebar row for the page you're on is announced as selected.
- **Keyboard:** the space bar plays and pauses, and the Controls menu has Play/Pause, Next, Previous and Go to Search with shortcuts.
- **Themes, dark mode and Reduce Motion:** the same as on the iPhone, including the visualizer waiting for **Start Anyway** when Reduce Motion is on.
- **Tap areas and text size:** the 44-point tap area and the Dynamic Type rules are for the iPhone. On the Mac, controls use the standard Mac sizes, and text uses the system's text styles.

## Easy to tap

Every button in Bzide has a tap area of at least 44 by 44 points, Apple's minimum, even where the icon you see is smaller, so you don't need to hit an icon exactly.

## Voice Control

Every button has a name you can say, such as "Tap Play", "Tap Next" or "Tap Favorite". Say "Show names" to see them, or "Show numbers" to tap anything by number.

## Larger Text

Bzide follows your text size (iPhone Settings > Display & Brightness > Text Size, or Settings > Accessibility > Display & Text Size > Larger Text).

- Lists, headings and lyrics grow with the text.
- At the largest sizes, layouts rearrange so text isn't squeezed or cut off: buttons move under their titles instead of beside them.
- Playback controls grow up to the largest standard size, and stay a size that fits on screen beyond it.

## Dark mode and themes

Bzide follows iOS's light and dark modes. You can also choose a theme in Settings > Appearance. Most are dark, including Catppuccin Mocha, Gruvbox Dark, Nord, Dracula and Tokyo Night.

## Color isn't the only signal

Nothing in Bzide is shown by color alone:

- Favorites show a filled heart. Ratings show a face (Meh, Like or Love) or a number of stars, and the Rate button's star is filled once something is rated.
- The song that's playing has a speaker icon in the queue, and the chapter that's playing has one in a book's chapter list.
- In Stats for Nerds, the top artists and albums have their play counts written on the bars, and each chart reads a spoken summary.
- "EQ" and "EQ unavailable" are written out in Now Playing.
- When you've chosen different lyrics with **Wrong lyrics?**, its button shows a checkmark as well as changing color.

## Contrast

Bzide uses the system's text colors, which meet Apple's contrast guidelines. With Increase Contrast on (iPhone Settings > Accessibility > Display & Text Size), lyric lines that aren't playing are brighter and never blurred.

## Reduced motion

With Reduce Motion on (iPhone Settings > Accessibility > Motion):

- Lyrics move to the current line without bouncing or zooming.
- The visualizer doesn't start on its own. It shows "Reduce Motion Is On" and starts only if you tap **Start Anyway**.

To remove the visualizer completely, turn off **Settings > Visualizer**. Its button then disappears from Now Playing.

## Captions and audio descriptions

Bzide has no video, so captions and audio descriptions don't apply. For many songs, Bzide can show synced lyrics, from your server or (if you turn it on) from LRCLIB. See Lyrics in the user guide.
