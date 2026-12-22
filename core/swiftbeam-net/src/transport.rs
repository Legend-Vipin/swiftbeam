use anyhow::Result;
use std::net::SocketAddr;
use std::path::PathBuf;
use tokio::sync::mpsc;
use tracing::{info, warn};

use crate::qr::QrBootstrap;
use crate::quic::{start_receiver_server, start_sender_client, TransferEvent};
use base64::{engine::general_purpose::STANDARD as b64, Engine as _};
use swiftbeam_crypto::generate_keypair;
use x25519_dalek::PublicKey;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TransportType {
    BleAndWifiLan,
    SameWifi,
    WifiDirect,
}

pub struct TransportManager {
    pub transport_type: Option<TransportType>,
    pub listen_port: Option<u16>,
    _stop_tx: Option<mpsc::Sender<()>>,
}

impl Default for TransportManager {
    fn default() -> Self {
        Self::new()
    }
}

impl TransportManager {
    pub fn new() -> Self {
        Self {
            transport_type: None,
            listen_port: None,
            _stop_tx: None,
        }
    }

    /// Starts the Receiver flow.
    /// 1. Generates local ECDH Keypair.
    /// 2. Starts QUIC Server to listen for sender.
    /// 3. Generates QR Bootstrap data with the Public Key.
    pub async fn start_receiver(
        &mut self,
        device_id: String,
        output_dir: PathBuf,
        event_tx: mpsc::Sender<TransferEvent>,
    ) -> Result<QrBootstrap> {
        info!("Starting Receiver transport layer...");

        // 1. Generate local ECDH Keypair
        let (my_secret, my_public) = generate_keypair();
        let pub_key_b64 = b64.encode(my_public.as_bytes());

        // 2. Start QUIC Server on random port
        let bind_addr = SocketAddr::from(([0, 0, 0, 0], 0));
        let (stop_tx, stop_rx) = mpsc::channel(1);

        let port =
            start_receiver_server(bind_addr, output_dir, my_secret, stop_rx, event_tx).await?;

        self.listen_port = Some(port);
        self._stop_tx = Some(stop_tx);

        // 3. Collect prioritized IPv4 candidates (Wi-Fi Direct / Hotspot first, then Wi-Fi/LAN)
        let candidates = resolve_all_local_ips();
        let local_ip = candidates
            .first()
            .cloned()
            .or_else(|| Some("127.0.0.1".to_string()));

        // 4. Generate QR Code payload
        let mut qr = QrBootstrap::new(
            device_id,
            local_ip,
            port,
            pub_key_b64,
            600, // 10 minutes expiry
        );
        qr.candidates = candidates;

        info!("Receiver ready. QR generated: session {}", qr.session);

        // TODO: Start BLE Advertising with `qr.token` and `qr.session`

        Ok(qr)
    }

    /// Starts the Sender flow after scanning a QR code.
    pub async fn connect_to_qr(
        &mut self,
        qr_json: &str,
        file_path: PathBuf,
        event_tx: mpsc::Sender<TransferEvent>,
    ) -> Result<()> {
        info!("Parsing QR payload...");
        let qr = QrBootstrap::from_json(qr_json).map_err(|e| anyhow::anyhow!(e))?;

        info!(
            "Connecting to session {} on device {}",
            qr.session, qr.device_id
        );

        // Decode Receiver Public Key (optional - skip pinning if empty)
        let pinned_pub = if !qr.pub_key.is_empty() {
            match b64.decode(&qr.pub_key) {
                Ok(bytes) if bytes.len() == 32 => {
                    let mut pub_bytes = [0u8; 32];
                    pub_bytes.copy_from_slice(&bytes);
                    Some(PublicKey::from(pub_bytes))
                }
                _ => {
                    info!("No valid pinned public key in QR, relying on in-band key exchange");
                    None
                }
            }
        } else {
            info!("Empty pub_key in QR payload, skipping pin verification");
            None
        };

        // Build deduplicated ordered candidate IPs (Wi-Fi Direct / Hotspot first, then primary IP)
        let mut candidate_ips: Vec<String> = Vec::new();
        for c in &qr.candidates {
            if !c.is_empty() && !candidate_ips.contains(c) {
                candidate_ips.push(c.clone());
            }
        }
        if let Some(ip) = &qr.ip {
            if !ip.is_empty() && !candidate_ips.contains(ip) {
                candidate_ips.insert(0, ip.clone());
            }
        }

        // Transport Negotiation (Priority Queue: Wi-Fi Direct -> Same Wi-Fi)
        let mut last_err: Option<anyhow::Error> = None;
        for ip in candidate_ips {
            let is_wifi_direct = ip.starts_with("192.168.49.") || ip.starts_with("192.168.43.");
            info!(
                "Attempting {} (IP: {}:{})",
                if is_wifi_direct {
                    "Wi-Fi Direct"
                } else {
                    "Same Wi-Fi"
                },
                ip,
                qr.port
            );
            let server_addr: SocketAddr = match format!("{}:{}", ip, qr.port).parse() {
                Ok(addr) => addr,
                Err(e) => {
                    last_err = Some(e.into());
                    continue;
                }
            };

            match start_sender_client(server_addr, file_path.clone(), pinned_pub, event_tx.clone())
                .await
            {
                Ok(()) => {
                    self.transport_type = Some(if is_wifi_direct {
                        TransportType::WifiDirect
                    } else {
                        TransportType::SameWifi
                    });
                    info!("Transfer completed via {:?}.", self.transport_type);
                    return Ok(());
                }
                Err(e) => {
                    warn!("Endpoint {} failed: {}", server_addr, e);
                    last_err = Some(e);
                }
            }
        }

        warn!("All IP endpoints failed. Falling back to BLE discovery...");
        Err(last_err.unwrap_or_else(|| anyhow::anyhow!("All transports failed")))
    }
}

fn resolve_all_local_ips() -> Vec<String> {
    let mut p2p_ips = Vec::new();
    let mut wifi_lan_ips = Vec::new();
    let mut other_ips = Vec::new();

    if let Ok(interfaces) = if_addrs::get_if_addrs() {
        for iface in interfaces {
            if iface.is_loopback() {
                continue;
            }
            if let std::net::IpAddr::V4(v4) = iface.ip() {
                if v4.is_loopback() || v4.is_link_local() || v4.is_unspecified() {
                    continue;
                }
                let ip_str = v4.to_string();
                let name = iface.name.to_lowercase();
                if name.contains("p2p")
                    || name.contains("ap")
                    || ip_str.starts_with("192.168.49.")
                    || ip_str.starts_with("192.168.43.")
                {
                    if !p2p_ips.contains(&ip_str) {
                        p2p_ips.push(ip_str);
                    }
                } else if name.contains("wlan")
                    || name.contains("wl")
                    || name.contains("en")
                    || name.contains("eth")
                {
                    if !wifi_lan_ips.contains(&ip_str) {
                        wifi_lan_ips.push(ip_str);
                    }
                } else if !other_ips.contains(&ip_str) {
                    other_ips.push(ip_str);
                }
            }
        }
    }

    // Also probe default route via UDP connect trick if not already present
    let targets = ["1.1.1.1:80", "192.168.1.1:80", "10.0.0.1:80"];
    for target in targets {
        if let Ok(socket) = std::net::UdpSocket::bind("0.0.0.0:0") {
            if socket.connect(target).is_ok() {
                if let Ok(addr) = socket.local_addr() {
                    if let std::net::IpAddr::V4(v4) = addr.ip() {
                        let ip_str = v4.to_string();
                        if !v4.is_loopback()
                            && !v4.is_unspecified()
                            && !p2p_ips.contains(&ip_str)
                            && !wifi_lan_ips.contains(&ip_str)
                            && !other_ips.contains(&ip_str)
                        {
                            wifi_lan_ips.push(ip_str);
                        }
                    }
                }
            }
        }
    }

    let mut result = Vec::new();
    result.extend(p2p_ips);
    result.extend(wifi_lan_ips);
    result.extend(other_ips);
    if result.is_empty() {
        result.push("127.0.0.1".to_string());
    }
    result
}

#[allow(dead_code)]
fn resolve_local_ip() -> String {
    resolve_all_local_ips()
        .into_iter()
        .next()
        .unwrap_or_else(|| "127.0.0.1".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[tokio::test]
    async fn test_transport_manager_qr_generation_and_parsing() {
        let mut tm = TransportManager::new();
        let (tx, _rx) = mpsc::channel(100);
        let output_dir = tempdir().unwrap().path().to_path_buf();

        let qr = tm
            .start_receiver("TestDevice".to_string(), output_dir, tx)
            .await
            .unwrap();

        assert_eq!(qr.device_id, "TestDevice");
        assert_eq!(qr.session.len(), 16);
        assert_eq!(qr.token.len(), 32);
        assert!(qr.port > 0);
        assert_eq!(qr.version, "1.0");

        let json = qr.to_json().unwrap();
        assert!(json.contains("TestDevice"));

        let parsed_qr = QrBootstrap::from_json(&json).unwrap();
        assert_eq!(parsed_qr.session, qr.session);
    }
}
