import 'package:flutter/material.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';
import '../widgets/glass_container.dart';

class HomeScreen extends StatelessWidget {
  final VoidCallback onSendPressed;
  final VoidCallback onReceivePressed;
  final VoidCallback onPermissionsPressed;
  final VoidCallback? onWebPortalPressed;

  const HomeScreen({
    super.key,
    required this.onSendPressed,
    required this.onReceivePressed,
    required this.onPermissionsPressed,
    this.onWebPortalPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: SwiftBeamColors.backgroundAmbientGradient,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: SwiftBeamColors.primaryCyan.withValues(
                            alpha: 0.15,
                          ),
                          border: Border.all(
                            color: SwiftBeamColors.primaryCyan.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/logo.png',
                            width: 32,
                            height: 32,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.bolt_rounded,
                              color: SwiftBeamColors.primaryCyan,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SwiftBeam',
                            style: SwiftBeamTypography.titleLarge,
                          ),
                          Text(
                            'Ultra-fast P2P Transfer',
                            style: SwiftBeamTypography.bodyMedium,
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.shield_outlined,
                      color: Colors.white70,
                    ),
                    onPressed: onPermissionsPressed,
                    tooltip: 'Permissions',
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Central Visual / Connection Illustration
              Expanded(
                child: GlassContainer(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              // Outer glowing ring
                              Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: SwiftBeamColors.primaryCyan
                                          .withValues(alpha: 0.25),
                                      blurRadius: 30,
                                      spreadRadius: 10,
                                    ),
                                    BoxShadow(
                                      color: SwiftBeamColors.accentPurple
                                          .withValues(alpha: 0.2),
                                      blurRadius: 40,
                                      spreadRadius: 5,
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: SwiftBeamColors.primaryGradient,
                                  boxShadow: [
                                    BoxShadow(
                                      color: SwiftBeamColors.primaryCyan
                                          .withValues(alpha: 0.4),
                                      blurRadius: 15,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: ClipOval(
                                    child: Image.asset(
                                      'assets/logo.png',
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        Icons.bolt_rounded,
                                        size: 56,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Ready to Beam',
                            style: SwiftBeamTypography.headlineMedium,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'High-speed encrypted peer-to-peer file sharing via QUIC & Wi-Fi Direct',
                            textAlign: TextAlign.center,
                            style: SwiftBeamTypography.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Action Cards: Split SEND / RECEIVE
              Row(
                children: [
                  Expanded(
                    child: GlassContainer(
                      padding: const EdgeInsets.all(20),
                      onTap: onSendPressed,
                      borderColor: SwiftBeamColors.primaryCyan.withValues(
                        alpha: 0.4,
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: SwiftBeamColors.primaryCyan.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: const Icon(
                              Icons.upload_rounded,
                              color: SwiftBeamColors.primaryCyan,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'SEND',
                            style: SwiftBeamTypography.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Share Files',
                            style: SwiftBeamTypography.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: GlassContainer(
                      padding: const EdgeInsets.all(20),
                      onTap: onReceivePressed,
                      borderColor: SwiftBeamColors.accentPurple.withValues(
                        alpha: 0.4,
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: SwiftBeamColors.accentPurple.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: const Icon(
                              Icons.download_rounded,
                              color: SwiftBeamColors.accentPurple,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'RECEIVE',
                            style: SwiftBeamTypography.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Scan & Accept',
                            style: SwiftBeamTypography.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (onWebPortalPressed != null) ...[
                const SizedBox(height: 14),
                GlassContainer(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  onTap: onWebPortalPressed,
                  borderColor: SwiftBeamColors.successGreen.withValues(
                    alpha: 0.4,
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        color: SwiftBeamColors.successGreen,
                        size: 28,
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Two-Way Web Portal & Wi-Fi Direct',
                              style: SwiftBeamTypography.titleMedium,
                            ),
                            Text(
                              'Send & receive simultaneously with any browser',
                              style: SwiftBeamTypography.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        color: Colors.white54,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
