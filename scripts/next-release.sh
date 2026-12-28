#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Prints the tag HEAD should be released as, e.g. v0.2.1, or nothing when
# there's nothing to release. Needs a full clone with tags.
#
#   next-release.sh auto                 the next patch version, if anything
#                                        that ends up in the app has changed
#   next-release.sh patch|minor|major    that version, unless HEAD already is
#                                        a release
#   next-release.sh unstable             the next unstable build on the way to
#                                        the next patch version, like
#                                        v0.2.1-unstable.3, if anything that
#                                        ends up in the app has changed since
#                                        the last release or unstable build
set -euo pipefail

bump="${1:-auto}"
fluffychat="${FLUFFYCHAT_GIT:-https://github.com/krille-chan/fluffychat.git}"
version_tag='^v[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{1,2}$'

case "$bump" in
  auto | patch | minor | major | unstable) ;;
  *)
    echo "Usage: $0 [auto|patch|minor|major|unstable]" >&2
    exit 1
    ;;
esac

# Upstream merges can bring FluffyChat's tags along. They aren't ours, and
# s-comm-version.sh refuses to build them.
upstream_tags=$(git ls-remote --tags --refs "$fluffychat" | sed 's|.*refs/tags/||')
is_upstream() { grep -qxF -- "$1" <<< "$upstream_tags"; }

latest=v0.0.0
while read -r tag; do
  if [ -n "$tag" ] && ! is_upstream "$tag"; then latest="$tag"; fi
done < <(git tag --list 'v*' | { grep -E "$version_tag" || true; } | sort -V)

# Whether anything that ends up in the app changed between $1 and HEAD.
# Wrong here only means a release too many or one that waits for the next
# change.
app_changed() {
  ! git diff --quiet "$1" HEAD -- . \
    ':(exclude,glob)**/*.md' \
    ':(exclude).github' \
    ':(exclude).vscode' \
    ':(exclude)test' \
    ':(exclude)integration_test' \
    ':(exclude)nix' \
    ':(exclude)flake.nix' \
    ':(exclude)flake.lock' \
    ':(exclude)scripts/next-release.sh' \
    ':(exclude)scripts/publish-release.sh'
}

if [ "$latest" != v0.0.0 ]; then
  if git merge-base --is-ancestor HEAD "$latest"; then
    echo "HEAD is already in $latest." >&2
    exit 0
  fi
  if [ "$bump" = auto ] && ! app_changed "$latest"; then
    echo "Nothing in the app has changed since $latest." >&2
    exit 0
  fi
fi

IFS=. read -r major minor patch <<< "${latest#v}"
major=$((10#$major)) minor=$((10#$minor)) patch=$((10#$patch))
case "$bump" in
  major) major=$((major + 1)) minor=0 patch=0 ;;
  minor) minor=$((minor + 1)) patch=0 ;;
  *) patch=$((patch + 1)) ;;
esac

# Each part has two digits in Android's versionCode, so 0.2.99 is followed by
# 0.3.0. Numbers FluffyChat has used are skipped.
while true; do
  if [ "$patch" -gt 99 ]; then patch=0 minor=$((minor + 1)); fi
  if [ "$minor" -gt 99 ]; then minor=0 major=$((major + 1)); fi
  if [ "$major" -gt 99 ]; then
    echo "Out of version numbers after $latest." >&2
    exit 1
  fi
  next="v$major.$minor.$patch"
  is_upstream "$next" || break
  patch=$((patch + 1))
done

if [ "$bump" = unstable ]; then
  # The unstable builds on the way to $next so far, the newest last.
  unstable_tag="^${next//./\\.}-unstable\\.[0-9]+\$"
  previous=$(git tag --list "$next-unstable.*" | { grep -E "$unstable_tag" || true; } |
    sort -t . -k 4 -n | tail -n 1)
  since="${previous:-$latest}"
  if [ "$since" != v0.0.0 ]; then
    if git merge-base --is-ancestor HEAD "$since"; then
      echo "HEAD is already in $since." >&2
      exit 0
    fi
    if ! app_changed "$since"; then
      echo "Nothing in the app has changed since $since." >&2
      exit 0
    fi
  fi
  number=$((${previous##*.} + 1))
  # Android's versionCode has two digits for it, and 99 is the release's.
  if [ "$number" -gt 98 ]; then
    echo "$next already has 98 unstable builds: release it to start on the next one." >&2
    exit 1
  fi
  next="$next-unstable.$number"
fi
echo "$next"
