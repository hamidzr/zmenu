#!/bin/bash
# Build prebuilt ReleaseSafe zmenu + zmenuctl for arm64 and x86_64 macOS and pack them as
# zmenu-<ver>-darwin-{arm64,amd64}.tar.gz with SHA256SUMS in OUT_DIR (default zig-out/dist).
# Local only: no tags, no uploads. scripts/release.sh writes the formula from these.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${OUT_DIR:-$ROOT/zig-out/dist}"

cd "$ROOT"
VERSION="$(sed -n 's/^ *\.version = "\(.*\)",$/\1/p' build.zig.zon)"
[ -n "$VERSION" ] || { echo "no .version in build.zig.zon" >&2; exit 1; }

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/zmenu-"$VERSION"-darwin-*.tar.gz "$OUT_DIR/SHA256SUMS"

# zig target arch -> release asset arch (Go naming, like the other tap formulas)
for pair in aarch64:arm64 x86_64:amd64; do
  zig_arch="${pair%%:*}"
  arch="${pair##*:}"
  name="zmenu-$VERSION-darwin-$arch"
  zig build -Dtarget="$zig_arch-macos" -Doptimize=ReleaseSafe -p "$stage/out-$arch"
  mkdir -p "$stage/$name"
  cp "$stage/out-$arch/bin/zmenu" "$stage/out-$arch/bin/zmenuctl" LICENSE README.md "$stage/$name/"

  want="$zig_arch"
  [ "$zig_arch" = aarch64 ] && want=arm64
  for bin in zmenu zmenuctl; do
    got="$(lipo -archs "$stage/$name/$bin")"
    [ "$got" = "$want" ] || { echo "$name/$bin: arch $got, want $want" >&2; exit 1; }
  done

  # no ._ AppleDouble files or extended attributes in the archive
  COPYFILE_DISABLE=1 tar -C "$stage" --no-xattrs --uid 0 --gid 0 -czf "$OUT_DIR/$name.tar.gz" "$name"
done

(cd "$OUT_DIR" && shasum -a 256 zmenu-"$VERSION"-darwin-*.tar.gz >SHA256SUMS)
cat "$OUT_DIR/SHA256SUMS"
echo "wrote tarballs to $OUT_DIR"
