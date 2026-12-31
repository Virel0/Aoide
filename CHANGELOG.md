# Changelog

Notable changes to Aoide for iPhone. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

The app isn't on the App Store; it is built from source with Xcode (or
installed through TestFlight). Versions are the app's own: 1.0 (2) is version
1.0, build 2.

## [Unreleased]

### Added
- Replay also shows when you listen (by hour of the day, and by day or month),
  your top genres, the artists you heard for the first time and a listening age.
  Melete 0.17 works these out from every device's listens; with an older Melete,
  or without it, Replay is as before.
- Asking for music uses Melete 0.17's quicker search where the server has it on:
  the best known come first and typos are forgiven. Not here? Look Further
  searches the fuller catalogue. An artist or album Melete can't place yet is
  kept and listed in Requests as still being looked up, where a swipe takes it
  back.
- A request that waits although yours are approved by themselves says why.
- Type your username before Sign In with Quick Connect and, at home, Melete 0.17
  shows this iPhone where you're signed in, to let in without typing the code.

### Changed
- Looking music up to ask for it no longer names the catalogue it comes from.
- Search by Description and Mix from a Mood are offered only when Melete says
  each one works now (Melete 0.16 says so feature by feature), instead of
  whenever any of its AI is on. With an older Melete nothing changes.

### Fixed
- Looking music up to ask for it shows songs, albums and artists as each comes.
  When MusicBrainz is too busy for one of them, the others stay and Try Again
  asks only for what's missing, instead of losing all three to an error.
- With an away address set, a request that fails because the connection dropped
  for a moment is sent once more when Melete answers again at the same address,
  such as over the VPN on cellular. Before, that happened only when Aoide
  switched address. Nothing that could have arrived the first time is sent
  twice, unless it only reads.
- A playlist opened while your server can't be reached loads by itself once it
  can, within seconds or as soon as the VPN comes up, instead of staying on
  "Couldn't reach your server" until you pulled down or left. Its songs aren't
  counted as missing meanwhile, a server that answers with an error is said to
  have, and the reason is in the diagnostics.
- A downloaded FLAC the converter to Apple Lossless refuses is tried once,
  not again at every launch: it stays FLAC, which plays, until it's
  downloaded again. The reason in Settings now says which step refused it
  and where in the file.

## [1.14 (16)] - 2026-12-21

### Added
- Playlist pages, Heavy Rotation and the other smart playlists included, mark
  each downloaded song as album pages do, with the same control to download or
  cancel one. Away from your server the mark still shows which songs will play.
- Japanese song titles, artists and albums show how they're said in Latin
  letters, and what they mean in English, in a line under the name: in song
  lists, album and artist pages, search and Now Playing. Melete works both
  out (its Title readings and Title translation settings), and its search
  finds songs by either.

### Changed
- Repeat My Queue is now Repeat Automatically, and also turns Repeat on when
  an album, a playlist, an artist's songs or a mix starts playing, not only
  when songs are queued by hand. Turn Repeat off and it stays off until the
  next one. It stands aside while Infinity is on, which only adds songs while
  Repeat is off.

### Fixed
- Downloads finish again. Since the move to Melete, a download that reached
  the phone was thrown away, because the app looked for the song's id in a
  link that no longer carries it, so every new download failed or started
  over, and Keep Heavy Rotation Downloaded never finished.
- Plays from your other devices that an older build couldn't read, and set
  aside under Settings → Sync → Not Syncing, are added to this iPhone's
  listening history on the next sync and leave that list. A build from before
  the song id's rename in Melete 0.14.0 set aside every play it was sent.
- A crossfade whose next song wasn't ready in time becomes a plain cut once,
  instead of being prepared again every half second until the song ended,
  fetching the next song again each time on a slow connection.
- The car and the lock screen get the next song's cover with its title after a
  crossfade, fetched while the song before it played, and a downloaded song's
  cover from the phone itself. A cover that fails to load is tried twice more.
- On a phone network Aoide goes to Melete through the away address (the
  WireGuard tunnel) first, and uses the usual address only if the tunnel
  doesn't answer. Before, it stayed on the usual address whenever that
  answered at all, which away from home could be by a much slower route.

## [1.13 (15)] - 2026-12-19

### Added
- Repeat My Queue, in Settings → Playback, on by default: lining songs up
  with Play Next or Play Last turns Repeat on, so the songs you queued play
  again. Turn Repeat off and it stays off until your next queue.
- Sounds Like, in Search: a description of three words or more ("slow sad
  piano") also finds songs by how they sound, through Melete's own AI, with
  nothing sent outside your server. Shown when Melete offers it (0.15.0 and
  later, with its local AI and search by sound turned on), apart from the
  other AI features.
- Keep Heavy Rotation Downloaded, in Settings → Downloads, off by default:
  the songs in Heavy Rotation are downloaded over Wi-Fi and the ones that drop
  out of it are removed, after each sync and whenever the phone joins Wi-Fi.
  Only songs it downloaded are removed; songs you downloaded yourself stay.
  With it off, playing Heavy Rotation away from home three times asks once
  whether to turn it on; No Thanks, or turning it off, means it never asks
  again.

### Changed
- A request says only how far it has got ("Being looked for", "On its way,
  42%", "In your library"), never where the music comes from or how, and
  leaves out the server's own messages about it. A request that failed says
  "Couldn't be found".

### Fixed
- Away from home, Aoide no longer sends music back to the home address when
  the away address misses one check (a tunnel or a signal dropping for a
  moment), which left a song silent until a request gave up a minute later.
  It stays on the address it was using and looks again every 30 seconds.
- On a phone network where the away address answered last time, Aoide goes
  there at once instead of first waiting on the home address, so opening the
  app away from home is quicker.
- A request that couldn't reach Melete is sent again once Aoide has moved to
  the address that answers, instead of failing. Only a request that couldn't
  have arrived the first time, or one that only reads, is sent twice.
- An album or playlist page's colour wash runs up behind the back button and
  title, instead of leaving a dark bar there, and the songs sit on the page's
  own background rather than a black band.

## [1.12 (14)] - 2026-12-04

### Added
- An away address for Melete, in Settings: when Melete's usual address
  doesn't answer, as away from home, Aoide reaches it there instead, through
  the WireGuard app with the config from Melete's Tunnel page, and goes back
  to the usual address once it answers again. Aoide fills it in itself when
  Melete says it; until then it can be typed.

### Changed
- A request Melete is fetching from YouTube says "Downloading from YouTube".
- Sync sends a song's id as `trackId` and a playlist's source as
  `sourcePlaylistId`, the names Melete stores them under since 0.14.0, and
  reads only those. Needs Melete 0.14.0 or later; an older one ignores them.

## [1.11 (13)] - 2026-11-12

### Added
- Merge into, in a playlist's menu: adds its songs to the end of another of
  your playlists, skipping ones that playlist already has, songs still
  waiting to arrive included. A smart playlist can be merged in, which copies
  the songs it matches now; smart playlists can't be merged into. You're then
  asked whether to delete the original; keeping it is the default.

## [1.10 (12)] - 2026-11-09

### Added
- Home's top tiles show what you last played: tapping one song on an album
  page makes a tile for that song (its name and artist), and the tile plays
  from that song through the rest of the album. Playing the album whole
  makes it the album's tile again; one album never takes two tiles.
- Hold a Home tile for Play Next and Play Last, beside Remove from Recents.
- A playlist numbers its songs: each one's place in the list, before its
  cover, songs still waiting to arrive included.
- A For You shelf on Home: songs suggested from what you finished lately,
  each saying "Because you listened to" the song or artist it came from. One
  in the library plays on a tap, followed by the shelf's other songs, and
  holds Play Next, Play Last and the taste flags; one the library doesn't
  have has Ask, as in Search, and shows Asked For once asked. Pull to refresh
  fetches it again. The shelf stays hidden until the list is ready. Needs
  Melete with For You and ListenBrainz turned on.

### Fixed
- "Pick up from …" on Home shows the cover of the song the other device was
  on; it asked for an album's cover by the song's id and never had one.

## [1.9 (11)] - 2026-11-09

### Added
- Artists' pictures: an artist's portrait on their page, in the Artists
  list, Search, Home's shelves and CarPlay. It's the picture in their folder
  (artist.jpg or folder.jpg), else, with artist portraits switched on in
  Melete, one from Wikimedia Commons, shown on their page with its
  photographer and licence. Needs Melete 0.9.

## [1.8 (10)] - 2026-11-08

### Added
- Collections under Library: the songs you saved on Melete's web as a
  collection (genres, a span of years, liked songs only), with Play and
  Shuffle. Shuffle mixes the whole collection, not only its first page.
  Delete one with a swipe; it's made on the web. Needs Melete 0.8.
- Pictures in Search's Ask for It: an album's or song's cover, and an
  artist's portrait with its photographer and licence, linking to its page
  on Wikimedia Commons. Melete shows them while its server has search covers
  and artist portraits switched on (Melete 0.8, off by default).

### Changed
- An artist's page sorts their records under Albums, Singles & EPs, Live and
  Compilations by the release types Melete has from MusicBrainz (Melete
  0.8), as Melete's web does. An album not matched to MusicBrainz is still
  sorted by its length, as before.
- Repeat after Play or Shuffle on an album, playlist, mix or artist loops all
  of it, songs you queued with Play Next or Play Last included. Before, a
  queued song made repeat loop only the first song and that one, and the rest
  of the album never came round. Tapping a song and then queuing others still
  repeats just those.

### Fixed
- Rediscover Mix and Heavy Rotation sync for every user on a server, not only
  the first to sync them. They were made under the same id for everyone, and
  Melete gives each playlist id one owner, so every other user's were refused
  (Melete#324). Each user's are now their own. On the first sync after the
  update, the old ones are moved over, keeping a name or rules you changed,
  and one you deleted stays deleted.
- The Play button on album, playlist and artist pages is centred again, with
  its play icon. In those pages' lists the icon took the button's own colour,
  so it vanished but kept its space and pushed "Play" to the right.

## [1.7 (9)] - 2026-11-06

### Added
- Your Melete account in Settings: tap "Signed in as". Choose a profile
  picture from your photos (cropped square and made small on the phone) or
  from your server's gallery, or remove it; Settings shows the new one at
  once. Change your password, which signs out your other devices and API
  keys. Turn two-factor sign-in on with an authenticator app (a link that
  hands the secret to Passwords, a QR code drawn on the phone, or the secret
  to type), turn it off, or reset it for a new device, and see its recent
  changes, with a warning when wrong codes were typed at sign-in. An admin
  can give another user a new password, shown once to pass on.

### Fixed
- A song from a YouTube playlist export that your library has under another
  artist is found instead of reported missing. When a video's title doesn't
  name its artist, the channel stands in for it, and a channel is often a
  label's ("Ubisoft Music"). Such a song is now looked up in the library by
  its title alone, and taken when every song there with exactly that title is
  by one artist; your server then puts your copy in the playlist instead of
  asking for it again.
- Heavy Rotation and Rediscover Mix fill themselves again. Aoide for Linux
  made them anew on 2 November, as two writes at one instant, and on the
  other devices the rules lost the tie: they became plain, empty playlists.
  The app now puts their rules back. It also makes the built-ins only after
  it has synced, so a new device doesn't replace the ones you have, and makes
  a smart playlist in one write with its rules.

### Changed
- Heavy Rotation and Rediscover Mix aren't listed, in Playlists or CarPlay,
  until their rules match a song.

## [1.6 (8)] - 2026-11-06

### Added
- Importing a YouTube playlist from a CSV export. A file with the video's
  title and channel, and no artist column, is read video by video: the artist
  from "Artist - Song" titles or a YouTube Music "Artist - Topic" channel, else
  the channel less "VEVO"; "(Official Video)", "Lyric Video", "M/V" and what
  follows a " | " are taken off the title, and a music video's length is
  left out, since it runs over the song's. So Melete asks MusicBrainz for the
  song by its own name and artist, not a video's title alone, which matched
  a different song of that name. Lengths in seconds and `h:mm:ss` are read
  too.

## [1.5 (7)] - 2026-11-05

### Changed
- The full-screen player no longer crops the album cover to the screen. The
  cover, or its motion cover, shows square and whole across the top, over a
  soft gradient of the cover's main colours (its palette, from Melete 0.5.0).
  With an older Melete, or until the palette comes, the ground is the cover
  blurred.
- Covers are downloaded at the size they're shown (160, 400, 600 or 800 pixels
  wide), not whole, so a song row no longer fetches a large folder image. The
  full-screen player still shows the whole cover, and a downloaded song keeps
  the whole cover for every size. Needs Melete 0.5.0; an older Melete sends the
  whole cover as before.
- Home's Added Recently banner shows the album's cover whole in its middle,
  over the cover's own colours, instead of cropping the top and bottom off a
  square cover to fill the banner.

### Removed
- Settings → Motion Covers, with its "Ones Your Server Made": Melete 0.5.0
  stopped making motion covers from still covers. An album's own motion
  cover, from its folder, always plays, except with Reduce Motion or Low
  Power Mode on.

### Fixed
- A motion cover kept on the phone stops playing once the server no longer
  has it, at the next launch. Before, a kept copy played for up to a week,
  so motion covers Melete made from still covers went on showing after
  Melete 0.5.0 removed them.

## [1.4 (6)] - 2026-11-03

### Added
- Playlists hold songs your library doesn't have yet. They show in place,
  greyed, with where their request stands, or "Not found" and why when nothing
  could be asked for. They can't be played: Play, Shuffle and CarPlay skip
  them. Once a song arrives, Melete puts the real track in its place and it
  plays like any other. Swipe to remove one as usual. Needs Melete 0.4.0.
- Ask for It: a song not in your library has Add to Playlist…, which asks for
  it if it hasn't been and puts it in the playlist you pick, waiting.

### Changed
- Importing a playlist saves all of it: your server makes the playlist with
  every song, the ones it has and the rest waiting, and asks for the missing
  ones itself. The playlist appears as it fills, with a link to open it. On a
  Melete before 0.4.0, saving keeps the songs found and the missing ones can
  still be asked for, as before.
- Waiting songs a build before this one set aside as unreadable are put back
  in their playlists on the next sync.

## [1.3 (5)] - 2026-11-02

### Added
- Profile pictures from Melete: yours in Settings beside Signed in as, and each
  person's in Listen Together once the server sends them. Without a picture, or
  on a Melete without profile pictures, the first letter of the name shows in a
  round tile.
- Motion covers: an album with a looping video plays it, muted, over its cover
  on the album's page and in the player. Settings → Motion Covers turns them
  off, and chooses whether to see the ones your server made from still covers.
  Off with Reduce Motion or Low Power Mode. WebM loops show the still cover.
- Lyrics can show each line's pronunciation in Latin letters (Japanese,
  Korean, Cyrillic), from Melete while the server has it on: the Pronunciation
  button over the lyrics. Downloaded songs keep it for offline listening.
- Requests keeps itself up to date while it's open, from Melete's request
  feed: no need to pull to refresh to see a download move along.
- Each request says more: where a download comes from (torrent or Soulseek),
  how the copy to the server is going (size, speed and time left), Melete's
  latest word on it, who approved or declined it and when, and when it last
  changed.
- Importing a playlist can ask your server for the songs your library doesn't
  have. They go to Melete, which matches each on MusicBrainz and asks for it.
- Requests lists those playlists with how many songs were asked for, asked
  already or not found. Open one to see what became of each song, or to
  remove it, which takes back the songs still waiting for approval.

### Changed
- Search by description and Mixes use your Melete server's AI instead of Apple
  Intelligence, so they work on any iPhone. Your server sends the words you
  type, with your library's genre names, to OpenRouter; they no longer stay on
  the phone. With the server's AI features off, or on a Melete without music
  AI yet, search is the plain search and Mixes says so; both turn on once the
  server has them. A sentence search waits a second after you stop typing, since
  each one counts against the server's hourly limit.
- Ask for It groups what MusicBrainz finds into songs, albums and artists, the
  best three of each with Show More for the rest, and each row says who it's by
  and when, with Ask or where it stands (In Library, Wanted, Asked For).
- Smart and automatic playlists (Heavy Rotation, Rediscover Mix, mixes and
  your own smart playlists) show a cover made from what they hold: the covers
  of their first four albums in a grid, or the first album's cover when there
  are fewer, updated as their songs change. In the Playlists list, at the top
  of the playlist, on Home and in CarPlay. A picture chosen for a playlist
  still wins, and a playlist's own header now shows it too.
- The player shows the cover, still or moving, over the whole screen behind
  its controls, the way Apple Music shows animated covers, with a dark shade
  under the controls so they read over any cover.

### Fixed
- Repeat now repeats the queue you made. Once you've added songs with Play
  Next or Play Last, repeat loops the song you started from and the songs you
  added, instead of going back through the rest of the album; that stays in Up
  Next for when repeat is off. An album with nothing added still repeats whole.
- Searching for a song that isn't in the library no longer lists unrelated
  songs. Search by description now keeps only what the words say: a genre you
  named, years when you gave a number or a decade, liked songs when you said
  so; a song or band name is no longer turned into a whole genre.

## [1.2 (4)] - 2026-10-31

### Added
- Asking for music the library doesn't have: at the foot of Search, look the
  words up on MusicBrainz through Melete and ask for an album, an artist or a
  song. Library → Requests lists what you've asked for and how each is
  getting on; swipe one still waiting to withdraw it.

## [1.1 (3)] - 2026-10-31

Aoide now plays from [Melete](https://github.com/Virel0/Melete), the server
that replaces Jellyfin and keeps Aoide's sync itself. Sign in again after
updating; the local store belongs to the old server and is cleared at sign-in,
and playlists, likes and history come back from Melete.

### Added
- Quick Connect: sign in by approving a code in Melete's web UI.
- Two-factor sign-in: an account with it on in Melete 0.2.0 is asked for the
  code from its authenticator app after the password.
- Albums can be liked again, with the heart on the album's page, and Library
  has Liked Albums. Album likes are their own sync record (`album_likes`),
  shared with Melete and Aoide for Linux; liking an album likes none of its
  songs.
- Listen Together, from Now Playing: start a session with your queue, or join
  one by its code, and every device in it plays in step, each streaming for
  itself. Unlike SharePlay it needs no FaceTime call, and works with Aoide for
  Linux too. Infinity holds back while in a session.

### Changed
- Searching for songs matches a song's own title and artist, so an album's
  name no longer lists every track on it (Melete 0.2.0).
- Everything the app asked of Jellyfin it asks of Melete: the library, search,
  streams, downloads, lyrics and likes. The `JellyfinKit` package is now
  `MeleteKit`.
- A stream's link is asked for when the player starts the track, so a long
  queue starts at once.
- Favourites are your liked songs.
- Covers are fetched with your sign-in.
- In Lossless, a file Apple's players can't open (Ogg, WavPack, Monkey's Audio)
  is streamed and downloaded as FLAC instead, so it plays.
- Stations and Infinity start from what `/aoide/next` picks after the seed
  song, in place of Jellyfin's Instant Mix.

### Removed
- Jellyfin playlists, importing them, and the playlist-surface setting:
  Melete's playlists are Aoide's own.
- The Rediscover shelf on Home and library scopes, which needed Jellyfin's play
  counts and libraries.
- The playback reports Jellyfin needed.

### Fixed
- Downloads from before Melete show and play again. The list that names them
  was written in Jellyfin's format, which the Melete build couldn't read, so
  the Downloads screen was empty while the files were still on the phone. At
  sign-in each one is matched to Melete's song and renamed; any Melete
  doesn't have are listed, with Remove Them.

## [1.0 (2)] - 2026-10-26

The first tagged release.

### Added
- Discover on Home: the sidecar's 30 songs of the week, with Play and Shuffle.
- Lyrics translated on the phone with Apple's Translation framework, offered
  when they aren't in the listener's language.
- Changes stay queued while the server is down and go out when it is back.
- Taste flags are erased with the account they belong to.
- README, security policy, contributing guide, issue and pull request
  templates.

### Changed
- The bundle identifier is set only in `Config/Local.xcconfig`; a clean
  checkout builds as `com.example.aoide`.
- The playback engine is split into one file per part (transport, the
  render window, crossfade, observation, interruptions, Now Playing, remote
  commands, Auto DJ), with no function over 50 lines; three other long
  functions are shortened.
- SwiftLint checks every change in CI against the project's size limits.

### Fixed
- Building an Auto DJ render buffer that the system can't create throws an
  error instead of crashing, and the last force-unwraps and `try!` outside
  tests are gone.

### Removed
- Auto DJ and the stems brief are shelved: switched off and hidden, with the
  code and tests kept. [docs/arrangement.md](docs/arrangement.md) says why and
  what would bring them back.

### In the app so far
Home, the library, playlists with folders and smart playlists, mixes and
sentence search with Apple Intelligence, downloads with FLAC converted to Apple
Lossless, Trim Silence, Crossfade, Infinity, Replay, taste flags, activity
tags, Spotify playlist import, sync with the Aoide sidecar, queue handoff,
synced lyrics, CarPlay, Siri, SharePlay and AirPlay. The README lists them in
full.
