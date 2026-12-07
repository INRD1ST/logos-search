{
  description = "Logos FNS (logos_search) — Decentralized namespace search, minting, routing, and Storage CID explorer for Logos Basecamp";

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder/0.3.0";
    nixpkgs.follows = "logos-module-builder/nixpkgs";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    logos-blockchain-circuits = {
      url = "github:logos-blockchain/logos-blockchain-circuits/2846ee7a4cfa24458bb8063412ab2e753b344d2f";
    };
    rust-rapidsnark = {
      url = "github:logos-blockchain/logos-blockchain-rust-rapidsnark/e91187f8ccb5bbfc7bb00dac88169112428da78f";
    };
    logos-execution-zone = {
      url = "github:logos-blockchain/logos-execution-zone/v0.4.1";
      flake = false;
    };
  };

  outputs = inputs@{
    logos-module-builder,
    nixpkgs,
    rust-overlay,
    logos-blockchain-circuits,
    rust-rapidsnark,
    logos-execution-zone,
    ...
  }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      filterSystems = attrs:
        builtins.intersectAttrs
          (builtins.listToAttrs (map (s: { name = s; value = {}; }) supportedSystems))
          attrs;

      mkFfiLib = system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ (import rust-overlay) ];
          };
          rustToolchain = pkgs.rust-bin.stable.latest.default;
          rustPlatform = pkgs.makeRustPlatform {
            cargo = rustToolchain;
            rustc = rustToolchain;
          };
        in
        rustPlatform.buildRustPackage {
          pname = "logos_fns_contract_ffi";
          version = "0.4.1";
          src = ./ffi;

          cargoLock = {
            lockFile = ./ffi/Cargo.lock;
            outputHashes = {
              "bridge_core-0.1.0" = "sha256-mA9stV3aha0PIpnEsltpwwT9ccGvqa42kFpXbw1F0QU=";
              "jf-crhf-0.2.0" = "sha256-fF5gqFm7xYLubl2QzNilcZl3O0NZMFckChrr7kVudok=";
              "jf-poseidon2-0.2.0" = "sha256-XeOEusSl7YkdE05emaDjH1SccutWZt/6ty5l/9ylxNM=";
              "logos-blockchain-binary-codec-0.4.0" = "sha256-wf4MTSzN806bXfA057cwQ711svHKVhnd4/mFJBz6sBY=";
              "logos-blockchain-circuits-build-0.5.7" = "sha256-gNXjrs0LkARkb+5teCNex9SWUgeldIy9wbt2KgoNazE=";
              "logos-blockchain-zone-sdk-0.2.1" = "sha256-2H0qGUuOj85Rjhg9O9cjlAzSKJAIu4gTDAYAlNNZP3A=";
              "overwatch-0.2.0" = "sha256-06MTYP9Vv0WMbjddzMsGkxs+cjxuY2hzK3lYI44MDhA=";
              "rust-rapidsnark-0.1.3" = "sha256-A1wVkHRw3/xpV30JUgWxvfW5PgcyrxQxk7b4So5vXNs=";
              "spongefish-0.2.0" = "sha256-prLkGrIavkaiVYKqSy+cLwl2Y1TkTp8vGl0HCeQdILc=";
            };
          };

          nativeBuildInputs = with pkgs; [
            pkg-config
            cmake
            perl
            python3
            clang
            llvmPackages.libclang
          ];

          buildInputs = with pkgs; [
            zlib
          ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pcsclite
          ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
            libiconv
          ];

          LIBCLANG_PATH = "${pkgs.llvmPackages.libclang.lib}/lib";
          LBC_ROOT_DIR = logos-blockchain-circuits.packages.${system}.default;
          RAPIDSNARK_LIB_DIR = rust-rapidsnark.packages.${system}.rapidsnark;
          dontUseCmakeConfigure = true;
          doCheck = false;

          preBuild = ''
            vendor_root="''${NIX_BUILD_TOP:-/build}/cargo-vendor-dir"
            if [ -d "$vendor_root" ]; then
              ln -sfn ${logos-execution-zone}/artifacts "$vendor_root/artifacts"
            fi
            ln -sfn ${logos-execution-zone}/artifacts "''${NIX_BUILD_TOP:-/build}/artifacts"
          '';

          installPhase = ''
            runHook preInstall
            mkdir -p $out/lib $out/include
            found=0
            for f in $(find target -path '*/release/liblogos_fns_contract_ffi.*' \( -name '*.so' -o -name '*.dylib' \)); do
              cp "$f" $out/lib/
              found=1
            done
            if [ "$found" -eq 0 ]; then
              echo "ERROR: liblogos_fns_contract_ffi shared library not found in target/"
              find target -maxdepth 4 -name 'liblogos_fns*' || true
              exit 1
            fi
            cp ${./src/logos_fns_ffi.h} $out/include/logos_fns_ffi.h
            runHook postInstall
          '';

          postFixup = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
            for f in $out/lib/*.dylib; do
              if [ -f "$f" ]; then
                ${pkgs.darwin.cctools}/bin/install_name_tool -id "@rpath/$(basename "$f")" "$f"
              fi
            done
          '';
        };

      ffiFlakeCompat = {
        packages = builtins.listToAttrs (map (system: {
          name = system;
          value = { default = mkFfiLib system; };
        }) supportedSystems);
      };

      raw = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
        externalLibInputs = {
          logos_fns_contract_ffi = ffiFlakeCompat;
        };
      };
    in
    raw
    // {
      packages = filterSystems raw.packages;
      apps = filterSystems raw.apps;
      devShells = filterSystems raw.devShells;
    }
    // (if raw ? checks then { checks = filterSystems raw.checks; } else {});
}
