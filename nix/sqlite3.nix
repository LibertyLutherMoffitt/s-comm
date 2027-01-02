# sqlite3's build hook downloads a prebuilt SQLCipher (pubspec.yaml asks for
# `source: sqlcipher`) from GitHub, which the Nix sandbox doesn't allow.
# nixpkgs has a builder for this, but only for versions up to 3.9.2, and 3.9.4
# renamed the library types its patch looks for. This one takes nixpkgs'
# own SQLCipher from the system instead, so there is no hash to update.
{
  lib,
  sqlcipher,
  sqlite,
  stdenv,
  writeScript,
}:

{ version, src, ... }:

stdenv.mkDerivation (finalAttrs: {
  pname = "sqlite3";
  inherit version src;
  inherit (src) passthru;

  setupHook = writeScript "${finalAttrs.pname}-setup-hook" ''
    sqliteFixupHook() {
      runtimeDependencies+=('${lib.getLib sqlite}')
      runtimeDependencies+=('${lib.getLib sqlcipher}')
    }

    preFixupHooks+=(sqliteFixupHook)
  '';

  postPatch = ''
    substituteInPlace lib/src/hook/compile/description.dart \
      --replace-fail "return fromGitHub(LibraryType.sqlite3);" "return LookupSystem('sqlite3');" \
      --replace-fail "return fromGitHub(LibraryType.sqlcipher4);" "return LookupSystem('sqlcipher');"
  '';

  installPhase = ''
    runHook preInstall
    cp --recursive . "$out"
    runHook postInstall
  '';
})
