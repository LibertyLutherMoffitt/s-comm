# livekit_ffi's build hook downloads LiveKit's prebuilt Rust library from
# GitHub, which the Nix sandbox doesn't allow. The hook uses a library that
# already sits in the package root instead ("local mode"), so put it there.
#
# When pubspec.lock moves to a new livekit_ffi, add hashes from
#   nix-prefetch-url https://github.com/livekit/rust-sdks/releases/download/livekit-ffi/v<version>/build-<x86_64|aarch64>-unknown-linux-gnu.zip
{
  lib,
  fetchurl,
  stdenv,
  unzip,
  patchelf,
}:

{ version, src, ... }:

let
  triple =
    {
      x86_64-linux = "x86_64-unknown-linux-gnu";
      aarch64-linux = "aarch64-unknown-linux-gnu";
    }
    .${stdenv.hostPlatform.system};

  hashes =
    {
      "0.16.0" = {
        x86_64-unknown-linux-gnu = "sha256-90hBGUVdq0qvHRdV3JnfMFJZj+rQd31C1z6Om9wCkP8=";
        aarch64-unknown-linux-gnu = "sha256-pmgIcumGWu4kktUHsS6WQd9lTjC/n/1WJ9mHdH+oojE=";
      };
      "0.19.0" = {
        x86_64-unknown-linux-gnu = "sha256-7vDMMz7AXOh6lq7+Waxc3ZeeZpr5ForHPYuoeWHpEz0=";
        aarch64-unknown-linux-gnu = "sha256-13qZt6kEUEvptgC7CVtgsMvhTkwQ68PDj79dtW17bc4=";
      };
    }
    .${version} or (throw "s-comm: add hashes for livekit_ffi ${version} in nix/livekit_ffi.nix");

  prebuilt = fetchurl {
    url = "https://github.com/livekit/rust-sdks/releases/download/livekit-ffi/v${version}/build-${triple}.zip";
    hash = hashes.${triple};
    meta.sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
in
stdenv.mkDerivation {
  pname = "livekit_ffi";
  inherit version src;
  passthru = src.passthru;

  nativeBuildInputs = [
    unzip
    patchelf
  ];

  installPhase = ''
    runHook preInstall
    cp -r ./ -T "$out/"
    unzip -o ${prebuilt} liblivekit_ffi.so -d "$out/"
    chmod +w "$out/liblivekit_ffi.so"
    patchelf --set-rpath ${lib.makeLibraryPath [ stdenv.cc.cc.lib ]} "$out/liblivekit_ffi.so"
    runHook postInstall
  '';

  dontFixup = true;
}
