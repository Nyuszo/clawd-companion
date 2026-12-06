#!/bin/sh
# Builds the Windows and Linux downloads into ../dist. No third party packages.
set -eu
cd "$(dirname "$0")"
OUT="$(cd .. && pwd)/dist"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
export CGO_ENABLED=0 GOTOOLCHAIN=local GOFLAGS=
go test ./...

build() { # os arch exe-name linker-flags
    dir="$WORK/ClawdCompanion-$1-$2"
    mkdir -p "$dir"
    # -trimpath and -buildid= keep local paths out of the binary
    GOOS=$1 GOARCH=$2 go build -trimpath -buildvcs=false -ldflags "-s -w -buildid= $4" -o "$dir/$3" .
    cp README.md "$dir/README.md"
}
build windows amd64 clawdpet.exe "-H windowsgui"
build linux amd64 clawdpet ""
build linux arm64 clawdpet ""

rm -f "$OUT"/ClawdCompanion-windows-*.zip "$OUT"/ClawdCompanion-linux-*.tar.gz
(cd "$WORK" && zip -qrX "$OUT/ClawdCompanion-windows-amd64.zip" ClawdCompanion-windows-amd64)
for arch in amd64 arm64; do
    COPYFILE_DISABLE=1 tar -C "$WORK" --uid 0 --gid 0 --uname root --gname root -czf "$OUT/ClawdCompanion-linux-$arch.tar.gz" "ClawdCompanion-linux-$arch" 2>/dev/null ||
        tar -C "$WORK" --owner=0 --group=0 -czf "$OUT/ClawdCompanion-linux-$arch.tar.gz" "ClawdCompanion-linux-$arch"
done
ls -l "$OUT"
