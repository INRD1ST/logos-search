# Logos FNS (`logos_search`)

Serverless **Logos FNS** module for **Logos Basecamp** — search, mint, route, and explore Storage CIDs directly inside Basecamp via a native Rust FFI plugin (`liblogos_fns_contract_ffi`) without external bridge scripts.

## Install in Logos Basecamp (`linux-amd64`)

1. Open **Logos Basecamp** → **Settings** → **Package Repositories**.
2. Click **Add a repository** and paste:

~~~text
https://raw.githubusercontent.com/INRD1ST/logos-fns-catalog/main/logos-repo.json
~~~

3. Open **Applications / Package Manager**, locate **Logos FNS (`0.5.4`)** under **Logos FNS Catalog**, and click **Install**.
4. Restart Basecamp and open **Logos FNS** from the sidebar.

> **Note:** This catalog is currently unsigned (`signing_mode: none`), so accept the unsigned-package confirmation in Basecamp during installation.

## Build from Source (Nix)

~~~bash
nix build github:INRD1ST/logos-search#lgx-portable
~~~

## Architecture

- **UI:** Qt / QML (`Main.qml`)
- **Backend:** C++ Logos Module plugin (`src/logos_search_backend.cpp`)
- **On-chain FFI:** Native Rust shared library (`lib/liblogos_fns_contract_ffi.so`)

## Roadmap

- [x] Standalone Basecamp FFI plugin (no Python bridge required)
- [x] Reproducible `x86_64-linux` Nix flake (`lgx-portable`)
- [x] Automated GitHub Actions Basecamp catalog (`INRD1ST/logos-fns-catalog`)
- [ ] Deploy contract to LEZ `v0.4.x` public testnet (`testnet.lez.logos.co`)
- [ ] Cross-platform Nix build (`darwin-arm64`, `linux-arm64`, `linux-amd64`) & official `logos-modules-release` PR
