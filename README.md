<p align="center"><img src="docs/wordmark.svg" alt="NextUp" width="480"></p>

# NextUp, for Plex

I wanted to see what I was in the middle of watching without opening Plex first. NextUp is a macOS desktop widget plus a small menu bar app that shows Continue Watching and Recently Added from my Plex Media Server, with posters. Clicking a poster opens that title.

NextUp is an independent project. It isn't made by, affiliated with or endorsed by Plex, Inc. "Plex" is used only to say what it works with.

## How it works

- The menu bar app signs in with your Plex account using Plex's own link code (plex.tv/link). You approve it on Plex's site; NextUp never sees your password and never asks you to paste a token.
- The sign-in token is kept in your macOS Keychain only. It isn't written to any file or log, and it's sent only in request headers to plex.tv and your server.
- It finds your server through your Plex account and uses its local address when it can, then a remote address, then Plex's relay.
- Every 10 minutes, on wake, and when you click refresh, it fetches Continue Watching and Recently Added (movies and TV), saves small posters to `~/Library/Application Support/NextUp`, and tells the widget to update.
- The widget reads only that folder. It has no network access and never sees the token.
- Clicking a poster opens the title in Plex Web.
- Optionally, turn on **Open in Plex app (restarts Plex)** in the menu bar panel to open titles in the Plex Mac app instead. The Plex app has no link format for a single title, so NextUp quits Plex and starts it again on that title (using the app's `--url` launch option). It never does this while Plex is playing something; then the title opens in Plex Web instead, so playback isn't interrupted.

The widget comes in small, medium, large and extra large.

## Install

### Build it yourself

You need macOS 15 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). No Apple developer account is needed; the app is signed ad hoc for your own Mac.

```
git clone https://github.com/driajvec/NextUp.git
cd NextUp
./scripts/install.sh
```

That builds the app, puts it in `/Applications` and starts it. Running it again updates it in place.

### First run

1. A NextUp window shows a short code. Click **Open plex.tv/link**, sign in to Plex there if needed, and enter the code. NextUp finishes on its own.
2. If macOS asks whether NextUp may find devices on your local network, allow it so it can reach your server at home.
3. Right-click the desktop, choose **Edit Widgets**, search for NextUp and drag it out.
4. To have it start when you log in, turn on **Open at login** in the menu bar panel.

Because the app is signed ad hoc, macOS may ask once after each update whether NextUp can use its saved Keychain item. Choose **Always Allow**.

### Signing out

**Sign Out** in the menu bar panel removes the token from the Keychain and deletes the cached posters. To revoke the sign-in on Plex's side too, remove "NextUp" from Authorized Devices in your Plex account settings.

## License

MIT
