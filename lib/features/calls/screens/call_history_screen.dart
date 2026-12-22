import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/constants/app_colors.dart';
import '../models/call_model.dart';
import '../providers/call_provider.dart';
import '../services/call_notification_service.dart';

class CallHistoryScreen extends StatefulWidget {
  const CallHistoryScreen({super.key});

  @override
  State<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends State<CallHistoryScreen> {
  List<CallRecordModel> _calls = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _loading = true);
    try {
      final list = await CallProvider.instance.fetchHistory();
      if (mounted) {
        setState(() {
          _calls = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLabel(CallRecordModel item) {
    switch (item.status) {
      case 'ended':
      case 'active':
        return item.durationSeconds > 0
            ? 'Durée ${item.formattedDuration}'
            : 'Terminé';
      case 'missed':
        return 'Appel manqué';
      case 'rejected':
        return 'Appel refusé';
      case 'cancelled':
        return 'Annulé';
      default:
        return item.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        title: const Text(
          'Historique des appels',
          style: TextStyle(
            color: AppColors.forestGreen,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: AppColors.forestGreen),
      ),
      body: RefreshIndicator(
        onRefresh: _loadHistory,
        color: AppColors.primaryGreen,
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primaryGreen),
              )
            : _calls.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      Icon(
                        LucideIcons.phoneCall,
                        size: 54,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          'Aucun appel enregistré pour le moment.',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: _calls.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final item = _calls[i];
                      final peer = item.peer;
                      final displayName = item.isGroup
                          ? 'Appel de groupe (${item.participantCount})'
                          : (peer?.nom ?? 'ApothiCare');
                      final avatar = CallNotificationService.resolveAvatarUrl(
                        peer?.photoProfil,
                      );
                      final isRed = item.isMissedOrRejected;
                      final dateStr = item.createdAt != null
                          ? DateFormat('dd/MM HH:mm').format(item.createdAt!.toLocal())
                          : '';
                      final initial = displayName.isNotEmpty
                          ? displayName[0].toUpperCase()
                          : 'A';

                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isRed
                                ? Colors.red.withValues(alpha: 0.25)
                                : const Color(0xFFE5EAE4),
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 23,
                              backgroundColor: AppColors.primaryGreen,
                              backgroundImage: avatar != null
                                  ? CachedNetworkImageProvider(avatar)
                                  : null,
                              child: avatar == null
                                  ? Text(
                                      initial,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: isRed
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(
                                        item.direction == 'outgoing'
                                            ? LucideIcons.arrowUpRight
                                            : LucideIcons.arrowDownLeft,
                                        size: 13,
                                        color: isRed
                                            ? const Color(0xFFDC2626)
                                            : AppColors.primaryGreen,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${_statusLabel(item)} • $dateStr',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: isRed
                                              ? const Color(0xFFDC2626)
                                              : Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (peer != null && peer.userId > 0)
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  CallProvider.instance.startOutgoingCall(
                                    peerId: peer.userId,
                                    peerName: peer.nom,
                                    peerAvatar: peer.photoProfil,
                                    isVideo: item.isVideo,
                                  );
                                },
                                icon: Icon(
                                  item.isVideo
                                      ? LucideIcons.video
                                      : LucideIcons.phone,
                                  color: AppColors.primaryGreen,
                                  size: 20,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
