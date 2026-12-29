#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Works out the version flags for an s-comm build and writes them to
# $GITHUB_OUTPUT (or prints them).
#
# s-comm has its own version numbers, separate from FluffyChat's: release
# tags look like v0.1.0, and unstable builds (pre-releases) like
# v0.2.1-unstable.3, on the way to 0.2.1. pubspec.yaml keeps upstream's
# version, so upstream merges don't conflict, and the About dialog names it
# as the FluffyChat version we're based on.
#
# Outputs:
#   build_args  flags for `flutter build` (dev builds also get SCOMM_COMMIT)
#   version     the s-comm version, e.g. 0.1.0 or 0.2.1-unstable.3 (empty
#               for dev builds)
#   suffix      file name part for release assets, e.g. 0.1.0 or dev, or
#               $PREVIEW for the preview of a pull request
set -euo pipefail

ref="${1:-}"
pubspec_version=$(sed -nE 's/^version:[[:space:]]*([^[:space:]]+).*/\1/p' pubspec.yaml)
base="${pubspec_version%%+*}"
build_number="${pubspec_version#*+}"
[ "$build_number" = "$pubspec_version" ] && build_number=1
base_define="--dart-define=SCOMM_FLUFFYCHAT_VERSION=$base"

if [[ "$ref" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)(-unstable\.([0-9]+))?$ ]]; then
  major="${BASH_REMATCH[1]}"
  minor="${BASH_REMATCH[2]}"
  patch="${BASH_REMATCH[3]}"
  unstable="${BASH_REMATCH[5]}"
  for part in "$major" "$minor" "$patch"; do
    if [ "$((10#$part))" -gt 99 ]; then
      echo "Each part of $ref must be 99 or less." >&2
      exit 1
    fi
  done
  if [ -n "$unstable" ] && { [ "$((10#$unstable))" -lt 1 ] || [ "$((10#$unstable))" -gt 98 ]; }; then
    echo "The unstable build number of $ref must be 1 to 98." >&2
    exit 1
  fi
  # A FluffyChat tag that came along with an upstream merge isn't ours.
  if git ls-remote --exit-code --tags https://github.com/krille-chan/fluffychat.git \
    "refs/tags/$ref" > /dev/null 2>&1; then
    echo "$ref is a FluffyChat tag, not an s-comm release." >&2
    exit 1
  fi
  version="$((10#$major)).$((10#$minor)).$((10#$patch))"
  # Android needs a rising versionCode: 1MMmmppUU, where UU is the unstable
  # build's number, or 99 for the release, which comes after all of them
  # (0.2.1-unstable.3 is 100020103, 0.2.1 is 100020199). That's above every
  # earlier code: dev builds (upstream's build number times 100) and the
  # releases up to 0.2.0, which were 1000000 plus the version.
  if [ -n "$unstable" ]; then
    version="$version-unstable.$((10#$unstable))"
    build=$((10#$unstable))
  else
    build=99
  fi
  code=$((100000000 + 10#$major * 1000000 + 10#$minor * 10000 + 10#$patch * 100 + build))
  build_args="--build-name=$version --build-number=$code --dart-define=SCOMM_VERSION=$version $base_define"
  suffix="$version"
elif [ -n "$ref" ] && [[ "$ref" == v* ]]; then
  echo "Tag $ref doesn't look like vX.Y.Z or vX.Y.Z-unstable.N." >&2
  exit 1
else
  version=""
  build_args="--build-number=$((build_number * 100)) $base_define"
  # Dev builds name their commit in the About dialog.
  commit=$(git rev-parse HEAD 2> /dev/null || true)
  if [ -n "$commit" ]; then
    build_args="$build_args --dart-define=SCOMM_COMMIT=$commit"
  fi
  suffix="${PREVIEW:-dev}"
fi

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "build_args=$build_args"
    echo "version=$version"
    echo "suffix=$suffix"
  } >> "$GITHUB_OUTPUT"
else
  echo "build_args=$build_args"
  echo "version=$version"
  echo "suffix=$suffix"
fi
