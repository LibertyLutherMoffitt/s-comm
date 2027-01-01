# The library that runs programs for the code editor. hook/build.dart downloads
# it, which the Nix sandbox doesn't allow, and takes it from hook/ if it's
# there. To update: take the addresses and checksums from hook/build.dart
# (`nix hash convert --hash-algo sha256 <checksum>`).
{
  lib,
  fetchurl,
  stdenv,
  unzip,
  patchelf,
}:

let
  wheel =
    {
      x86_64-linux = {
        path = "37/86/b15ec450e98047a9a468f6c883ebe3fba259ea6ddd2503f20aa450c3e957/wasmtime-51.0.0-py3-none-manylinux1_x86_64.whl";
        hash = "sha256-y0pIuuPePAypmmfgXeu+S/5IvqfyWsce5C+z/Wge+Tw=";
      };
      aarch64-linux = {
        path = "71/a3/44a3ece3508bd475c20932bb5a7574126c9b68b1a2c41055c53f38b5c1e5/wasmtime-51.0.0-py3-none-manylinux2014_aarch64.whl";
        hash = "sha256-TB6hFcmLGw/m3KX3/rcmkexXD9FTpvlAKSAjMRjKyts=";
      };
    }
    .${stdenv.hostPlatform.system};
in
stdenv.mkDerivation {
  pname = "s-comm-wasmtime";
  version = "51.0.0";

  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/${wheel.path}";
    inherit (wheel) hash;
  };

  nativeBuildInputs = [
    unzip
    patchelf
  ];

  unpackPhase = ''
    unzip $src 'wasmtime/linux-*/_libwasmtime.so'
  '';

  installPhase = ''
    runHook preInstall
    install -D wasmtime/linux-*/_libwasmtime.so $out/libs_comm_wasmtime.so
    patchelf --set-rpath ${lib.makeLibraryPath [ stdenv.cc.cc.lib ]} $out/libs_comm_wasmtime.so
    runHook postInstall
  '';

  dontFixup = true;

  meta.sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
}
