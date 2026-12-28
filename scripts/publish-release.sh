#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Publishes the files in dist/ as the GitHub release TAG of commit SHA, and
# moves `stable` to it. An unstable build (TAG like v0.2.1-unstable.3) is
# published as a pre-release instead, which only apps with "Get unstable
# updates" on take, and leaves `stable` alone. Safe to run again after it
# failed halfway.
set -euo pipefail
: "${TAG:?}" "${SHA:?}"

# Every app that can update would miss its file otherwise.
version="${TAG#v}"
for file in "$version.apk" "$version-windows-x64-setup.exe" \
  "$version-linux-x64.tar.gz" "$version-linux-arm64.tar.gz" "$version-web.tar.gz"; do
  if [ ! -s "dist/s-comm-$file" ]; then
    echo "::error::dist/s-comm-$file is missing."
    exit 1
  fi
done

unstable=false
case "$TAG" in *-unstable.*) unstable=true ;; esac

if gh release view "$TAG" > /dev/null 2>&1; then
  echo "$TAG is already released."
elif [ "$unstable" = true ]; then
  gh release create "$TAG" dist/* \
    --target "$SHA" \
    --title "s-comm $version (unstable)" \
    --generate-notes \
    --prerelease \
    --latest=false
else
  # Apps update to the release marked latest. Run again late, an old one must
  # not take that from a newer one.
  releases=$( (gh release list --exclude-drafts --exclude-pre-releases --limit 100 \
    --json tagName --jq '.[].tagName'; echo "$TAG") | sort -uV)
  newest=$(tail -n 1 <<< "$releases")
  latest=true
  if [ "$newest" != "$TAG" ]; then latest=false; fi
  # What's new since the last release, not since its unstable builds.
  previous=$(grep -B 1 -xF -- "$TAG" <<< "$releases" | head -n 1)
  notes_from=()
  if [ "$previous" != "$TAG" ]; then notes_from=(--notes-start-tag "$previous"); fi
  # Creates the tag, unless it was pushed. Uploads to a draft first, so nobody
  # sees a release without its files.
  gh release create "$TAG" dist/* \
    --target "$SHA" \
    --title "s-comm $version" \
    --generate-notes "${notes_from[@]}" \
    --latest="$latest"
fi

if [ "$unstable" = true ]; then exit 0; fi

# Fast-forward only: refuses if stable has commits the release lacks.
git fetch --quiet origin stable
if git merge-base --is-ancestor "$SHA" FETCH_HEAD; then
  echo "stable already has $TAG."
else
  git push origin "$SHA:refs/heads/stable"
fi
