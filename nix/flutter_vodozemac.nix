# Builds flutter_vodozemac's Rust library for the Linux app. nixpkgs ships a
# builder for this package, but only knows the cargo hashes of versions up to
# 0.8.x. When pubspec.lock moves to a new flutter_vodozemac, add its hash here
# (build once, copy the hash from the mismatch error).
{
  lib,
  rustPlatform,
  writeText,
  stdenv,
}:

{ version, src, ... }:

let
  rustDep = rustPlatform.buildRustPackage {
    pname = "flutter_vodozemac-rs";
    inherit version src;
    sourceRoot = "${src.name}/rust";

    cargoHash =
      {
        "0.10.0" = "sha256-34u7EA8cavlYHGCWUm62ElupeI/xZWBsks5pUOmZr78=";
      }
      .${version}
        or (throw "s-comm: add a cargoHash for flutter_vodozemac ${version} in nix/flutter_vodozemac.nix");

    passthru.libraryPath = "lib/libvodozemac_bindings_dart.so";
  };

  fakeCargokitCmake = writeText "FakeCargokit.cmake" ''
    function(apply_cargokit target manifest_dir lib_name any_symbol_name)
      set("''${target}_cargokit_lib" ${rustDep}/${rustDep.passthru.libraryPath} PARENT_SCOPE)
    endfunction()
  '';
in
stdenv.mkDerivation {
  pname = "flutter_vodozemac";
  inherit version src;
  passthru = src.passthru // {
    # Reused by ./vodozemac-wasm.nix.
    inherit (rustDep) cargoDeps;
  };

  # From nixpkgs: load the library from the Nix store instead of next to the
  # executable.
  patches = [ ./flutter_vodozemac-lib-path.patch ];

  postPatch = ''
    cp ${fakeCargokitCmake} cargokit/cmake/cargokit.cmake
  '';

  installPhase = ''
    runHook preInstall
    cp -r ./ "$out"
    runHook postInstall
  '';
}
