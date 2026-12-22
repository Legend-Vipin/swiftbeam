import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../domain/models/transfer_history.dart';
import '../services/p2p_service.dart';
import '../services/web_portal_service.dart';
import 'settings_provider.dart';
import 'transfer_provider.dart';

class ShareRoomState {
  final bool isRunning;
  final bool isStarting;
  final bool wifiDirectActive;
  final String portalUrl;
  final String wifiJoinQr;
  final String wifiSsid;
  final String wifiPassphrase;
  final String transportMode;
  final int connectedPeers;
  final List<String> sharedFiles;
  final List<String> receivedFiles;
  final bool showWifiQrTab;
  final String? error;

  const ShareRoomState({
    this.isRunning = false,
    this.isStarting = false,
    this.wifiDirectActive = false,
    this.portalUrl = '',
    this.wifiJoinQr = '',
    this.wifiSsid = '',
    this.wifiPassphrase = '',
    this.transportMode = 'wifi_lan',
    this.connectedPeers = 0,
    this.sharedFiles = const [],
    this.receivedFiles = const [],
    this.showWifiQrTab = false,
    this.error,
  });

  ShareRoomState copyWith({
    bool? isRunning,
    bool? isStarting,
    bool? wifiDirectActive,
    String? portalUrl,
    String? wifiJoinQr,
    String? wifiSsid,
    String? wifiPassphrase,
    String? transportMode,
    int? connectedPeers,
    List<String>? sharedFiles,
    List<String>? receivedFiles,
    bool? showWifiQrTab,
    String? error,
  }) {
    return ShareRoomState(
      isRunning: isRunning ?? this.isRunning,
      isStarting: isStarting ?? this.isStarting,
      wifiDirectActive: wifiDirectActive ?? this.wifiDirectActive,
      portalUrl: portalUrl ?? this.portalUrl,
      wifiJoinQr: wifiJoinQr ?? this.wifiJoinQr,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      wifiPassphrase: wifiPassphrase ?? this.wifiPassphrase,
      transportMode: transportMode ?? this.transportMode,
      connectedPeers: connectedPeers ?? this.connectedPeers,
      sharedFiles: sharedFiles ?? this.sharedFiles,
      receivedFiles: receivedFiles ?? this.receivedFiles,
      showWifiQrTab: showWifiQrTab ?? this.showWifiQrTab,
      error: error,
    );
  }
}

class ShareRoomNotifier extends StateNotifier<ShareRoomState> {
  final Ref _ref;
  final WebPortalService _webPortal = WebPortalService();
  final SwiftBeamP2PService _p2pService = SwiftBeamP2PService();
  StreamSubscription<WebPortalEvent>? _portalSub;
  StreamSubscription<WifiDirectSessionInfo>? _p2pSub;

  ShareRoomNotifier(this._ref) : super(const ShareRoomState()) {
    _portalSub = _webPortal.events.listen(_onPortalEvent);
    _p2pSub = _p2pService.wifiDirectSessionStream.listen(_onWifiDirectSession);
  }

  void _onWifiDirectSession(WifiDirectSessionInfo session) {
    if (!mounted) return;
    final port = _webPortal.port;
    final updatedIp =
        session.active && session.ip.isNotEmpty ? session.ip : null;
    state = state.copyWith(
      wifiDirectActive: session.active,
      wifiJoinQr: session.wifiJoinQrPayload,
      wifiSsid: session.ssid,
      wifiPassphrase: session.passphrase,
      transportMode: session.active ? session.mode : 'wifi_lan',
      portalUrl: (updatedIp != null && port != null)
          ? 'http://$updatedIp:$port/'
          : state.portalUrl,
    );
    _webPortal.setTransportInfo(transportLabel: state.transportMode);
  }

  void _onPortalEvent(WebPortalEvent event) {
    if (!mounted) return;
    final transfers = _ref.read(transferListProvider.notifier);

    switch (event.type) {
      case WebPortalEventType.peerConnected:
      case WebPortalEventType.peerDisconnected:
        state = state.copyWith(connectedPeers: event.connectedPeers);
        break;
      case WebPortalEventType.sharedListUpdated:
        state = state.copyWith(sharedFiles: _webPortal.sharedFiles);
        break;
      case WebPortalEventType.uploadStarted:
        if (event.transferId != null) {
          transfers.addTransfer(
            TransferProgress(
              transferId: event.transferId!,
              fileName: event.fileName ?? 'upload',
              totalSize: event.totalBytes,
              status: 'started',
              direction: TransferDirection.receive,
            ),
          );
        }
        break;
      case WebPortalEventType.uploadProgress:
        if (event.transferId != null) {
          transfers.updateProgress(
            event.transferId!,
            event.bytesTransferred,
            event.speedBps,
            0,
          );
        }
        break;
      case WebPortalEventType.uploadCompleted:
        if (event.transferId != null) {
          transfers.completeTransfer(event.transferId!);
        }
        state = state.copyWith(receivedFiles: _webPortal.receivedFiles);
        break;
      case WebPortalEventType.uploadFailed:
        if (event.transferId != null) {
          transfers.failTransfer(
            event.transferId!,
            event.error ?? 'Upload failed',
          );
        }
        break;
      case WebPortalEventType.downloadStarted:
        if (event.transferId != null) {
          transfers.addTransfer(
            TransferProgress(
              transferId: event.transferId!,
              fileName: event.fileName ?? 'download',
              totalSize: event.totalBytes,
              status: 'started',
              direction: TransferDirection.send,
            ),
          );
        }
        break;
      case WebPortalEventType.downloadCompleted:
        if (event.transferId != null) {
          transfers.completeTransfer(event.transferId!);
        }
        break;
    }
  }

  Future<void> startRoom() async {
    if (state.isRunning || state.isStarting) return;
    state = state.copyWith(isStarting: true, error: null);
    try {
      Directory? downloadsDir = await getDownloadsDirectory();
      downloadsDir ??= await getApplicationDocumentsDirectory();
      final hostName = _ref.read(deviceSettingsProvider).deviceName;

      final port = await _webPortal.start(
        outputDir: downloadsDir.path,
        hostName: hostName,
        transportLabel:
            state.wifiDirectActive ? state.transportMode : 'wifi_lan',
      );
      final ip =
          state.wifiDirectActive && _p2pService.currentSession.ip.isNotEmpty
              ? _p2pService.currentSession.ip
              : await _webPortal.getLocalIpAddress();

      state = state.copyWith(
        isRunning: true,
        isStarting: false,
        portalUrl: 'http://$ip:$port/',
        sharedFiles: _webPortal.sharedFiles,
        receivedFiles: _webPortal.receivedFiles,
      );
    } catch (e) {
      debugPrint('ShareRoom start error: $e');
      state = state.copyWith(isStarting: false, error: e.toString());
    }
  }

  Future<void> toggleWifiDirectHotspot() async {
    if (state.wifiDirectActive) {
      await _p2pService.stopWifiDirect();
      final ip = await _webPortal.getLocalIpAddress();
      final port = _webPortal.port;
      state = state.copyWith(
        wifiDirectActive: false,
        wifiJoinQr: '',
        wifiSsid: '',
        wifiPassphrase: '',
        transportMode: 'wifi_lan',
        showWifiQrTab: false,
        portalUrl: port != null ? 'http://$ip:$port/' : state.portalUrl,
      );
      _webPortal.setTransportInfo(transportLabel: 'wifi_lan');
    } else {
      final session = await _p2pService.startLocalOnlyHotspot();
      if (session.active) {
        final port = _webPortal.port;
        final ip = session.ip.isNotEmpty
            ? session.ip
            : await _webPortal.getLocalIpAddress();
        state = state.copyWith(
          wifiDirectActive: true,
          wifiJoinQr: session.wifiJoinQrPayload,
          wifiSsid: session.ssid,
          wifiPassphrase: session.passphrase,
          transportMode: session.mode,
          portalUrl: port != null ? 'http://$ip:$port/' : state.portalUrl,
        );
        _webPortal.setTransportInfo(transportLabel: session.mode);
      } else {
        state = state.copyWith(
          error:
              'Wi-Fi Direct Hotspot is available on Android 8+ devices with Wi-Fi enabled.',
        );
      }
    }
  }

  void setQrTab(bool showWifiQr) {
    state = state.copyWith(showWifiQrTab: showWifiQr);
  }

  void addSharedFiles(List<String> paths) {
    _webPortal.addSharedFiles(paths);
    state = state.copyWith(sharedFiles: _webPortal.sharedFiles);
  }

  void removeSharedFile(String path) {
    _webPortal.removeSharedFile(path);
    state = state.copyWith(sharedFiles: _webPortal.sharedFiles);
  }

  Future<void> stopRoom() async {
    await _webPortal.stop();
    await _p2pService.stopWifiDirect();
    state = const ShareRoomState();
  }

  @override
  void dispose() {
    _portalSub?.cancel();
    _p2pSub?.cancel();
    _webPortal.stop();
    _p2pService.dispose();
    super.dispose();
  }
}

final shareRoomProvider =
    StateNotifierProvider.autoDispose<ShareRoomNotifier, ShareRoomState>((ref) {
  final notifier = ShareRoomNotifier(ref);
  notifier.startRoom();
  return notifier;
});
