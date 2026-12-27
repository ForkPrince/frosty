![Showcase of the Frosty app with screenshots in a masonry grid](https://github.com/tommyxchow/frosty/assets/54859075/09178dcc-2fd2-4618-8076-502719159424)

<p>
  <a href="https://github.com/tommyxchow/frosty/actions/workflows/ci.yml">
    <img
      alt="Badge showing the CI status."
      src="https://github.com/tommyxchow/frosty/actions/workflows/ci.yml/badge.svg"
    />
  </a>
  <a href="https://github.com/tommyxchow/frosty/issues">
    <img
      alt="Badge showing the number of open issues."
      src="https://img.shields.io/github/issues/tommyxchow/frosty"
    />
  </a>
  <a href="https://github.com/tommyxchow/frosty/commits">
    <img
      alt="Badge showing the date of the last commit."
      src="https://img.shields.io/github/last-commit/tommyxchow/frosty"
    />
  </a>
  <a href="https://github.com/tommyxchow/frosty/blob/main/LICENSE">
    <img
      alt="Badge showing the current license of the repo."
      src="https://img.shields.io/github/license/tommyxchow/frosty"
    />
  </a>
  <a href="https://github.com/tommyxchow/frosty/releases/latest">
    <img
      alt="Badge showing the version of the latest release."
      src="https://img.shields.io/github/v/release/tommyxchow/frosty"
    />
  </a>
</p>

## Download

<p>
  <a href="https://apps.apple.com/us/app/frosty-for-twitch/id1603987585">
    <img
      title="Get it on iOS (Apple App Store)"
      alt="Apple App Store badge."
      src="https://user-images.githubusercontent.com/54859075/160051843-1d8b2186-97e9-4edd-a957-bb4797b71b4a.svg"
      width="200px"
    />
  </a>
  <a href="https://play.google.com/store/apps/details?id=com.forkprince.frosty">
    <img
      title="Get it on Android (Google Play Store)"
      alt="Google Play Store badge."
      src="https://user-images.githubusercontent.com/54859075/160051854-21a57556-6b5a-41e9-8127-334daf1fac47.svg"
      width="225px"
    />
  </a>
</p>

## Why

The official Twitch mobile app doesn't support emotes from [7TV](https://chrome.google.com/webstore/detail/7tv/ammjkodgmmoknidbanneddgankgfejfh), [BetterTTV (BTTV)](https://chrome.google.com/webstore/detail/betterttv/ajopnjidmegmdimjlfnijceegpefgped), and [FrankerFaceZ (FFZ)](https://chrome.google.com/webstore/detail/frankerfacez/fadndhdgpmmaapbmfcknlfgcflmmmieb) — third-party extensions for Twitch used by millions. As a result, only emote text names are rendered rather than their actual image or GIF, making the chat unreadable in many channels.

## Features

- Support for 7TV, BetterTTV, and FrankerFaceZ emotes and badges
- Browse followed streams, top streams, and top categories
- Android TV and Fire TV support with D-pad navigation
- Autocomplete for emotes and user mentions
- Light, dark, and black (OLED) themes
- Search for channels and categories
- See and filter chatters in a channel
- Local chat user message history
- Theater and fullscreen mode
- Watch live streams with chat
- Picture-in-picture mode
- Block and report users
- Emote menu
- Sleep timer
- And more...

For a more detailed overview, visit [frostyapp.io](https://www.frostyapp.io/).

## Development setup

1. [Install Flutter](https://docs.flutter.dev/get-started/install).

2. Clone this repo (e.g., `git clone https://github.com/tommyxchow/frosty.git`).

3. Go to the [Twitch dev console](https://dev.twitch.tv/login) and register a new application to retrieve a **Client ID** and **Client Secret**.

4. Copy `.env.example` to `.env` and fill in your credentials:

   ```bash
   cp .env.example .env
   ```

5. Run `flutter pub get` to fetch all the dependencies.

6. Choose an emulator or device and run the app! The included VS Code launch configurations will automatically read your `.env` file.

7. (Optional) Run `dart run scripts/get_twitch_token.dart` to put a token for your Twitch account on the clipboard. Long-press the **Anonymous** account in the app's settings to log in with it.

> [!IMPORTANT]
> Frosty uses [MobX](https://mobx.netlify.app/) for state management. Please refer to the documentation about code generation, otherwise your changes within MobX stores may not be applied.

### Linux desktop

Frosty also builds for Linux desktop. Install the build dependencies (Ubuntu/Debian):

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev \
  libsecret-1-dev libwebkit2gtk-4.1-dev libsoup-3.0-dev libmpv-dev libepoxy-dev
```

Then build or run with your Twitch credentials:

```bash
flutter build linux --dart-define=CLIENT_ID=ID --dart-define=SECRET=SECRET
flutter run -d linux --dart-define=CLIENT_ID=ID --dart-define=SECRET=SECRET
```

The WebView player uses WebKitGTK and the native player uses libmpv (install `libmpv2`/`mpv` at runtime). Login on Linux uses the device code flow. Picture-in-picture is not available on desktop.

The release bundle ships the Flutter app only; the system libraries it links against must be installed. On Ubuntu/Debian:

```bash
sudo apt install libgtk-3-0 libsecret-1-0 libwebkit2gtk-4.1-0 libsoup-3.0-0 libmpv2 libepoxy0
```

A running Secret Service (`gnome-keyring` or KWallet) is needed to store Twitch tokens securely.

## Donate

If you appreciate my work and would like to donate/tip, you can through:

- [GitHub Sponsors](https://github.com/sponsors/tommyxchow)
- [Buy Me a Coffee](https://www.buymeacoffee.com/tommychow)

Otherwise, downloading Frosty, leaving a review, or starring this repository is more than enough to show support. Thank you!

## License

Frosty is licensed under [AGPL-3.0-or-later](LICENSE).
