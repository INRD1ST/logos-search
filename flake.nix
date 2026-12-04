{
  description = "Logos FNS (logos_search) — Serverless namespace search, minting, routing, and Storage CID explorer for Logos Basecamp";

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder/0.3.0";
  };

  outputs = inputs@{ logos-module-builder, ... }:
    let
      raw = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };
      onlyX86Linux = attrs: builtins.intersectAttrs { x86_64-linux = {}; } attrs;
    in
    raw
    // {
      packages = onlyX86Linux raw.packages;
      apps = onlyX86Linux raw.apps;
      devShells = onlyX86Linux raw.devShells;
    }
    // (if raw ? checks then { checks = onlyX86Linux raw.checks; } else {});
}
