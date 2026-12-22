# SwiftBeam — Implementation & Cross-Platform Tech Stack Guide

This document defines the end-to-end implementation plan and complete cross-platform technology stack (Rust core, Flutter/Dart UI & plugins, Native OS bridges, and Bidirectional Web Portal) for upgrading SwiftBeam's **UI/UX**, **Wi-Fi Direct / P2P core networking**, and **bidirectional Web Portal** across **Android, iOS, macOS, Windows, Linux, and Web**.

---

## 1. Complete Cross-Platform Tech Stack

### 1.1 Rust Core Workspace (`./core/`)

| Crate | Purpose | Current / Recommended Crates |
| :--- | :--- | :--- |
| **`swiftbeam-core`** | Chunking (`CHUNK_SIZE = 1MB`), transfer scheduling, resume bitmap, collision-safe filenames | `tokio`, `serde`, `bytes`, `thiserror`, `rayon` (parallel hashing) |
| **`swiftbeam-crypto`** | End-to-end encryption & verification (X25519 ECDH, ChaCha20-Poly1305, BLAKE3) | `x25519-dalek` (`2.0`), `chacha20poly1305` (`0.10`), `blake3` (`1.5`), `rand` (`0.8`), `zeroize` (secret cleanup), `wasm-bindgen` (optional Wasm target for browser crypto) |
| **`swiftbeam-net`** | QUIC transport, mDNS discovery, multi-interface IP resolution, concurrent endpoint racing | `quinn` (`0.11`), `rustls` (`0.23`), `rcgen` (`0.13`), `mdns-sd` (`0.7`), `if-addrs` (`0.10`), `memmap2` (`0.9`), `base64` (`0.22`), `uuid` (`1.8`), `tracing` (`0.1`) |
| **`swiftbeam-net` (Recommended Additions)** | High-throughput bidirectional Web Portal / WebSocket / SSE in Rust (optional unified server) or enhanced transport | `axum` + `tokio-tungstenite` (if moving HTTP/WS portal into Rust), `socket2` (interface binding & `SO_REUSEADDR` / multicast tuning) |
| **`swiftbeam-ffi`** | Safe `flutter_rust_bridge` bindings (`Arc<T>`/`Box<T>` only, `Stream<TransferEvent>`) | `flutter_rust_bridge` (`2.12`), `anyhow` (`1.0`), `tokio` (`1.38`) |

> **Note:** Per `AGENTS.md`, ask before modifying `Cargo.toml` dependencies, keep all crypto exclusively inside `swiftbeam-crypto`, and never use `block_on` inside async Tokio contexts.

---

### 1.2 Flutter / Dart App (`./apps/mobile/`)

#### Core Framework & State Management
| Package | Purpose | Platform Support |
| :--- | :--- | :--- |
| `flutter_riverpod` (`^2.4.0`) | Reactive state management (no `setState` in feature widgets) | All (Android, iOS, macOS, Windows, Linux, Web) |
| `flutter_rust_bridge` (`2.12.0`) | Zero-copy/async FFI bridge to Rust `swiftbeam-ffi` | Android, iOS, macOS, Windows, Linux |
| `freezed_annotation` + `freezed` + `build_runner` | Immutable state models (`TransferProgress`, `SessionState`, `DiscoveredDevice`) | All |
| `path` / `path_provider` | Cross-platform Downloads & App Documents resolution | All |
| `shared_preferences` | Persistent settings, device identity, transfer history | All |

#### Networking, P2P, Wi-Fi Direct & Discovery Libraries
| Package / Mechanism | Purpose | Platform Support |
| :--- | :--- | :--- |
| **Android Native `WifiP2pManager` + `LocalOnlyHotspot`** (via `MethodChannel` / `EventChannel` in `MainActivity.kt`, or `flutter_p2p_connection`) | True Wi-Fi Direct GO (`192.168.49.1`) & zero-router Local-Only Hotspot for browsers | Android 8.0+ (API 26+) |
| **iOS/macOS Multipeer Connectivity / `Network.framework` (AWDL)** (via Swift `MethodChannel` / `EventChannel`) | Apple peer-to-peer Wi-Fi (AWDL) discovery & direct socket handoff | iOS 14+, macOS 12+ |
| `flutter_blue_plus` (`^1.31.0`) | BLE proximity beacon & OOB discovery fallback | Android, iOS, macOS, Linux (BlueZ) |
| `nsd` or Rust `mdns-sd` (`swiftbeam-net/src/mdns.rs`) | Zero-conf LAN peer radar (`_swiftbeam._udp.local.`) | Android, iOS, macOS, Windows, Linux |
| `network_info_plus` / `connectivity_plus` | Active Wi-Fi SSID, gateway IP, and interface change listeners | All |
| `shelf` + `shelf_web_socket` (or `dart:io` `HttpServer` + `WebSocketTransformer`) | Native-speed local HTTP + WebSocket bidirectional Web Portal | Android, iOS, macOS, Windows, Linux |

#### UI, QR, Media & Desktop UX Libraries
| Package | Purpose | Platform Support |
| :--- | :--- | :--- |
| `qr_flutter` (`^4.1.0`) | Render Wi-Fi Join QR (`WIFI:T:WPA;...`) & Portal/QUIC QR | All |
| `mobile_scanner` (`^3.5.2`) | Hardware-accelerated QR scanning | Android, iOS, macOS, Web |
| `file_picker` (`^8.0.0`) | Multi-file & folder selection | All |
| `desktop_drop` (Recommended) | Native OS drag-and-drop file ingestion into Send Queue | Windows, macOS, Linux |
| `share_plus` / `open_filex` (Recommended) | Open received files or invoke native OS share sheet | Android, iOS, macOS, Windows, Linux |
| `permission_handler` (`^11.3.0`) + `device_info_plus` (`^10.1.0`) | Runtime permissions (`NEARBY_WIFI_DEVICES`, BLE, Camera, Storage) | Android, iOS |
| `wakelock_plus` (Recommended) | Keep screen/CPU awake during multi-GB transfers | Android, iOS, macOS, Windows, Linux |

---

### 1.3 Platform-Specific Native Requirements Matrix

| Platform | Wi-Fi Direct / P2P Mechanism | Permissions / Entitlements Required | Web Portal Browser Behavior |
| :--- | :--- | :--- | :--- |
| **Android** | `WifiP2pManager` (App-to-App) + `WifiManager.startLocalOnlyHotspot` (App-to-Browser) | `NEARBY_WIFI_DEVICES` (API 33+), `ACCESS_FINE_LOCATION` (API <= 32), `CHANGE_WIFI_STATE`, `ACCESS_WIFI_STATE` | Native Camera / Google Lens scans `WIFI:` QR then Portal QR |
| **iOS** | `MultipeerConnectivity` / `NWBrowser` (AWDL); Personal Hotspot for browser | `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_swiftbeam._udp`), `NSCameraUsageDescription` | iOS Camera app natively auto-joins `WIFI:` QR and opens Safari |
| **macOS** | `NWListener` / Bonjour (AWDL + LAN) + `mdns-sd` | App Sandbox: `com.apple.security.network.server` & `.client` | Standard Safari / Chrome / Edge |
| **Windows** | Wi-Fi Direct (`Windows.Devices.WiFiDirect`) / Mobile Hotspot API + `mdns-sd` | Firewall inbound UDP/TCP rule for SwiftBeam binary | Standard Chrome / Edge |
| **Linux** | `wpa_supplicant` P2P (`dbus`) / NetworkManager Hotspot + `mdns-sd` | `avahi-daemon` / UDP 5353 open + TCP portal port | Standard Chrome / Firefox |

---

## 2. Core Network & Wi-Fi Direct Implementation Plan

### 2.1 Replace `SwiftBeamP2PService` Stub with Platform P2P Bridge
Currently `apps/mobile/lib/services/p2p_service.dart` simulates connections with `Future.delayed`.

1. **Create Platform Channel `com.swiftbeam/wifi_direct`**:
   - **Methods**: `startWifiDirectHost()`, `startLocalOnlyHotspot()`, `stopWifiDirect()`, `discoverPeers()`, `connectToPeer(macOrId)`.
   - **EventChannel `com.swiftbeam/wifi_direct_events`**: Emits `WifiDirectState` (`groupFormed`, `isGroupOwner`, `groupOwnerIp`, `ssid`, `passphrase`, `peersList`).
2. **Android Kotlin Implementation (`MainActivity.kt` / `WifiDirectPlugin.kt`)**:
   - Register `BroadcastReceiver` for `WIFI_P2P_STATE_CHANGED_ACTION`, `WIFI_P2P_PEERS_CHANGED_ACTION`, and `WIFI_P2P_CONNECTION_CHANGED_ACTION`.
   - Call `WifiP2pManager.createGroup()` for headless/app-to-app P2P, or `WifiManager.startLocalOnlyHotspot()` when the user enables **Offline Browser Mode** (returns SSID + WPA2 password + gateway IP).
3. **Update Rust `swiftbeam-net/src/transport.rs`**:
   - Update `resolve_local_ip()` to rank interfaces by priority:
     1. Wi-Fi Direct / Hotspot interface (`p2p0`, `ap0`, `192.168.49.*`, `192.168.43.*`)
     2. Primary Wi-Fi (`wlan0`, `en0`, `wl*`)
     3. Ethernet (`eth*`, `en*`)
   - Extend `QrBootstrap` (`core/swiftbeam-net/src/qr.rs`) with optional `candidates: Vec<String>` (all reachable non-loopback IPv4s) and `wifi_ssid: Option<String>`.
   - In `connect_to_qr()`, race candidate socket addresses concurrently with `tokio::select!` so the fastest reachable interface (Wi-Fi Direct vs LAN) wins automatically.

---

## 3. Bidirectional Web Portal Implementation Plan

Currently `apps/mobile/lib/services/web_portal_service.dart` mixes uploaded files into `_sharedFilePaths`, scans the entire `_outputDir`, polls `/meta` every 3 seconds, and loads Google Fonts from the internet.

### 3.1 Protocol & API Upgrades

| Endpoint | Method | Purpose |
| :--- | :--- | :--- |
| `/` | `GET` | Serve self-contained HTML/CSS/JS portal (zero external CDN/font links for offline Wi-Fi Direct) |
| `/ws` | `WebSocket` | Real-time bidirectional sync: push `shared_files_updated`, `upload_progress`, `peer_connected`, `transfer_complete` |
| `/api/shared` | `GET` | Return **only** files explicitly shared by the host app (`_hostSharedFiles`) |
| `/api/received` | `GET` | Return **only** files uploaded by connected browser peers (`_peerUploadedFiles`) |
| `/upload` | `POST` | Stream incoming body directly to disk (`sink.addStream(request)`), sanitize filename (`p.basename`), auto-rename collisions |
| `/file` | `GET` | Stream requested file with `Content-Disposition: attachment` and HTTP `Range` support for resumable/seekable downloads |
| `/api/status` | `GET` | Session info: host device name, active transport (`wifi_direct` / `lan`), connected peer count |

### 3.2 Two-Way State & Security Rules
- **Separate Buckets**: Never scan `_outputDir` blindly in `/api/shared`. Track `hostSharedFiles` and `receivedFromBrowser` separately so browser users don't see their own uploads or unrelated files in `Downloads/`.
- **Session Token Validation**: Embed `?token=<session_token>` in the QR URL; set an `HttpOnly` session cookie on `GET /` and validate it on `/upload`, `/file`, and `/ws`.
- **Flutter Provider Sync**: Emit `TransferProgress` events from `WebPortalService` into `transferListProvider` (`direction: 'upload' | 'download'`, `transport: 'web_portal'`) so the native app displays live progress bars for browser transfers.

---

## 4. UI/UX Implementation Plan

### 4.1 Unified Bidirectional "Live Share Room"
- Add a **Web Portal / Two-Way Room** mode accessible directly from `HomeScreen`:
  - **Connection Header**: Toggle between **Current Wi-Fi** and **Wi-Fi Direct Hotspot**, showing active IP, SSID/Password (if hotspot active), and live connected peer badge.
  - **Dual QR Switcher**: Tab 1 = **Portal QR** (`http://...`); Tab 2 = **Wi-Fi Auto-Join QR** (`WIFI:T:WPA;S:...;P:...;;`).
  - **Live Host Queue**: Add/remove files to share *while* the browser is already connected, with instant WebSocket push to the browser.
  - **Live Incoming Feed**: Watch files uploaded from the browser appear in real time with `Open` / `Share` actions.

### 4.2 Transfer Dashboard & Riverpod Cleanup
- **Fix Action Button**: In `TransferDashboardScreen`, replace `'Complete Transfer'` (shown while `activeCount > 0`) with `'Run in Background'` / `'Cancel All'`, and show `'Done'` only when all transfers finish.
- **Direction & Transport Chips**: Display `↑ Sending` / `↓ Receiving` and `QUIC` / `Wi-Fi Direct` / `Web Portal` badges on every `TransferProgress` card.
- **Riverpod Migration**: Move discovery/network state out of `StatefulWidget` (`DiscoveryScreen`, `QRReceiverWidget`, `QRSenderWidget`) into dedicated Riverpod `StateNotifierProvider`s so active servers and Wi-Fi Direct groups persist across tab switches.

---

## 5. Phased Implementation Roadmap

1. **Phase 1 — Bidirectional Web Portal Hardening**: Separate `hostSharedFiles` vs `receivedFromBrowser`, sanitize filenames, remove external Google Fonts CDN, add `/ws` WebSocket live sync, and wire `WebPortalService` events into `transferListProvider`.
2. **Phase 2 — Android Wi-Fi Direct & Local-Only Hotspot**: Implement Kotlin `WifiP2pManager` + `LocalOnlyHotspot` platform channel, bind it into `SwiftBeamP2PService`, and add `WIFI:` QR support.
3. **Phase 3 — Rust Multi-Endpoint Racing**: Update `resolve_local_ip()` for `p2p0`/`ap0` priority and race candidate endpoints in `connect_to_qr()`.
4. **Phase 4 — Unified UI/UX & Desktop Polish**: Build the Live Share Room screen, add `desktop_drop` drag-and-drop, and finalize Riverpod state migration.
