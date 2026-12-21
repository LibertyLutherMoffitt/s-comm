#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Works out the version flags for an s-comm build and writes them to
# $GITHUB_OUTPUT (or prints them).
#
# s-comm release tags look like v2.12.0-scomm.1: the FluffyChat version we're
# based on, then our own release number. The base must match pubspec.yaml.
#
# Outputs:
#   build_args  flags for `flutter build`
#   version     the s-comm version, e.g. 2.12.0-scomm.1 (empty for dev builds)
#   suffix      file name part for release assets, e.g. 2.12.0-scomm.1 or dev
set -euo pipefail

ref="${1:-}"
pubspec_version=$(sed -nE 's/^version:[[:space:]]*([^[:space:]]+).*/\1/p' pubspec.yaml)
base="${pubspec_version%%+*}"
build_number="${pubspec_version#*+}"
[ "$build_number" = "$pubspec_version" ] && build_number=1

if [[ "$ref" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)-scomm\.([0-9]+)$ ]]; then
  tag_base="${BASH_REMATCH[1]}"
  release="${BASH_REMATCH[2]}"
  if [ "$tag_base" != "$base" ]; then
    echo "Tag $ref is based on $tag_base, but pubspec.yaml says $base." >&2
    exit 1
  fi
  if [ "$release" -gt 99 ]; then
    echo "s-comm release number $release is too big (max 99)." >&2
    exit 1
  fi
  version="$base-scomm.$release"
  # Android needs a rising versionCode: upstream's build number times 100,
  # plus our release number.
  code=$((build_number * 100 + release))
  build_args="--build-name=$base --build-number=$code --dart-define=SCOMM_VERSION=$version"
  suffix="$version"
elif [ -n "$ref" ] && [[ "$ref" == v* ]]; then
  echo "Tag $ref doesn't look like vX.Y.Z-scomm.N." >&2
  exit 1
else
  version=""
  build_args="--build-number=$((build_number * 100))"
  suffix="dev"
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
