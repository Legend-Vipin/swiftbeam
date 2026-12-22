import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:qr_flutter/qr_flutter.dart';
import '../providers/share_room_provider.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';
import '../widgets/glass_container.dart';
import '../widgets/neon_button.dart';
import '../widgets/transfer_widget.dart';

class ShareRoomScreen extends ConsumerWidget {
  const ShareRoomScreen({super.key});

  Future<void> _pickAndAddFiles(WidgetRef ref) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result != null) {
      final paths = result.paths.whereType<String>().toList();
      if (paths.isNotEmpty) {
        ref.read(shareRoomProvider.notifier).addSharedFiles(paths);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = ref.watch(shareRoomProvider);
    final notifier = ref.read(shareRoomProvider.notifier);

    final activeQrData =
        (room.showWifiQrTab && room.wifiJoinQr.isNotEmpty)
            ? room.wifiJoinQr
            : room.portalUrl;

    return Scaffold(
      backgroundColor: SwiftBeamColors.background,
      body: Container(
        decoration: const BoxDecoration(
          gradient: SwiftBeamColors.backgroundAmbientGradient,
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Two-Way Web Portal',
                            style: SwiftBeamTypography.headlineMedium,
                          ),
                          Text(
                            'Send & receive simultaneously with any browser',
                            style: SwiftBeamTypography.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: (room.connectedPeers > 0
                                ? SwiftBeamColors.successGreen
                                : SwiftBeamColors.primaryCyan)
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (room.connectedPeers > 0
                                  ? SwiftBeamColors.successGreen
                                  : SwiftBeamColors.primaryCyan)
                              .withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        room.connectedPeers > 0
                            ? '${room.connectedPeers} Peer Live'
                            : 'Waiting',
                        style: TextStyle(
                          color: room.connectedPeers > 0
                              ? SwiftBeamColors.successGreen
                              : SwiftBeamColors.primaryCyan,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Wi-Fi Direct / Offline Hotspot Toggle Card
                GlassContainer(
                  padding: const EdgeInsets.all(16),
                  borderColor: room.wifiDirectActive
                      ? SwiftBeamColors.successGreen.withValues(alpha: 0.45)
                      : SwiftBeamColors.primaryCyan.withValues(alpha: 0.25),
                  child: Row(
                    children: [
                      Icon(
                        room.wifiDirectActive
                            ? Icons.wifi_tethering_rounded
                            : Icons.wifi_rounded,
                        color: room.wifiDirectActive
                            ? SwiftBeamColors.successGreen
                            : SwiftBeamColors.primaryCyan,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              room.wifiDirectActive
                                  ? 'Wi-Fi Direct Hotspot Active'
                                  : 'Current Wi-Fi / LAN',
                              style: SwiftBeamTypography.titleMedium,
                            ),
                            Text(
                              room.wifiDirectActive && room.wifiSsid.isNotEmpty
                                  ? 'SSID: ${room.wifiSsid}  •  Pass: ${room.wifiPassphrase}'
                                  : 'Enable offline hotspot when no router is available',
                              style: SwiftBeamTypography.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: room.wifiDirectActive,
                        activeThumbColor: SwiftBeamColors.successGreen,
                        onChanged: (_) => notifier.toggleWifiDirectHotspot(),
                      ),
                    ],
                  ),
                ),

                if (room.error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    room.error!,
                    style: const TextStyle(
                      color: Colors.amberAccent,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Dual QR Card (Portal QR + Wi-Fi Auto-Join QR)
                GlassContainer(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      if (room.wifiJoinQr.isNotEmpty) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ChoiceChip(
                              label: const Text('1. Join Wi-Fi QR'),
                              selected: room.showWifiQrTab,
                              onSelected: (_) => notifier.setQrTab(true),
                            ),
                            const SizedBox(width: 10),
                            ChoiceChip(
                              label: const Text('2. Open Portal QR'),
                              selected: !room.showWifiQrTab,
                              onSelected: (_) => notifier.setQrTab(false),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (room.isStarting)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: CircularProgressIndicator(),
                        )
                      else if (activeQrData.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: QrImageView(
                            data: activeQrData,
                            version: QrVersions.auto,
                            size: 190,
                          ),
                        ),
                      const SizedBox(height: 12),
                      if (room.portalUrl.isNotEmpty)
                        InkWell(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: room.portalUrl),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Portal URL copied to clipboard'),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    room.portalUrl,
                                    style: const TextStyle(
                                      color: SwiftBeamColors.primaryCyan,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.copy_rounded,
                                  size: 16,
                                  color: Colors.white70,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Host Shared Files (Send to Browser)
                GlassContainer(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Shared to Browser (${room.sharedFiles.length})',
                            style: SwiftBeamTypography.titleMedium,
                          ),
                          TextButton.icon(
                            onPressed: () => _pickAndAddFiles(ref),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add Files'),
                          ),
                        ],
                      ),
                      if (room.sharedFiles.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Tap "Add Files" to push files live to connected browsers.',
                            style: SwiftBeamTypography.bodyMedium,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: room.sharedFiles.map((path) {
                            return Chip(
                              label: Text(
                                p.basename(path),
                                overflow: TextOverflow.ellipsis,
                              ),
                              deleteIcon: const Icon(Icons.close, size: 16),
                              onDeleted: () => notifier.removeSharedFile(path),
                            );
                          }).toList(),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Live Bidirectional Transfer Activity
                const Text(
                  'Live Transfer Activity',
                  style: SwiftBeamTypography.titleMedium,
                ),
                const SizedBox(height: 8),
                const TransferListWidget(),
                const SizedBox(height: 16),

                NeonButton(
                  label: 'Add Files to Share',
                  icon: Icons.upload_file_rounded,
                  onPressed: () => _pickAndAddFiles(ref),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
