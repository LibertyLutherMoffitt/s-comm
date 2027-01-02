# flutter_webrtc downloads a prebuilt libwebrtc at CMake time, which the Nix
# sandbox doesn't allow. nixpkgs has a builder for this, but only for older
# versions, and 1.7.0 moved the download (webrtc-sdk/webrtc-build releases,
# new CMake logic). This hands CMake the prebuilt library from the store.
#
# When pubspec.lock moves to a new flutter_webrtc: take binary_version from
# its third_party/libwebrtc_version.ini and the hashes from
#   nix-prefetch-url --unpack https://github.com/webrtc-sdk/webrtc-build/releases/download/<binary_version>/libwebrtc-linux-<x64|arm64>-release.zip
{
  applyPatches,
  fetchzip,
  lib,
  libdrm,
  libgbm,
  pulseaudio,
  stdenvNoCC,
}:

{ version, src, ... }:

let
  libwebrtcInfo =
    {
      "1.7.0" = {
        version = "m150.7871.09";
        hashes = {
          x64 = "sha256-yoY9l0Lu1TP4zYtoip6kT4+pEPWFi+rG0qejG56gzPE=";
          arm64 = "sha256-SOzazyMSGUzTsJCC9fIEmI/+3uv8ZHZ+chc97/EsQ/U=";
        };
      };
      "1.8.0" = {
        version = "m150.7871.10";
        hashes = {
          x64 = "sha256-YawBVNMstdvvYZ+5nhpoKuaHw8Eg6mJtgM1A0sBX7DY=";
          arm64 = "sha256-Wo0CmJgliEfr38Mt2kwrqnsVzUY/nYo9YrwzN9I1IGo=";
        };
      };
    }
    .${version}
      or (throw "s-comm: add libwebrtc info for flutter_webrtc ${version} in nix/flutter_webrtc.nix");

  arch =
    {
      x86_64-linux = "x64";
      aarch64-linux = "arm64";
    }
    .${stdenvNoCC.hostPlatform.system};

  libwebrtc = applyPatches {
    pname = "libwebrtc";
    version = libwebrtcInfo.version;
    src = fetchzip {
      url = "https://github.com/webrtc-sdk/webrtc-build/releases/download/${libwebrtcInfo.version}/libwebrtc-linux-${arch}-release.zip";
      hash = libwebrtcInfo.hashes.${arch};
      meta.sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
    postPatch = ''
      patchelf lib/libwebrtc.so --add-rpath ${
        lib.makeLibraryPath [
          libdrm
          libgbm
        ]
      }
    '';
  };
in
stdenvNoCC.mkDerivation {
  pname = "flutter_webrtc";
  inherit version src;

  passthru = src.passthru // {
    inherit libwebrtc;
  };

  propagatedBuildInputs = [ pulseaudio.dev ];

  # Under Wayland, building the screen list opened a portal session of its
  # own, so screen sharing asked the user to pick twice (on portals without
  # restore tokens, such as Jay's). See the patch for details.
  #
  # The second adds the sound of one app for screen sharing, which
  # lib/s_comm/screen_share_sound.dart asks for (see that patch's header).
  patches = [
    ./flutter_webrtc-wayland-single-portal.patch
    ./flutter_webrtc-app-audio.patch
  ];

  # CMake skips the download when the zip path exists, and skips extracting
  # when third_party/libwebrtc exists.
  postPatch = ''
    substituteInPlace third_party/CMakeLists.txt \
      --replace-fail \
        'set(ZIPFILE "''${LIBWEBRTC_THIRD_PARTY_DIR}/downloads/''${LIBWEBRTC_ASSET}.zip")' \
        'set(ZIPFILE "${libwebrtc}")'
    ln -s ${libwebrtc} third_party/libwebrtc
  '';

  installPhase = ''
    runHook preInstall
    cp -r ./ -T "$out/"
    runHook postInstall
  '';

  meta.platforms = lib.platforms.linux;
}
