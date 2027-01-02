# s-comm, packaged for Nix. Based on nixpkgs' fluffychat package, plus what
# that package leaves out for the web: the LiveKit E2EE worker, the
# native_executor web worker and native_imaging's Imaging.js/.wasm (upstream
# makes these in scripts/prepare-web.sh). Without the E2EE worker, encrypted
# calls on the web fail as soon as you join.
{
  lib,
  stdenv,
  flutter,
  fetchzip,
  imagemagick,
  libGL,
  libepoxy,
  libayatana-appindicator,
  mpv-unwrapped,
  webkitgtk_4_1,
  copyDesktopItems,
  makeDesktopItem,
  callPackage,
  targetFlutterPlatform ? "linux",
  rev ? "",
}:

let
  src = lib.fileset.toSource {
    root = ../.;
    # Only what the build reads, so editing docs, CI or Nix files alone
    # doesn't rebuild the app.
    fileset = lib.fileset.difference ../. (
      lib.fileset.unions [
        ../flake.nix
        (lib.fileset.maybeMissing ../flake.lock)
        ../nix
        ../.github
        (lib.fileset.fileFilter (file: file.hasExt "md") ../.)
      ]
    );
  };

  # "2.12.0+3582" in pubspec.yaml -> "2.12.0"
  version = lib.head (builtins.match ".*\nversion: ([^+\n]*).*" (builtins.readFile ../pubspec.yaml));

  flutter_vodozemac = callPackage ./flutter_vodozemac.nix { };
  flutter_webrtc = callPackage ./flutter_webrtc.nix { };
  livekit_ffi = callPackage ./livekit_ffi.nix { };
  sqlite3 = callPackage ./sqlite3.nix { };
  wasmtime = callPackage ./wasmtime.nix { };
in
flutter.buildFlutterApplication (
  finalAttrs:
  let
    deps = finalAttrs.finalPackage.pubspecLock.dependencySources;
    depVersion = name: finalAttrs.finalPackage.pubspecLock.dependencyVersions.${name};
  in
  {
    pname = "s-comm-${targetFlutterPlatform}";
    inherit version src targetFlutterPlatform;

    # Same defines as scripts/s-comm-version.sh, plus the commit for the
    # update count on Nix.
    flutterBuildFlags = [
      "--dart-define=SCOMM_FLUFFYCHAT_VERSION=${version}"
    ]
    ++ lib.optional (rev != "") "--dart-define=SCOMM_NIX_REV=${rev}";

    # Read pubspec.lock directly (import-from-derivation; fine outside
    # nixpkgs), so dependency updates need no extra step. Only git
    # dependencies need a hash here: build, then copy the hash from the
    # mismatch error.
    autoPubspecLock = src + "/pubspec.lock";
    gitHashes = {
      flutter_callkit_incoming = "sha256-12y0IvRFetUS8/Q4kwASaMI21YM8gxAe/gvYTFQYyxw=";
    };

    customSourceBuilders = {
      inherit flutter_vodozemac flutter_webrtc livekit_ffi sqlite3;
    }
    # Same workaround as nixpkgs' fluffychat for aarch64-linux.
    // lib.optionalAttrs (stdenv.hostPlatform.system == "aarch64-linux") {
      native_toolchain_cmake =
        { version, src, ... }:
        stdenv.mkDerivation {
          pname = "native_toolchain_cmake";
          inherit version src;
          inherit (src) passthru;
          postPatch = ''
            substituteInPlace cmake/aarch64-linux-gnu.toolchain.cmake \
              --replace-fail "aarch64-linux-gnu-gcc" "gcc" \
              --replace-fail "aarch64-linux-gnu-g++" "g++"
          '';
          installPhase = ''
            runHook preInstall
            mkdir $out
            cp -r ./* $out/
            runHook postInstall
          '';
        };
    };

    meta = {
      description = "s-comm, a FluffyChat fork for ws42.top (Matrix client)";
      homepage = "https://github.com/LibertyLutherMoffitt/s-comm";
      license = lib.licenses.agpl3Plus;
      platforms = lib.platforms.linux;
    }
    // lib.optionalAttrs (targetFlutterPlatform == "linux") {
      mainProgram = "s-comm";
    };
  }
  // lib.optionalAttrs (targetFlutterPlatform == "linux") {
    nativeBuildInputs = [
      imagemagick
      copyDesktopItems
      webkitgtk_4_1
    ];

    # media_kit_video (videos in the app, through video_player_media_kit)
    # links libmpv and libepoxy.
    buildInputs = [
      mpv-unwrapped
      libepoxy
      # tray_manager (the tray icon, lib/s_comm/desktop_tray.dart).
      libayatana-appindicator
    ];

    env.CXXFLAGS = "-include cstdint";

    # libwebrtc dlopen()s libGL.so.1 to import screen-share frames sent as
    # DMA-BUFs. libglvnd isn't on NixOS's default library path, so without
    # this its EGL importer fails to set up, but the stream still accepts
    # DMA-BUFs (Wayland portals such as Jay's offer them) and libwebrtc
    # dereferences the missing importer on the first frame: a SIGSEGV in
    # EglDmaBuf::GetRenderDevice right after a window is picked.
    extraWrapProgramArgs = [
      "--prefix"
      "LD_LIBRARY_PATH"
      ":"
      # media_kit also dlopen()s libmpv for audio and video.
      (lib.makeLibraryPath [
        libGL
        mpv-unwrapped
      ])
    ];

    desktopItems = [
      (makeDesktopItem {
        name = "s-comm";
        exec = "s-comm";
        icon = "s-comm";
        desktopName = "s-comm";
        genericName = "Matrix chat client";
        categories = [
          "Chat"
          "Network"
          "InstantMessaging"
        ];
        # GTK uses the application ID as the Wayland app ID / X11 WM class.
        startupWMClass = "top.ws42.SComm";
      })
    ];

    postPatch = ''
      substituteInPlace linux/CMakeLists.txt \
        --replace-fail "PRIVATE -Wall -Werror" "PRIVATE -Wall"
      cp ${wasmtime}/libs_comm_wasmtime.so hook/
    '';

    postInstall = ''
      for size in 48 64 128 256 512; do
        mkdir -p $out/share/icons/hicolor/''${size}x''${size}/apps
        magick assets/s-comm/logo/png/s-comm-mark-1024.png -resize ''${size}x''${size} \
          $out/share/icons/hicolor/''${size}x''${size}/apps/s-comm.png
      done
      install -Dm644 assets/s-comm/logo/s-comm-mark.svg \
        $out/share/icons/hicolor/scalable/apps/s-comm.svg
    '';
  }
  // lib.optionalAttrs (targetFlutterPlatform == "web") (
    let
      vodozemac-wasm = callPackage ./vodozemac-wasm.nix {
        inherit flutter;
        pubSources = deps;
      };
      nativeImaging = fetchzip {
        url = "https://github.com/famedly/dart_native_imaging/releases/download/v${depVersion "native_imaging"}/native_imaging.zip";
        stripRoot = false;
        hash = "sha256-n8+6nVyYb/BBcSipxZWOzo1mUY4QvqqnD8v9xlIv8EI=";
      };
    in
    {
      preBuild = ''
        cp -r ${vodozemac-wasm} -T ./assets/vodozemac/${depVersion "vodozemac"}
      '';

      postBuild = ''
        # LiveKit's E2EE worker, from the exact livekit_client version in
        # pubspec.lock, with the HKDF patch from scripts/prepare-web.sh
        # (https://github.com/livekit/client-sdk-flutter/issues/974).
        # Compiled inside the app so it resolves through its package_config.
        cp -r ${deps.livekit_client}/web ./livekit_e2ee
        chmod -R +w ./livekit_e2ee
        substituteInPlace livekit_e2ee/e2ee.keyhandler.dart \
          --replace-fail "{'name': 'PBKDF2'.toJS}" "{'name': 'HKDF'.toJS}" \
          --replace-fail "getAlgoOptions('PBKDF2', salt)" "getAlgoOptions('HKDF', salt)"
        substituteInPlace livekit_e2ee/e2ee.utils.dart \
          --replace-fail "{'name': 'PBKDF2'}" "{'name': 'HKDF'}"
        dart compile js livekit_e2ee/e2ee.worker.dart -o build/web/e2ee.worker.dart.js -m

        dart compile js web/native_executor.dart -o build/web/native_executor.js -m

        cp ${nativeImaging}/js/Imaging.js ${nativeImaging}/js/Imaging.wasm build/web/
        rm -f build/web/*.deps build/web/*.js.map
      '';
    }
  )
)
