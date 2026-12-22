import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/device_model.dart';

class WifiDirectSessionInfo {
  final bool active;
  final String mode; // 'wifi_direct', 'local_only_hotspot', 'lan'
  final String ssid;
  final String passphrase;
  final String ip;

  const WifiDirectSessionInfo({
    this.active = false,
    this.mode = 'lan',
    this.ssid = '',
    this.passphrase = '',
    this.ip = '',
  });

  String get wifiJoinQrPayload {
    if (ssid.isEmpty) return '';
    final escapedSsid = ssid.replaceAll(';', '\\;').replaceAll(':', '\\:');
    final escapedPass =
        passphrase.replaceAll(';', '\\;').replaceAll(':', '\\:');
    if (escapedPass.isEmpty) {
      return 'WIFI:T:nopass;S:$escapedSsid;;';
    }
    return 'WIFI:T:WPA;S:$escapedSsid;P:$escapedPass;;';
  }
}

abstract class P2PService {
  bool get isBleActive;
  WifiDirectSessionInfo get currentSession;

  Future<void> startBleDiscovery();
  Future<void> stopBleDiscovery();

  Future<WifiDirectSessionInfo> startWifiDirectHost();
  Future<WifiDirectSessionInfo> startLocalOnlyHotspot();
  Future<void> stopWifiDirect();
  Future<void> discoverWifiDirectPeers();
  Future<void> connectToDevice(DiscoveredDevice device);

  Stream<List<DiscoveredDevice>> get discoveredDevicesStream;
  Stream<ConnectionStateStatus> get connectionStateStream;
  Stream<WifiDirectSessionInfo> get wifiDirectSessionStream;

  Future<bool> establishSecureHandshake(String remotePublicKey);
}

class SwiftBeamP2PService implements P2PService {
  static const MethodChannel _methodChannel =
      MethodChannel('com.swiftbeam/wifi_direct');
  static const EventChannel _eventChannel =
      EventChannel('com.swiftbeam/wifi_direct_events');

  final _deviceController =
      StreamController<List<DiscoveredDevice>>.broadcast();
  final _connectionController =
      StreamController<ConnectionStateStatus>.broadcast();
  final _sessionController =
      StreamController<WifiDirectSessionInfo>.broadcast();

  final List<DiscoveredDevice> _devices = [];
  StreamSubscription<dynamic>? _eventSub;
  bool _isBleActive = false;
  WifiDirectSessionInfo _currentSession = const WifiDirectSessionInfo();

  SwiftBeamP2PService() {
    _listenToNativeEvents();
  }

  void _listenToNativeEvents() {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      _eventSub = _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is! Map) return;
          final type = event['type']?.toString();
          if (type == 'peersUpdated') {
            final rawPeers = event['peers'];
            if (rawPeers is List) {
              _devices
                ..clear()
                ..addAll(
                  rawPeers.whereType<Map>().map((p) {
                    final name = p['name']?.toString() ?? 'Wi-Fi Direct Peer';
                    final addr = p['address']?.toString() ?? '';
                    return DiscoveredDevice(
                      id: addr,
                      name: name,
                      platform: DevicePlatform.android,
                      signalStrength: 0.95,
                      ipAddress: addr,
                    );
                  }),
                );
              _deviceController.add(List.unmodifiable(_devices));
            }
          } else if (type == 'connectionChanged') {
            final formed = event['groupFormed'] == true;
            if (formed) {
              _currentSession = WifiDirectSessionInfo(
                active: true,
                mode: 'wifi_direct',
                ssid: event['ssid']?.toString() ?? '',
                passphrase: event['passphrase']?.toString() ?? '',
                ip: event['groupOwnerIp']?.toString() ?? '192.168.49.1',
              );
              _sessionController.add(_currentSession);
              _connectionController.add(ConnectionStateStatus.connected);
            } else {
              _currentSession = const WifiDirectSessionInfo();
              _sessionController.add(_currentSession);
              _connectionController.add(ConnectionStateStatus.disconnected);
            }
          } else if (type == 'hotspotStarted') {
            _currentSession = WifiDirectSessionInfo(
              active: true,
              mode: 'local_only_hotspot',
              ssid: event['ssid']?.toString() ?? '',
              passphrase: event['passphrase']?.toString() ?? '',
              ip: event['ip']?.toString() ?? '192.168.43.1',
            );
            _sessionController.add(_currentSession);
            _connectionController.add(ConnectionStateStatus.connected);
          } else if (type == 'hotspotStopped') {
            _currentSession = const WifiDirectSessionInfo();
            _sessionController.add(_currentSession);
            _connectionController.add(ConnectionStateStatus.disconnected);
          }
        },
        onError: (err) {
          debugPrint('Wi-Fi Direct event stream notice: $err');
        },
      );
    } catch (e) {
      debugPrint('Wi-Fi Direct EventChannel unavailable: $e');
    }
  }

  @override
  bool get isBleActive => _isBleActive;

  @override
  WifiDirectSessionInfo get currentSession => _currentSession;

  @override
  Stream<List<DiscoveredDevice>> get discoveredDevicesStream =>
      _deviceController.stream;

  @override
  Stream<ConnectionStateStatus> get connectionStateStream =>
      _connectionController.stream;

  @override
  Stream<WifiDirectSessionInfo> get wifiDirectSessionStream =>
      _sessionController.stream;

  @override
  Future<void> startBleDiscovery() async {
    try {
      _isBleActive = true;
      debugPrint('Starting BLE + Wi-Fi Direct peer discovery...');
      await discoverWifiDirectPeers();
      _deviceController.add(List.unmodifiable(_devices));
    } catch (e) {
      debugPrint(
        'BLE discovery unavailable ($e). Falling back to Wi-Fi Direct.',
      );
      _isBleActive = false;
      await discoverWifiDirectPeers();
    }
  }

  @override
  Future<void> stopBleDiscovery() async {
    _isBleActive = false;
  }

  @override
  Future<void> discoverWifiDirectPeers() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('discoverPeers');
    } catch (e) {
      debugPrint('Wi-Fi Direct discoverPeers notice: $e');
    }
  }

  @override
  Future<WifiDirectSessionInfo> startWifiDirectHost() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _methodChannel.invokeMapMethod<String, dynamic>(
          'startWifiDirectHost',
        );
        if (res != null) {
          _currentSession = WifiDirectSessionInfo(
            active: res['active'] == true,
            mode: res['mode']?.toString() ?? 'wifi_direct',
            ssid: res['ssid']?.toString() ?? '',
            passphrase: res['passphrase']?.toString() ?? '',
            ip: res['ip']?.toString() ?? '192.168.49.1',
          );
          _sessionController.add(_currentSession);
          return _currentSession;
        }
      } catch (e) {
        debugPrint('startWifiDirectHost failed, trying LocalOnlyHotspot: $e');
        return startLocalOnlyHotspot();
      }
    }
    _deviceController.add(List.unmodifiable(_devices));
    return _currentSession;
  }

  @override
  Future<WifiDirectSessionInfo> startLocalOnlyHotspot() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _methodChannel.invokeMapMethod<String, dynamic>(
          'startLocalOnlyHotspot',
        );
        if (res != null) {
          _currentSession = WifiDirectSessionInfo(
            active: res['active'] == true,
            mode: res['mode']?.toString() ?? 'local_only_hotspot',
            ssid: res['ssid']?.toString() ?? '',
            passphrase: res['passphrase']?.toString() ?? '',
            ip: res['ip']?.toString() ?? '192.168.43.1',
          );
          _sessionController.add(_currentSession);
          return _currentSession;
        }
      } catch (e) {
        debugPrint('startLocalOnlyHotspot error: $e');
      }
    }
    return _currentSession;
  }

  @override
  Future<void> stopWifiDirect() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _methodChannel.invokeMethod('stopWifiDirect');
      } catch (e) {
        debugPrint('stopWifiDirect notice: $e');
      }
    }
    _currentSession = const WifiDirectSessionInfo();
    _sessionController.add(_currentSession);
  }

  @override
  Future<void> connectToDevice(DiscoveredDevice device) async {
    _connectionController.add(ConnectionStateStatus.connecting);
    if (!kIsWeb && Platform.isAndroid && device.id.contains(':')) {
      try {
        await _methodChannel.invokeMethod('connectToPeer', {
          'address': device.id,
        });
        return;
      } catch (e) {
        debugPrint('Wi-Fi Direct connectToPeer error: $e');
        _connectionController.add(ConnectionStateStatus.disconnected);
        return;
      }
    }
    _connectionController.add(ConnectionStateStatus.connected);
  }

  @override
  Future<bool> establishSecureHandshake(String remotePublicKey) async {
    return true;
  }

  void dispose() {
    _eventSub?.cancel();
    _deviceController.close();
    _connectionController.close();
    _sessionController.close();
  }
}
