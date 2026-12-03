#!/bin/bash
set -euo pipefail
umask 077

if [ "$(/usr/bin/uname -m)" != arm64 ]; then
    echo "Run this command in a native Apple Silicon Terminal." >&2
    exit 1
fi
if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
    echo "Run xcode-select --install to install the Xcode Command Line Tools, then try again." >&2
    exit 1
fi
if ! command -v go >/dev/null 2>&1; then
    echo "Install Go 1.26 or later for Apple Silicon from https://go.dev/dl/ and reopen Terminal." >&2
    exit 1
fi

downloads="$HOME/Downloads"
output="$downloads/lc0-training-client-arm64"
if [ -e "$output" ] || [ -L "$output" ]; then
    echo "A file named lc0-training-client-arm64 already exists in Downloads."
    echo "Select it in Training Setup if it is your existing Leela client."
    exit 0
fi

scratch="$(/usr/bin/mktemp -d)"
pending=""
cleanup() {
    if [ -n "$pending" ]; then /bin/rm -f -- "$pending"; fi
    /bin/rm -rf -- "$scratch"
}
trap cleanup EXIT

/usr/bin/git clone --depth 1 --branch v34 https://github.com/LeelaChessZero/lczero-client.git "$scratch/client"
if [ "$(/usr/bin/git -C "$scratch/client" rev-parse HEAD)" != 430f3f3f92632ddf3e1f138385faa2d4fa9d3762 ]; then
    echo "The upstream v34 tag does not match the expected training client source." >&2
    exit 1
fi
cd "$scratch/client"
go get github.com/gofrs/flock@v0.8.1 golang.org/x/sys@v0.50.0
GOOS=darwin GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -o lc0-training-client .

/bin/mkdir -p "$downloads"
pending="$(/usr/bin/mktemp "$downloads/.lc0-training-client.XXXXXX")"
/usr/bin/install -m 0700 lc0-training-client "$pending"
/bin/ln -h "$pending" "$output"
echo "Client built. In Lc0 Training, select lc0-training-client-arm64 from Downloads."
