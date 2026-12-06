# Changelog

Each build sent to App Store Connect is tagged `build-N` in git (added automatically when you
archive in Xcode). To see everything that went into a build: `git log build-8..build-9`.

## Build 9 (December 2026)

### Audio messages
- Now Playing on the Lock Screen, in Control Centre and from headphones.
- A player bar on every screen: Previous, Next, Skip Backward/Forward, Playback Speed, Repeat and Order.
- Next goes to the older audio message, as in Telegram.
- Music keeps playing when you leave the chat or lock the phone.
- FLAC files now play.
- Shows whether a track is Downloading, Buffering or Playing.
- Save to Files for audio files.

### Voice messages
- A voice message player bar with Play/Pause, Skip, Playback Speed and Close.

### Chats
- Chats open at the first unread message.
- Scroll to Bottom loads the latest messages and moves VoiceOver to the newest one.
- Smoother scrolling.

### Polls
- Untick your answer to retract your vote, when revoting is allowed.
- The poll type (anonymous, closed, multiple answers) is read once in the poll header.

### Settings
- Privacy rules and their exceptions open as screens instead of sheets.
- Open Links In: a new Default Browser option, and every browser is now read by VoiceOver.

### VoiceOver
- Each message is a single, stable element: no more jumping or re-announcing while scrolling.
- Clearer readouts: "Your photo", "Photo from Ion", "Your audio message" and so on.
- Shorter reaction descriptions.

### Translations
- All text is ready to be translated.
