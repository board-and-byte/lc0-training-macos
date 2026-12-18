# Lc0 Training for macOS

<img src="Resources/BoardAndByte.png" alt="Board &amp; Byte chess knight" width="96" height="96" align="right">

A native macOS dashboard from **Board & Byte** for contributing self-play games to the Leela Chess Zero project on Apple Silicon.

![Eight local Lc0 games playing side by side](docs/live-games.gif)

- Start and stop the official training client and choose one to eight parallel games.
- Watch all boards at once or open one to inspect its position and move history.
- Track locally completed games, server confirmations, and the pace of each session.
- Monitor CPU and GPU load, memory, temperatures, and fan speeds where macOS exposes readings.

This is an unofficial companion to [Leela Chess Zero](https://lczero.org/).

## Install

You need a Mac with Apple Silicon and macOS 14 or later. The app and bundled Metal engine target macOS 14. This release was tested on an M5 Max running macOS 27.2.1.

1. Extract [`lc0-training-2.2.1-macos-arm64.zip`](https://github.com/board-and-byte/lc0-training-macos/releases/download/v2.2.1/lc0-training-2.2.1-macos-arm64.zip) and move **Lc0 Training.app** to **Applications**. This preview is signed locally. Gatekeeper may block a downloaded copy. You can also build the app on your Mac using the instructions below. [Apple's distribution guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
2. Open the app. **Training Setup** appears automatically when the training client or login is missing. The gear button opens it any time training is stopped. Existing Lc0 Training installations load their saved client, login, and statistics.
3. In **Overview**, leave **Parallel** at **1 game** for the first run and press **Start**. Select **Live Games** to watch and look for the first **Server Confirmed** game in **Overview**. Press **Stop** or quit the app to end the run.

## Set up the official client

The app and its modified Metal engine are in the app ZIP. The official client is installed separately in `~/Library/Application Support/Lc0 Training`.

### Add the client

1. If you have the official training client already, select its executable with **Choose Client**. The app will copy it into its support folder.
2. **Official Download** opens the project's v34 release. The asset named `lc0-training-client-mac` targets Intel and requires Rosetta on an Apple-Silicon Mac. [Official training client v34](https://github.com/LeelaChessZero/lczero-client/releases/tag/v34)
3. For a native client, open **Build for Apple Silicon** in Setup. Install the Xcode Command Line Tools and [Go for Apple Silicon](https://go.dev/dl/) version 1.26 or later. Run the copied command in Terminal, then use **Choose Client** to import `lc0-training-client-arm64` from Downloads.

### Add the login

Enter your existing Lc0 username and password and choose **Save Login**. If you already have the official client's `lc0-training-client-config.json`, you can select that file with **Import Login**. The official client usually stores it under `~/Library/Preferences/lc0` on macOS. The app saves the chosen login in the official client's JSON format, readable only by your user account. [Official client source](https://github.com/LeelaChessZero/lczero-client/tree/v34)

For a new account, choose a unique username and a password dedicated to Lc0. The server can create the account when you first press **Start**. If it rejects the login, open **Setup**, choose **Change Login**, and enter the correct credentials.

## Contributions and system readings

**Computed Locally** counts games finished on your Mac. **Server Confirmed** reflects the training server's public records for your client and can update after a delay. The official server selects the network and training tasks. The demo above uses a separate offline engine test. [Official training server](https://training.lczero.org/)

Parallel games share the GPU, so throughput and thermal readings vary with the Mac, neural network, and number of games. The system monitor displays a dash when a reading is unavailable.

## Build from source

On an Apple Silicon Mac, install the Xcode Command Line Tools, Meson, and Ninja. Run this from the extracted source archive.

```sh
bash build.sh
open "build/Lc0 Training.app"
```

The source archive contains the patched engine under `vendor/lc0`, its build dependencies, and the live-event patch under `patches/lc0-live.patch`. See [third-party notices](THIRD_PARTY_NOTICES.md) for the upstream versions and licenses.
