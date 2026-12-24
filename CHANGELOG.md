# Changelog

## TVflow 1.5.0

### New
- Settings > VPN shows the connection while it is on: your address and country, download and upload right now, data received and sent, how long it has been connected, the server, and when the server last confirmed the connection.
- "Test download speed" in Settings > VPN, with the VPN on or off, and what the result is good for.
- A shield in the top bar while the VPN is on: green when connected, red when not. It opens Settings > VPN.

### Fixed
- Mac: "Choose a file" works in Settings > VPN. The app lacked a permission, so the file window never opened. The same fault stopped choosing a playlist file, a subtitle file and the sync folder.
- Settings > VPN > Paste: on a Mac you can also copy the file itself in Finder and paste it. When something else was copied, the message says what to copy.
- WireGuard files saved as UTF-16 by Windows programs are read.

## TVflow 1.4.2

### Fixed
- Android TV, Fire TV: every channel row has a heart you can reach. Press Right on a channel, then OK. A message confirms it, and the channel appears on Home. Before, only the ☰ button could do this.
- The heart at the top of a page only filters the list. On a TV it now says "Only favourites".

## TVflow 1.4.1

### Fixed
- Android TV, Fire TV and Android phones: an update is always offered in a pop-up with Update and Cancel. If a video or another page is open, the pop-up waits until you are back, instead of showing a short message.
- Settings > About on these devices opens the same pop-up, and never the download page.

## TVflow 1.4.0

### Added: optional VPN (Mac, Windows, Android, Android TV, Fire TV)
- Settings > VPN: add a WireGuard file from your VPN provider or router, and switch the VPN on or off whenever you like. It is off until you do.
- Only TVflow uses it. Other apps, and other VPNs on the device, are left alone, and it needs no administrator password or Android permission.
- On a TV, send the file from your phone, as with playlists.
- If the VPN drops, loading stops and TVflow says so. It never goes back to the normal connection by itself.
- "Check my address" shows the address and country websites see.
- The file stays on the device and is not synced.
- Not covered: casting (the TV loads the stream itself), and streams that are not http or https, which are refused while the VPN is on.

### Fixed
- Android TV, Fire TV: the update message also appears when the TV wakes up with TVflow already open, not only after a fresh start.
- When a stream fails, the message is no longer covered by the play buttons, and the remote starts on Retry. Up and Down still change channel.

## TVflow 1.3.0

**Android, Android TV and Fire TV:** this version is signed with a new key, so it cannot install over 1.2.0 or older. Uninstall TVflow once, install 1.3.0 and add your playlist again. Later updates install over it as usual.

### Fixed (Android TV, Fire TV)
- After scrolling down a list of movies, series or channels, Up goes to the row above. It used to jump to the Sort button and the menu at the top.
- Holding Up or Down no longer slips into the category list.
- Left from the titles returns to the category you are in, instead of opening the one that happened to be beside it.
- Pressing Right straight after reaching a category waits for its titles. The highlight could disappear and the remote seemed dead.
- Down from the menu goes to the categories. Up from the first row goes to Sort and favourites, then to the menu.

### Fixed (all platforms)
- Editing a playlist: M3U URL, Xtream Codes, Stalker and Local file can be switched again. An Xtream provider's M3U link fills in the server, username and password, and the other way round.
- A playlist pointed at a new address shows the new list straight away, even when it is smaller. New Stalker logins work without restarting.
- Season buttons on a series page were hidden behind the artwork.
- Choosing a local file explains what to do when the device has no file browser.

### Playback
- When the provider drops a live channel, TVflow reconnects by itself instead of freezing.
- A film or episode whose download is cut off carries on where it stopped. It used to be treated as finished.
- Fewer repeated stops on uneven connections.
- TV sticks: less memory used while playing, and no video cache written to storage.

### Casting to a TV (Mac, Windows, Android phones)
- Finds more TVs: searches in three ways instead of two, asks for more kinds of smart TV, and is no longer sent astray by a VPN.
- TVs found before are listed at once, and the list keeps looking while it is open, so a TV you switch on appears by itself.
- Live channels are sent to Chromecast, Roku and Apple TV in a format they can play.
- This device lets go of the stream before the TV opens it, so accounts limited to one connection work.
- Connecting to a Chromecast is more reliable, and if the TV drops out, playback carries on here from the same place.
- Choosing another title while casting sends it to the TV.
- When nothing is found, the list says what to check.

### Added
- Send it from your phone (TV): works for Xtream Codes, Stalker and playlist files as well as M3U links, and when editing a playlist.

## TVflow for Roku 1.4

- Search looks through several categories at once and does its work in the background, so the remote stays responsive.
- Languages & countries (Settings): the list is built from your own playlist. Tick as many as you watch and every other category is left out of Live TV, Movies, Series and search.

## TVflow 1.2.0

### Added
- Languages & countries (Settings > Content): the list is built from your own playlist. Tick as many as you watch and every other category is hidden in Live TV, Movies and Series. Choose for all three at once or one at a time. Nothing is deleted, and categories added by later updates follow your choice. Favourites in hidden categories are hidden with them.
- Categories & groups: find categories by name and hide or show all the matches at once.

### Faster playlist updates
- Lists keep working while a playlist is updating.
- An update writes only what changed, so a routine one saves much sooner.
- Live TV, Movies and Series download two at a time.
- The TV guide is saved only for channels you have not hidden.

### Fixed (TV)
- Playlist settings could not be used with the remote: the highlight went to the hidden screen behind.
- The remote now stays on whichever page or pop-up is showing, and Right from the Settings menu enters the page.
- Categories, groups and favourites can be reordered with up and down buttons.
- Cancelling the guide address box no longer clears the address.

## TVflow 1.1.1

### Faster, especially on Fire TV, Android TV and large playlists
- Search is many times faster. Version 1.0.1 slowed it down when it started matching category names too.
- Adding a favourite updates the heart and Home straight away instead of re-reading the whole playlist.
- Watching a movie or episode no longer reloads the lists behind the player every 10 seconds.
- Pages load when you open them, and large lists, counts and Home come up quicker.
- Posters on screen load before ones you already scrolled past.

### Changed
- History lists the latest 50 channels, 50 movies and 50 episodes. Per playlist, TVflow keeps 50 channels, 200 movies (with resume position) and 1000 episodes (so watched marks stay) and drops older ones.

### Fixed (TV)
- A background error that could occur after closing a pop-up.

## TVflow 1.1.0

### Added (Android, Android TV, Fire TV)
- TVflow updates itself: when a new version is out it offers to download and install it, with your playlist and settings kept. Android asks you to confirm each install, and to allow TVflow to install apps the first time. You can also check from Settings.

### Fixed (TV)
- The welcome screen's Add playlist buttons were below the bottom of the screen.

## TVflow 1.0.2

### Added (Fire TV / Android TV)
- A footer shows what each remote button does for the highlighted item, including the Menu (☰) button for favourites, groups and hide.
- The player controls show the remote buttons for play, channel changing, skipping and favourites.

## TVflow 1.0.1

### Fixed (Fire TV / Android TV)
- Pop-ups (menus, dialogs, side panels in the player) open with an option already highlighted, keep the remote inside them, and return to where you were when closed.
- Live TV Preview follows the highlighted channel.

### Fixed (all platforms)
- Search shows every match, not only the first 60 A-Z, with filters by type and language. It also matches category names.

## Unreleased: TV One lite for LG webOS — 2026-10-25

### Added
- `lg-lite/`: a separate ES5 web app for older LG webOS TVs (built for a 2015 webOS 2 model).
  - Live TV with now/next, the per-channel guide, replay, channel zapping and favourites.
  - Movies and series with posters, detail pages, seasons and episodes, resume points and the next-episode countdown.
  - Search, Home, Favourites and Settings.
  - Remote-control navigation.
  - Build and install script with an ES5 syntax check.
  - Mock Xtream server for testing in a desktop browser.
  - Menu across the top. Live TV, Movies and Series each have a search box at the top of their categories column.
  - Several sources: Settings lists them, with Add source, Edit, Save and use, and Delete. The login is checked before saving. Pasting a provider's M3U (get.php) link fills in the server, username and password. Favourites, resume points and history are kept per source; existing ones move to the first source.

### Fixed (LG lite)
- The player no longer says "format not supported" when the provider refuses a stream because the account's one connection is still in use. It asks the server what happened. If the connection is busy it waits and retries for up to a minute, showing "Waiting for your connection to free up". It only blames the format when the server did send the video.
- Clearer messages for missing streams, no internet and server errors.
- While a stream loads, the player shows what it's doing (Connecting, Loading, Buffering) and how many seconds it has taken.
- The first stream starts 0.35 s sooner (the pause is only needed when switching streams).
- Retrying a film after an error resumes from where it stopped.

### Changed (Mac app)
- The main menu is now a bar across the top: Home, Live TV, Movies, Series, Favourites and History, with search, sync status, the source picker and Settings on the right.
- Live TV, Movies and Series each have their own search box, sort and filter buttons at the top of the categories column. When the column is hidden they move to the toolbar.


## 1.1.0 (TV One) — 2026-10-25

Redesign, built on the `tv-one` branch as a separate app so it can be tried next to the old one.

### Changed
- Renamed to TV One (bundle id `app.local.tvOne`, own data folder). The sync file format is unchanged.
- Apple TV-style look: system font, black/grey dark theme and light theme, blue accent, rounded cards, grouped settings.
- Left sidebar (Home, Search, Live TV, Movies, Series, Favourites, History, source picker, Settings) replaces the top bar; it collapses to icons on Live TV and narrow windows. Hidden title bar with the window buttons in the sidebar.
- Live TV: click selects a channel and shows its panel (now, next, replay days, guide); double-click, the play button or Return plays. Arrow keys move the selection. Channels | TV guide switch on the page.
- Movies and Series: "Continue watching" banner with backdrop, Continue watching and Recently added shelves, category counts.
- Player: frosted control panel, LIVE/REPLAY badge, next programme.
- Detail pages, history, search, home and settings restyled.

### Added
- Favourites page with Channels, Movies and Series, each with Reorder.
- Category counts in the category column.

### Fixed
- The "Open the TV guide grid by default" setting now takes effect.


## 1.0.0 — 2026-10-25

First working build.

### Added
- Data layer: Drift/SQLite schema; M3U, Xtream Codes and Stalker importers (parsed off the UI thread); XMLTV guide import with matching and time offset; scheduler for automatic catalogue and guide refresh.
- UI: Home with sources and sync status; TV Live / Series / Movies browsing with category sidebar, search, sort, favourites, replay and language filters; movie and series detail pages; search tab; history; EPG grid and per-channel guide sheet; full settings menu.
- Player (media_kit/libmpv): resume and restart, progress saving, audio/subtitle track selection, external and OpenSubtitles subtitles, speed, aspect, fullscreen, channel zapping, keyboard shortcuts, next-episode countdown, intro/recap/credits skip from TheIntroDB, catch-up replay.
- Favourites, custom groups, hidden items and category ordering.
- Cross-device sync through a shared folder: per-device snapshots, HLC last-writer-wins merge, tombstones, optional AES-GCM passphrase, per-peer error reporting.
- Light, dark and system themes.
- Test fixtures generator and a range-capable local server; dev bridge for UI automation.

### Changed
- A title counts as watched at 95% of its length (no fixed "last 2 minutes" rule), so short videos aren't marked finished early.
- Unencrypted sync keeps plain playlist URLs and server addresses, and drops only usernames, passwords, MACs and URLs that contain credentials.

### Fixed
- OpenSubtitles "Test connection" reported an invalid key as working (the endpoint it used doesn't check keys).
- Hiding every category showed "No movies in this source"; it now says the items are in hidden categories and links to the manager.
- Full screen button tooltip now says "Exit full screen" when in full screen.
- M3U refresh failing with "object is unsendable" (isolate closures captured app state).
- Non-fatal mpv errors (for example on servers without range support) no longer stop playback that is still running.
- A synced source without its login now shows a clear message with an **Edit source** button instead of a network error.
