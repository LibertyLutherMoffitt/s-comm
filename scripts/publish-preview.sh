#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Publishes the files in dist/ as the pre-release preview-pr-PR of commit SHA,
# in place of the last one. Its tag isn't a version, so no app takes it for an
# update, and `stable` and the latest release stay as they are.
set -euo pipefail
: "${PR:?}" "${SHA:?}"

tag="preview-pr-$PR"
shopt -s nullglob
files=(dist/*)
if [ "${#files[@]}" -lt 6 ]; then
  echo "::error::Some builds are missing: ${files[*]}"
  exit 1
fi

if gh release view "$tag" > /dev/null 2>&1; then
  gh release delete "$tag" --yes --cleanup-tag
fi
gh release create "$tag" "${files[@]}" \
  --target "$SHA" \
  --title "Preview of #$PR" \
  --notes "Test builds of #$PR at $SHA, made before it is merged.

They install as **s-comm test**, beside the normal s-comm and with their own login. They don't update themselves, and no other app updates to them. Notifications may not arrive in them on Android.

This page is replaced when the pull request changes, and goes away when it is closed." \
  --prerelease \
  --latest=false
