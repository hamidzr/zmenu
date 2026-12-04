#!/bin/bash
# Write the zmenu Homebrew formula into the latentbyte/homebrew-tap checkout (TAP_DIR, default
# ../homebrew-tap).
#
#   scripts/release.sh            tag + push v<ver>, build prebuilt arm64/x86_64 tarballs
#                                 (scripts/dist.sh) and write a formula that installs them, so
#                                 `brew install` needs no Zig or Xcode tools
#   scripts/release.sh --source   tag + push v<ver> and write the source-build formula (zig build)
#   --dry-run                     no git checks, no tag push, no downloads; creates TAP_DIR/Formula
#                                 (point TAP_DIR at a temp dir); --source gets a placeholder sha256
#
# Nothing is uploaded and the tap is not committed: the script prints the release upload command.
# Review the formula, upload, then commit and push the tap yourself.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAP_DIR="${TAP_DIR:-$ROOT/../homebrew-tap}"
OUT_DIR="${OUT_DIR:-$ROOT/zig-out/dist}"
REPO="hamidzr/zmenu"
TAP_REPO="latentbyte/homebrew-tap"

mode=binary
dry_run=0
for arg in "$@"; do
  case "$arg" in
    --source) mode=source ;;
    --dry-run) dry_run=1 ;;
    *) echo "usage: scripts/release.sh [--source] [--dry-run]" >&2; exit 2 ;;
  esac
done

cd "$ROOT"
VERSION="$(sed -n 's/^ *\.version = "\(.*\)",$/\1/p' build.zig.zon)"
[ -n "$VERSION" ] || { echo "no .version in build.zig.zon" >&2; exit 1; }
TAG="v$VERSION"
# formula macOS floor follows macos_min in build.zig
MACOS_MAJOR="$(sed -n 's/^pub const macos_min.*\.major = \([0-9]*\),.*/\1/p' build.zig)"
case "$MACOS_MAJOR" in
  13) MACOS_MIN=ventura ;;
  14) MACOS_MIN=sonoma ;;
  15) MACOS_MIN=sequoia ;;
  26) MACOS_MIN=tahoe ;;
  *) echo "no Homebrew macOS name for build.zig macos_min major '$MACOS_MAJOR'" >&2; exit 1 ;;
esac

if [ "$dry_run" = 1 ]; then
  mkdir -p "$TAP_DIR/Formula"
else
  [ -d "$TAP_DIR/Formula" ] || { echo "tap checkout not found: $TAP_DIR" >&2; exit 1; }
  if [ -n "$(git status --porcelain)" ]; then
    echo "working tree is dirty; commit first" >&2
    exit 1
  fi
  if [ "$(git rev-parse HEAD)" != "$(git rev-parse '@{u}')" ]; then
    echo "HEAD is not pushed; push main first" >&2
    exit 1
  fi
  if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    git tag -a "$TAG" -m "zmenu $VERSION"
  fi
  if [ "$(git rev-parse "$TAG^{commit}")" != "$(git rev-parse HEAD)" ]; then
    echo "$TAG exists on another commit" >&2
    exit 1
  fi
  git push origin "refs/tags/$TAG"
fi

FORMULA="$TAP_DIR/Formula/zmenu.rb"
TEST_BLOCK='  test do
    assert_match "ipc-protocol", shell_output("#{bin}/zmenu --version")
    assert_path_exists bin/"zmenuctl"
  end'

if [ "$mode" = source ]; then
  URL="https://github.com/$REPO/archive/refs/tags/$TAG.tar.gz"
  if [ "$dry_run" = 1 ]; then
    SHA="0000000000000000000000000000000000000000000000000000000000000000"
  else
    SHA="$(curl -fsSL "$URL" | shasum -a 256 | cut -d' ' -f1)"
  fi
  cat >"$FORMULA" <<EOF
class Zmenu < Formula
  desc "Fast native fuzzy menu for macOS, a dmenu alternative"
  homepage "https://latentbyte.com/products/zmenu"
  url "$URL"
  sha256 "$SHA"
  license "MIT"
  head "https://github.com/$REPO.git", branch: "main"

  depends_on "zig" => :build
  depends_on macos: :$MACOS_MIN

  conflicts_with "combo-switcher", because: "both install a zmenu binary"

  def install
    system "zig", "build", *std_zig_args
  end

$TEST_BLOCK
end
EOF
  echo "wrote $FORMULA (source build) for $TAG"
  echo "test: brew install --build-from-source $FORMULA && brew test zmenu"
  exit 0
fi

OUT_DIR="$OUT_DIR" scripts/dist.sh
for arch in arm64 amd64; do
  tarball="$OUT_DIR/zmenu-$VERSION-darwin-$arch.tar.gz"
  bin_dir="$(mktemp -d)"
  tar -C "$bin_dir" -xzf "$tarball"
  run=("$bin_dir/zmenu-$VERSION-darwin-$arch/zmenu" --version)
  if [ "$arch" = amd64 ] && [ "$(uname -m)" = arm64 ]; then
    run=(arch -x86_64 "${run[@]}")
  elif [ "$arch" = arm64 ] && [ "$(uname -m)" != arm64 ]; then
    echo "$arch: cannot run on this $(uname -m) host, skipping --version check" >&2
    run=()
  fi
  if [ "${#run[@]}" -gt 0 ]; then
    got="$("${run[@]}" | head -1)"
    echo "$arch: $got"
    # a release build must report the bare version, not +<n>.g<sha> dev metadata
    if [ "$dry_run" = 0 ] && [ "$got" != "zmenu $VERSION" ]; then
      echo "$tarball: --version is '$got', want 'zmenu $VERSION'" >&2
      exit 1
    fi
  fi
  rm -rf "$bin_dir"
done

SHA_ARM="$(shasum -a 256 "$OUT_DIR/zmenu-$VERSION-darwin-arm64.tar.gz" | cut -d' ' -f1)"
SHA_INTEL="$(shasum -a 256 "$OUT_DIR/zmenu-$VERSION-darwin-amd64.tar.gz" | cut -d' ' -f1)"
RELEASE_TAG="zmenu-$TAG"
BASE="https://github.com/$TAP_REPO/releases/download/$RELEASE_TAG"

cat >"$FORMULA" <<EOF
class Zmenu < Formula
  desc "Fast native fuzzy menu for macOS, a dmenu alternative"
  homepage "https://latentbyte.com/products/zmenu"
  # brew style rejects url inside on_arm/on_intel, so pick the tarball here
  if Hardware::CPU.arm?
    url "$BASE/zmenu-$VERSION-darwin-arm64.tar.gz"
    sha256 "$SHA_ARM"
  else
    url "$BASE/zmenu-$VERSION-darwin-amd64.tar.gz"
    sha256 "$SHA_INTEL"
  end
  version "$VERSION"
  license "MIT"

  depends_on macos: :$MACOS_MIN

  conflicts_with "combo-switcher", because: "both install a zmenu binary"

  def install
    bin.install "zmenu", "zmenuctl"
  end

$TEST_BLOCK
end
EOF

echo "wrote $FORMULA (prebuilt) for $TAG"
echo "upload: gh release create $RELEASE_TAG --repo $TAP_REPO --title 'zmenu $VERSION' \\"
echo "  --notes 'zmenu $VERSION prebuilt binaries' $OUT_DIR/zmenu-$VERSION-darwin-*.tar.gz $OUT_DIR/SHA256SUMS"
echo "then: brew install $FORMULA && brew test zmenu"
