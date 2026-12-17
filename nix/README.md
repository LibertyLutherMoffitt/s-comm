# Nix packaging

```sh
nix build .#s-comm-linux   # desktop app: result/bin/s-comm
nix build .#s-comm-web     # static web app: serve result/ as the site root
nix run .                  # run the desktop app
nix develop                # shell with the same Flutter the build uses
```

From another flake:

```nix
inputs.s-comm.url = "github:LibertyLutherMoffitt/s-comm/s-comm";
# Don't add `inputs.nixpkgs.follows`: s-comm needs its own, newer nixpkgs.

# then, e.g.
home.packages = [ inputs.s-comm.packages.${pkgs.stdenv.hostPlatform.system}.s-comm-linux ];
```

The web output is plain files with no store references, so a server can use
the build from another architecture (e.g. `packages.x86_64-linux.s-comm-web`
on an aarch64 server) instead of building Flutter under emulation.

## What the web build adds over nixpkgs' fluffychat-web

Upstream makes these in `scripts/prepare-web.sh`; nixpkgs' package skips them,
which breaks encrypted calls in the browser:

- `e2ee.worker.dart.js`: LiveKit's E2EE worker, compiled from the
  `livekit_client` version in `pubspec.lock`, with the HKDF patch.
- `native_executor.js`, compiled from `web/native_executor.dart`.
- `Imaging.js` / `Imaging.wasm` from the matching `native_imaging` release.
- vodozemac compiled to WebAssembly.

## When dependencies change

`pubspec.lock` is read directly, so most updates need nothing here. A few
dependencies download or compile native code and are pinned by hash. If one
of them changes version, the build stops with a message naming the file:

| Dependency | File | What to add |
|---|---|---|
| git dependencies (`flutter_callkit_incoming`) | `package.nix`, `gitHashes` | hash from the mismatch error |
| `flutter_vodozemac` | `flutter_vodozemac.nix` | `cargoHash` from the mismatch error |
| `flutter_webrtc` | `flutter_webrtc.nix` | libwebrtc version and hashes (see the file) |
| `livekit_ffi` | `livekit_ffi.nix` | prebuilt library hashes (see the file) |
| `native_imaging` | `package.nix`, `nativeImaging` | hash from the mismatch error |
| vodozemac's `wasm-bindgen` | `vodozemac-wasm.nix` | matching `wasm-bindgen-cli_*` |

To get a hash from a mismatch error, set the old hash to
`sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=` (or leave the old one),
build, and copy the `got:` value.
