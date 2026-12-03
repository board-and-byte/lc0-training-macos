# Third-party notices

## Leela Chess Zero engine

The app runs a separate copy of Lc0 v0.32.1 at commit `fd71a2d921b689c5f479d3227c3806c8e272d9c5`, with `lczero-common` at `b326b154221a6eb91977bdccf11d6f89e8547875`. The Lc0 Authors' engine is distributed under the [GNU General Public License, version 3](vendor/lc0/COPYING). The modified self-play code emits board positions and results for the dashboard.

This source package includes the [complete patched engine source](vendor/lc0), [live-event patch](patches/lc0-live.patch), build script, and the dependency archives used by Meson. Those archives include license texts for Abseil 20240722.0 and Eigen 3.4.0. Publish the corresponding source package alongside this version of the macOS app. [Upstream Lc0 v0.32.1](https://github.com/LeelaChessZero/lc0/tree/v0.32.1)

## Chess pieces

Chessnut pieces by Alexis Luengas, 2015, under Apache License 2.0. The original pieces were rasterized as transparent PNGs for the app. See [credits](Resources/ChessPieces/Classic/CREDITS.txt), [copyright](Resources/ChessPieces/Classic/COPYRIGHT.txt), and [license](Resources/ChessPieces/Classic/LICENSE.txt). [Upstream Chessnut pieces](https://github.com/LexLuengas/chessnut-pieces/tree/2b8eaf14a31edad7e9deb53b1473e1d4857868a9)

## Training client

Install the official Leela Chess Zero training client separately. [Official client releases](https://github.com/LeelaChessZero/lczero-client/releases)
