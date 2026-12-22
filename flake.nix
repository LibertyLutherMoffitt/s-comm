{
  description = "s-comm: a FluffyChat fork for the ws42.top Matrix homeserver";

  # s-comm needs a newer Flutter than older nixpkgs revisions have, so this
  # flake pins its own nixpkgs. When using it as an input, don't make it
  # follow your system's nixpkgs.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          build =
            targetFlutterPlatform:
            pkgs.callPackage ./nix/package.nix {
              flutter = pkgs.flutter350;
              inherit targetFlutterPlatform;
              # The commit this was built from, so the app can count the
              # updates since (lib/s_comm/nix_updates.dart). Empty when the
              # tree has uncommitted changes.
              rev = self.rev or "";
            };
        in
        rec {
          # Desktop app: `nix run github:LibertyLutherMoffitt/s-comm/s-comm`
          s-comm-linux = build "linux";
          # Static web app (serve the output directory as the site root).
          # Includes the LiveKit E2EE worker, so encrypted calls work.
          s-comm-web = build "web";
          default = s-comm-linux;
        }
      );

      overlays.default = final: _prev: {
        s-comm-linux = self.packages.${final.stdenv.hostPlatform.system}.s-comm-linux;
        s-comm-web = self.packages.${final.stdenv.hostPlatform.system}.s-comm-web;
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.flutter350 ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
