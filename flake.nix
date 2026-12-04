{
  description = "Dev shell and Linting";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    precommit = {
      url = "github:FredSystems/pre-commit-checks";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      precommit,
      ...
    }:
    let
      systems = precommit.lib.supportedSystems;
      inherit (nixpkgs) lib;

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          overlays = [ precommit.overlays.rust ];
        };

      # The one Rust toolchain: package build, dev shell and lint hooks.
      rustToolchainFor = system: (pkgsFor system).rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
    in
    {
      ##########################################################################
      ## PACKAGES
      ##########################################################################
      packages = lib.genAttrs systems (
        system:
        let
          pkgs = pkgsFor system;
          rustToolchain = rustToolchainFor system;
          rustPlatform = pkgs.makeRustPlatform {
            cargo = rustToolchain;
            rustc = rustToolchain;
          };
        in
        rec {
          fred-cal = rustPlatform.buildRustPackage {
            pname = "fred-cal";
            version = "0.1.1";

            src = ./.;

            cargoLock = {
              lockFile = ./Cargo.lock;
            };

            nativeBuildInputs = [
              pkgs.pkg-config
            ];

            meta = with pkgs.lib; {
              description = "A calendar (CalDAV) syncing tool";
              homepage = "https://github.com/fredsystems/fred-cal";
              license = licenses.mit;
              platforms = platforms.linux;
              maintainers = [ maintainers.fredclausen ];
            };
          };

          default = fred-cal;
        }
      );

      ##########################################################################
      ## APPS (nix run .)
      ##########################################################################
      apps = lib.genAttrs systems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/fred-cal";
        };
      });

      ##########################################################################
      ## CHECKS
      ##########################################################################
      checks = lib.genAttrs systems (system: {
        pre-commit = precommit.lib.mkCheck {
          inherit system;
          src = ./.;

          check_rust = true;
          rustToolchain = rustToolchainFor system;
          enableXtask = true;
        };
      });

      ##########################################################################
      ## DEV SHELLS
      ##########################################################################
      devShells = lib.genAttrs systems (
        system:
        let
          pkgs = pkgsFor system;
          chk = self.checks.${system}.pre-commit;
        in
        {
          default = pkgs.mkShell {
            packages =
              with pkgs;
              [
                (rustToolchainFor system)
                markdownlint-cli2
                cargo-deny
                cargo-machete
                typos
                # FIXME: drop once nixpkgs builds cargo-llvm-cov against the LLVM that
                # rustc 1.99 emits profiles for; its test suite fails on the profraw
                # version mismatch, but the tool works with the toolchain llvm-tools.
                (cargo-llvm-cov.overrideAttrs { doCheck = false; })
              ]
              ++ chk.enabledPackages;

            shellHook = ''
              # Run git-hooks.nix / pre-commit setup
              ${chk.shellHook}

              # Your own extras
              alias pre-commit="pre-commit run --all-files"
              alias xtask="cargo run -p xtask --"
            '';
          };
        }
      );

    };
}
