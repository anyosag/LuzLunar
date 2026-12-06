#!/bin/bash
# [fork] Replaces the prebuilt libSDL3.dylib from moonlight-qt-deps with the same SDL release built
# with libusb, so controllers that present an Xbox 360 interface (USB class 255, subclass 93) work on
# macOS, which has no driver for them: 8BitDo's Ultimate 2C Wireless receiver (0x2dc8/0x310a), wired
# third-party Xbox 360 pads. SDL's own HIDAPI path reads them through libusb ("On macOS we want to use
# libusb if possible for Xbox controllers that are not supported by the OS", src/hidapi/SDL_hidapi.c),
# but moonlight-qt-deps builds SDL with -DSDL_HIDAPI_LIBUSB=OFF (its build-sdl.sh), so it's compiled
# out. Everything else matches that script: the same release, Release, macOS 13, arm64 and x86_64,
# SDL_MAC_NO_SANDBOX, LTO, and the @rpath install name sdl2-compat loads.
#
# libusb is linked in statically. SDL's default (SDL_HIDAPI_LIBUSB_SHARED) would dlopen it at run
# time by the absolute path CMake found it at (Homebrew's, say), which isn't there on another Mac.
#
# Usage: build-sdl3-libusb.sh <SOURCE_ROOT>. Run after setup-deps.py; replaces
# <SOURCE_ROOT>/libs/mac/lib/libSDL3.dylib. A finished build is kept in LUZLUNAR_SDL_CACHE (default
# ~/Library/Caches/LuzLunar-sdl3) under a key of the versions and this script, and reused.
set -euo pipefail
# With pipefail, never pipe a tool into a grep that stops early (-q, -m): the tool gets SIGPIPE and
# the pipeline fails though grep matched. The checks below read whole outputs instead (grep -c, or
# grep on the file itself)

SOURCE_ROOT=${1:?usage: build-sdl3-libusb.sh <SOURCE_ROOT>}
DEPS_LIB="$SOURCE_ROOT/libs/mac/lib"

# Pinned sources. SDL must be the build the prebuilt libSDL3.dylib is (checked below), so the
# headers in libs/mac/include and sdl2-compat match it. moonlight-qt-deps builds SDL from its SDL
# submodule, which since v22 is a commit on release-3.4.x between releases (3.4.21 is SDL's
# version for development after 3.4.20), so SDL is fetched by that commit with git: the commit ID
# pins the content as a tarball's SHA-256 would. It's the deps repository's submodule commit at
# its tag (git -C moonlight-qt-deps submodule status SDL)
SDL_VERSION=3.4.21
SDL_GIT=https://github.com/libsdl-org/SDL.git
SDL_COMMIT=ae7dae5b630d870d02795878d0109d67c212518e
LIBUSB_VERSION=1.0.29
LIBUSB_URL="https://github.com/libusb/libusb/releases/download/v$LIBUSB_VERSION/libusb-$LIBUSB_VERSION.tar.bz2"
LIBUSB_SHA256=5977fc950f8d1395ccea9bd48c06b3f808fd3c2c961b44b0c2e6e29fc3a70a85
MACOS_MIN=13.0
ARCHS="arm64;x86_64"

fail()
{
	echo "[sdl3-libusb] $1" 1>&2
	exit 1
}

[ -f "$DEPS_LIB/libSDL3.dylib" ] || fail "No $DEPS_LIB/libSDL3.dylib: run setup-deps.py first"

# The prebuilt says which build it is ("SDL-3.4.21-ae7dae5"); a deps update to another SDL needs
# this script's pins updated with it
PREBUILT=$(grep -a -o -m1 -E 'SDL-3\.[0-9]+\.[0-9]+-[0-9a-f]+' "$DEPS_LIB/libSDL3.dylib" || true)
case "$PREBUILT" in
  "SDL-$SDL_VERSION-${SDL_COMMIT:0:7}") ;;
  *) fail "moonlight-qt-deps' libSDL3.dylib is '$PREBUILT', not SDL-$SDL_VERSION-${SDL_COMMIT:0:7}: update SDL_VERSION and SDL_COMMIT here" ;;
esac

CACHE_ROOT=${LUZLUNAR_SDL_CACHE:-$HOME/Library/Caches/LuzLunar-sdl3}
KEY="sdl-$SDL_VERSION-${SDL_COMMIT:0:12}-libusb-$LIBUSB_VERSION-$(shasum -a 256 "$0" | cut -c1-12)"
CACHED="$CACHE_ROOT/$KEY/libSDL3.dylib"

if [ ! -f "$CACHED" ]; then
  command -v cmake >/dev/null || { echo "[sdl3-libusb] Installing cmake"; brew install cmake; }
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"' EXIT

  fetch()
  {
    curl -fsSL --retry 3 -o "$2" "$1" || fail "Couldn't download $1"
    echo "$3  $2" | shasum -a 256 -c - >/dev/null || fail "$2 doesn't match its pinned SHA-256"
  }
  fetch "$LIBUSB_URL" "$WORK/libusb.tar.bz2" "$LIBUSB_SHA256"
  # Only that commit, without history; the check after it is what makes it the pinned source
  git init -q "$WORK/sdl-src"
  git -C "$WORK/sdl-src" fetch -q --depth 1 "$SDL_GIT" "$SDL_COMMIT" || fail "Couldn't fetch SDL $SDL_COMMIT"
  git -C "$WORK/sdl-src" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$WORK/sdl-src" rev-parse HEAD)" = "$SDL_COMMIT" ] || fail "SDL's checkout isn't $SDL_COMMIT"

  echo "[sdl3-libusb] Building libusb $LIBUSB_VERSION (static, $ARCHS, macOS $MACOS_MIN)"
  tar -xjf "$WORK/libusb.tar.bz2" -C "$WORK"
  (
    cd "$WORK/libusb-$LIBUSB_VERSION"
    # Two -arch flags build both slices in one pass; dependency tracking can't with two
    ./configure --prefix="$WORK/libusb-install" --enable-static --disable-shared --disable-dependency-tracking \
      CC="clang -arch arm64 -arch x86_64" CFLAGS="-O2 -mmacosx-version-min=$MACOS_MIN" >/dev/null
    make -j"$(sysctl -n hw.ncpu)" >/dev/null
    make install >/dev/null
  ) || fail "libusb didn't build"

  echo "[sdl3-libusb] Building SDL $SDL_VERSION with libusb"
  # moonlight-qt-deps' build-sdl.sh, with libusb on and linked statically. The library and header
  # are given outright, so a Homebrew libusb on this machine isn't picked up; LibUSB_LINK_LIBRARIES
  # adds what libusb's own pkg-config Libs.private has on macOS (configure.ac), since a static
  # libusb doesn't bring its frameworks along
  PKG_CONFIG_LIBDIR="$WORK/libusb-install/lib/pkgconfig" PKG_CONFIG_PATH="$WORK/libusb-install/lib/pkgconfig" \
  cmake -S "$WORK/sdl-src" -B "$WORK/sdl-build" \
    -DSDL_INSTALL_DOCS=OFF -DSDL_TEST_LIBRARY=OFF \
    -DSDL_HIDAPI_LIBUSB=ON -DSDL_HIDAPI_LIBUSB_SHARED=OFF \
    -DLibUSB_LIBRARY="$WORK/libusb-install/lib/libusb-1.0.a" \
    -DLibUSB_INCLUDE_PATH="$WORK/libusb-install/include/libusb-1.0" \
    "-DLibUSB_LINK_LIBRARIES=-lobjc;-Wl,-framework,IOKit;-Wl,-framework,CoreFoundation;-Wl,-framework,Security" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOS_MIN \
    -DCMAKE_OSX_ARCHITECTURES="$ARCHS" -DCMAKE_OBJC_FLAGS="-DSDL_MAC_NO_SANDBOX=1" \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON >"$WORK/cmake.log" || { tail -40 "$WORK/cmake.log"; fail "SDL's CMake step failed"; }
  # SDL's summary of what it found, for the log (the check that counts is the nm one below)
  grep -i "libusb" "$WORK/cmake.log" || true
  cmake --build "$WORK/sdl-build" --config Release -j"$(sysctl -n hw.ncpu)" >"$WORK/build.log" || { tail -60 "$WORK/build.log"; fail "SDL didn't build"; }
  cmake --install "$WORK/sdl-build" --config Release --prefix "$WORK/sdl-install" >/dev/null

  BUILT="$WORK/sdl-install/lib/libSDL3.dylib"
  [ -f "$BUILT" ] || BUILT=$(ls "$WORK"/sdl-install/lib/libSDL3.*.dylib | head -1)
  install_name_tool -id @rpath/libSDL3.dylib "$BUILT"

  # libusb is inside, not a dylib the app would have to carry
  LINKED=$(otool -L "$BUILT")
  if [ "$(grep -ci usb <<<"$LINKED" || true)" -gt 0 ]; then
    fail "libSDL3.dylib links a libusb dylib instead of containing it"
  fi
  # A static library's code is only linked in when something calls it, so libusb_init here means
  # SDL was built to use libusb, not just pointed at it
  SYMBOLS=$(nm -arch arm64 "$BUILT" 2>/dev/null || true)
  FOUND=$(grep -c "libusb_init" <<<"$SYMBOLS" || true)
  echo "[sdl3-libusb] $(grep -c "libusb_" <<<"$SYMBOLS" || true) libusb symbols in the arm64 slice, libusb_init among them: $FOUND"
  [ "$FOUND" -gt 0 ] || fail "libSDL3.dylib has no libusb in it: SDL's CMake didn't take it"

  mkdir -p "$(dirname "$CACHED")"
  cp "$BUILT" "$CACHED.tmp" && mv "$CACHED.tmp" "$CACHED"
  echo "[sdl3-libusb] Built and cached as $KEY"
else
  echo "[sdl3-libusb] Using the cached build $KEY"
fi

cp "$CACHED" "$DEPS_LIB/libSDL3.dylib"
echo "[sdl3-libusb] libs/mac/lib/libSDL3.dylib is SDL $SDL_VERSION with libusb $LIBUSB_VERSION"
