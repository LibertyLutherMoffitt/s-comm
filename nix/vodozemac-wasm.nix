# vodozemac (Matrix encryption) compiled to WebAssembly for the web build.
# From nixpkgs' fluffychat/vodozemac-wasm.nix; upstream downloads a prebuilt
# copy in scripts/prepare-web.sh instead. wasm-bindgen-cli must match the
# wasm-bindgen version in flutter_vodozemac's rust/Cargo.lock.
{
  lib,
  stdenv,
  symlinkJoin,
  buildPackages,
  rustc,
  rustPlatform,
  cargo,
  flutter,
  flutter_rust_bridge_codegen,
  which,
  wasm-pack,
  wasm-bindgen-cli_0_2_130,
  binaryen,
  writableTmpDirAsHomeHook,
  runCommand,
  removeReferencesTo,
  pubSources,
}:

let
  pubCache = runCommand "s-comm-pub-cache" { } ''
    mkdir -p $out/hosted/pub.dev
    pushd $out/hosted/pub.dev
      ${lib.concatMapAttrsStringSep "; " (
        _: p:
        "ln -s ${p} ./${if lib.hasPrefix "pub-" p.name then lib.removePrefix "pub-" p.name else p.name}"
      ) pubSources}
    popd
  '';

  # wasm-pack doesn't take 'RUST_SRC_PATH' into consideration
  sysroot = symlinkJoin {
    name = "rustc_unwrapped_with_libsrc";
    paths = [ buildPackages.rustc.unwrapped ];
    postBuild = ''
      mkdir -p $out/lib/rustlib/src/rust
      ln -s ${rustPlatform.rustLibSrc} $out/lib/rustlib/src/rust/library
    '';
  };
  rustcWithLibSrc = buildPackages.rustc.override { inherit sysroot; };
in
stdenv.mkDerivation {
  pname = "vodozemac-wasm";
  inherit (pubSources.vodozemac) version;

  # The Dart bindings and the Rust crate come from the same repository.
  unpackPhase = ''
    runHook preUnpack
    cp -r ${pubSources.flutter_vodozemac}/rust ./rust
    cp -r ${pubSources.vodozemac} ./dart
    chmod -R +rwx .
    runHook postUnpack
  '';

  # Drop dev_dependencies so pub doesn't try to fetch them.
  postPatch = ''
    sed -i '/^dev_dependencies:/,/^$/d' dart/pubspec.yaml
  '';

  cargoRoot = "rust";

  cargoDeps = symlinkJoin {
    # The name that the .cargo/config.toml in cargoDeps points to.
    name = "cargo-vendor-dir";
    paths = [ pubSources.flutter_vodozemac.passthru.cargoDeps ];
    # `-Z build-std=std,panic_abort` rebuilds std, which needs its vendored deps.
    postBuild = ''
      for crate in ${rustPlatform.rustVendorSrc}/*; do
        [ -e "$out/''${crate##*/}" ] || ln -s "$crate" $out/
      done
    '';
  };

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    rustcWithLibSrc
    rustc.llvmPackages.lld
    cargo
    flutter
    flutter_rust_bridge_codegen
    which
    wasm-pack
    wasm-bindgen-cli_0_2_130
    binaryen
    writableTmpDirAsHomeHook
    removeReferencesTo
  ];

  buildPhase = ''
    runHook preBuild

    export PUB_CACHE=$TMPDIR/pub-cache
    mkdir -p $PUB_CACHE/hosted
    ln -s ${pubCache}/hosted/pub.dev $PUB_CACHE/hosted/pub.dev

    pushd dart
      dart pub get --offline
    popd
    RUST_LOG=info flutter_rust_bridge_codegen build-web \
      --dart-root $(realpath ./dart) --rust-root $(realpath ./rust) --release

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r dart/web/pkg/vodozemac_bindings_dart* $out/
    runHook postInstall
  '';

  # Keep rustc out of the web app's closure.
  preFixup = ''
    find $out -name "*.wasm" -exec remove-references-to -t ${sysroot} {} +
  '';

  env.RUSTC_BOOTSTRAP = 1; # `-Z build-std=std,panic_abort` needs nightly features
}
