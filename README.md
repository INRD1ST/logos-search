# Logos FNS (`logos_search`)

Decentralized **Logos FNS** namespace search, minting, routing, and Storage CID explorer for **Logos Basecamp** — backed by a live Logos Execution Zone (`v0.4.1`) testnet contract and a native source-built Rust FFI plugin (`logos_fns_contract_ffi`).

## Supported Platforms

- `linux-amd64` (`x86_64-linux`)
- `linux-arm64` (`aarch64-linux`)
- `darwin-arm64` (`aarch64-darwin`)

## Install in Logos Basecamp

1. Open **Logos Basecamp** → **Settings** → **Package Repositories**.
2. Click **Add a repository** and paste:

~~~text
https://raw.githubusercontent.com/INRD1ST/logos-fns-catalog/main/logos-repo.json
~~~

3. Open **Applications / Package Manager**, locate **Logos FNS (`0.6.5`)** under **Logos FNS Catalog**, and click **Install**.
4. Restart Basecamp and open **Logos FNS** from the sidebar.

## Build from Source (Nix)

~~~bash
nix build github:INRD1ST/logos-search#lgx-portable
~~~

## Architecture

- **UI:** Qt / QML (`Main.qml`)
- **Backend:** C++ Logos Module plugin (`src/logos_search_backend.cpp`)
- **On-chain FFI Client:** Source-built Rust library (`ffi/`, compiled per OS via Nix + `oxalica/rust-overlay`)
- **Network:** Logos Execution Zone Testnet (`https://testnet.lez.logos.co`)
