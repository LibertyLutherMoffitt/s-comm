#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Turns this checkout into "s-comm test", an app of its own that can be
# installed beside s-comm and keeps its own data. Only for the preview builds
# of a pull request (.github/workflows/preview.yaml): it edits files, so don't
# commit what it leaves.
set -euo pipefail
cd "$(dirname "$0")/.."

# Replaces $2 with $3 in the file $1, and fails if it isn't there any more.
swap() {
  if ! grep -qF -- "$2" "$1"; then
    echo "::error::$1 has no '$2' any more: update scripts/make-preview.sh." >&2
    exit 1
  fi
  python3 - "$@" << 'PYTHON'
import sys

path, old, new = sys.argv[1:]
with open(path, encoding="utf-8", newline="") as file:
    text = file.read()
with open(path, "w", encoding="utf-8", newline="") as file:
    file.write(text.replace(old, new))
PYTHON
}

swap lib/config/setting_keys.dart \
  "'chat.fluffy.application_name', 's-comm'" \
  "'chat.fluffy.application_name', 's-comm test'"

# Whose notifications they are on Windows.
swap lib/config/app_config.dart \
  "String appId = 'top.ws42.scomm'" "String appId = 'top.ws42.scomm.preview'"
swap lib/config/app_config.dart \
  'b6f1e8c2-5a3d-4f7e-9c21-3d8a4e6b0f52' 'b1f4c7d2-6e35-4a98-8d0b-57c2e9a4f613'

swap android/app/build.gradle.kts \
  'applicationId = "top.ws42.scomm"' 'applicationId = "top.ws42.scomm.preview"'
swap android/app/google-services.json \
  '"package_name": "top.ws42.scomm"' '"package_name": "top.ws42.scomm.preview"'
manifest=android/app/src/main/AndroidManifest.xml
swap "$manifest" 'android:label="s-comm"' 'android:label="s-comm test"'
# Both apps answer a login in the browser, so Android asks which one.
swap "$manifest" 'android:label="flutter_web_auth"' 'android:label="s-comm test"'

# The product name is also the name of the data folder.
swap windows/runner/Runner.rc \
  'VALUE "ProductName", "s-comm"' 'VALUE "ProductName", "s-comm test"'
swap windows/runner/main.cpp 'L"s-comm"' 'L"s-comm test"'
swap windows/installer.iss \
  '{{7C2E5B1A-93D4-4F6E-A8B0-2D51C9E3F7A4}' '{{3A9D6E42-5B17-4C80-9F2E-81C4D7A06B35}'
swap windows/installer.iss 'AppName=s-comm' 'AppName=s-comm test'
swap windows/installer.iss 'AppVerName=s-comm ' 'AppVerName=s-comm test '
swap windows/installer.iss '{autopf}\s-comm' '{autopf}\s-comm test'
swap windows/installer.iss '{autoprograms}\s-comm' '{autoprograms}\s-comm test'
swap windows/installer.iss '{autodesktop}\s-comm' '{autodesktop}\s-comm test'

swap linux/CMakeLists.txt '"top.ws42.SComm"' '"top.ws42.SCommTest"'
swap linux/my_application.cc '"s-comm"' '"s-comm test"'
