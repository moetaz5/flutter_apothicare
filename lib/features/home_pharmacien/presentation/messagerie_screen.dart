import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter/services.dart';
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/garde_model.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/messagerie_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/call_service.dart';
import '../../calls/screens/call_history_screen.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/websocket_service.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/utils/app_toast.dart';
import '../../../core/utils/crypto_helper.dart';
import '../../../core/utils/keyboard_utils.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/wave_clipper.dart';

class MessagerieScreen extends StatefulWidget {
  const MessagerieScreen({super.key});

  @override
  State<MessagerieScreen> createState() => _MessagerieScreenState();
}

class _MessagerieScreenState extends State<MessagerieScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _newChatSearchController = TextEditingController();
  String _searchQuery = '';
  String _newChatSearchQuery = '';
  String _activeSegment = 'pharmacien'; // 'pharmacien' (incl. admin) | 'industrie'
  String _selectedFilter = 'all'; // 'all' | 'unread'
  MessagerieUser? _activeChatUser;
  ChatMessage? _replyToMessage;
  int? _tappedMessageIndex;
  int? _highlightedMessageIndex;
  final Map<int, GlobalKey> _messageItemKeys = {};
  bool _isTypingText = false;
  bool _showScrollToBottomBtn = false;
  bool _isSearchingInChat = false;
  String _inChatSearchQuery = '';
  List<int> _inChatMatchIndices = [];
  int _inChatCurrentMatchPos = 0;
  final TextEditingController _inChatSearchController = TextEditingController();
  final TextEditingController _msgInputController = TextEditingController();
  final FocusNode _msgInputFocusNode = FocusNode();
  final ScrollController _chatScrollController = ScrollController();
  Timer? _pollingTimer;
  int _listPollTick = 0;

  List<int> _historyIds = [];
  List<int> _pinnedIds = [];
  List<int> _dismissedIds = [];
  Map<String, String> _messageReactions = {};
  int? _loadedStorageUserId;

  void _syncScopedStorageForUser(int? userId) {
    if (_loadedStorageUserId == userId) return;
    _loadedStorageUserId = userId;
    _historyIds = StorageService.getConversationHistoryIds(userId);
    _pinnedIds = StorageService.getPinnedConversationIds(userId);
    _dismissedIds = StorageService.getDismissedConversationIds(userId);
    _messageReactions = StorageService.getMessageReactions(userId);
  }

  @override
  void initState() {
    super.initState();
    final initialUserId = StorageService.getUser()?.id;
    _syncScopedStorageForUser(initialUserId);

    _chatScrollController.addListener(_onChatScrollChanged);

    _msgInputController.addListener(() {
      final hasText = _msgInputController.text.trim().isNotEmpty;
      if (hasText != _isTypingText && mounted) {
        setState(() => _isTypingText = hasText);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsersAndCheckPendingChat();
      unawaited(CallService.instance.ensureCallPermissionsReady(
        promptFullScreenIfMissing: true,
        context: context,
      ));
    });

    // Real-time instant WebSocket listener
    WebSocketService().addListener(_onWebSocketIncoming);

    // Smart non-flickering polling fallback
    _pollingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _refreshCurrentChatOrUnread();
    });
  }

  void _onWebSocketIncoming(Map<String, dynamic> data) {
    if (!mounted) return;
    _refreshCurrentChatOrUnread();
  }

  void _refreshCurrentChatOrUnread() async {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final auth = context.read<AuthProvider>();
    final currentId = auth.currentUser?.id;
    if (currentId == null) return;

    final messagerie = context.read<MessagerieProvider>();
    messagerie.ensureActiveUser(currentId);
    if (NotificationService.pendingOpenChatUserId != null) {
      final targetId = NotificationService.pendingOpenChatUserId;
      NotificationService.pendingOpenChatUserId = null;
      final found = messagerie.users.where((u) => u.id == targetId).toList();
      if (found.isNotEmpty) {
        _openChat(found.first);
        return;
      }
    }

    if (_activeChatUser != null) {
      final prevCount = messagerie.currentMessages.length;
      await messagerie.fetchMessages(
        idSender: currentId,
        idReceiver: _activeChatUser!.id,
        silent: true,
      );
      if (mounted && messagerie.currentMessages.length > prevCount) {
        _scrollToBottomIfNearBottom();
      }
    } else {
      _listPollTick++;
      // Rafraîchir la liste complète toutes les 15s (3 ticks) pour ne pas saturer le CPU/serveur
      if (_listPollTick % 3 == 0) {
        await messagerie.fetchUsers(
          idGouvernorat: auth.currentUser?.idGouvernorat,
          idUser: currentId,
        );
      }
    }
  }

  void _scrollToBottomIfNearBottom() {
    if (!mounted || !_chatScrollController.hasClients) return;
    final maxScroll = _chatScrollController.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    final currentScroll = _chatScrollController.position.pixels;
    if (maxScroll - currentScroll < 200) {
      _scrollToBottom(jump: false);
    }
  }

  void _onChatScrollChanged() {
    if (!mounted || !_chatScrollController.hasClients) return;
    final maxScroll = _chatScrollController.position.maxScrollExtent;
    final currentScroll = _chatScrollController.position.pixels;
    final shouldShow = (maxScroll - currentScroll) > 220;
    if (shouldShow != _showScrollToBottomBtn) {
      setState(() => _showScrollToBottomBtn = shouldShow);
    }
  }

  @override
  void dispose() {
    NotificationService.activeOpenChatUserId = null;
    WebSocketService().removeListener(_onWebSocketIncoming);
    _pollingTimer?.cancel();
    _chatScrollController.removeListener(_onChatScrollChanged);
    _searchController.dispose();
    _newChatSearchController.dispose();
    _inChatSearchController.dispose();
    _msgInputController.dispose();
    dismissAppKeyboard();
    _msgInputFocusNode.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUsersAndCheckPendingChat({bool forceRefresh = false}) async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    final token = StorageService.getToken();
    if (!auth.isAuthenticated || user == null || user.id == null || token == null || token.isEmpty) {
      NotificationService.clearPendingNavigation();
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.signIn, (route) => false);
      }
      return;
    }

    final messagerie = context.read<MessagerieProvider>();
    _syncScopedStorageForUser(user.id);
    messagerie.ensureActiveUser(user.id);
    await Future.wait([
      messagerie.fetchUsers(
        idGouvernorat: user.idGouvernorat,
        idUser: user.id,
        forceRefresh: forceRefresh,
      ),
      messagerie.fetchUnreadCounts(idReceiver: user.id!),
    ]);
    if (!mounted) return;

    int? targetUserId = NotificationService.pendingOpenChatUserId;
    NotificationService.pendingOpenChatUserId = null;

    if (targetUserId == null) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map && args['userId'] != null) {
        targetUserId = int.tryParse(args['userId'].toString());
      }
    }

    if (targetUserId != null) {
      final found = messagerie.users.where((u) => u.id == targetUserId).toList();
      if (found.isNotEmpty) {
        _openChat(found.first);
      }
    }
  }

  void _openChat(MessagerieUser user) async {
    dismissAppKeyboard();
    final auth = context.read<AuthProvider>();
    final currentUser = auth.currentUser;
    final currentUserId = currentUser?.id;
    NotificationService.activeOpenChatUserId = user.id;
    // Add to history, un-dismiss if previously hidden, and move to top
    setState(() {
      _activeChatUser = user;
      _replyToMessage = null;
      _tappedMessageIndex = null;
      _highlightedMessageIndex = null;
      _showScrollToBottomBtn = false;
      _isSearchingInChat = false;
      _inChatSearchQuery = '';
      _inChatMatchIndices = [];
      _inChatCurrentMatchPos = 0;
      _inChatSearchController.clear();
      _messageItemKeys.clear();
      _dismissedIds.remove(user.id);
      _historyIds.remove(user.id);
      _historyIds.insert(0, user.id);
    });
    StorageService.saveConversationHistoryIds(_historyIds, currentUserId);
    StorageService.saveDismissedConversationIds(_dismissedIds, currentUserId);

    if (currentUserId != null) {
      final messagerie = context.read<MessagerieProvider>();
      unawaited(messagerie.markAsRead(idSender: user.id, idReceiver: currentUserId));
      messagerie.clearCurrentChat();
      await messagerie.fetchMessages(
            idSender: currentUserId,
            idReceiver: user.id,
          );
      if (mounted) {
        _scrollToBottom(jump: true);
      }
    }
  }

  void _closeChat() {
    _msgInputFocusNode.unfocus();
    dismissAppKeyboard();
    NotificationService.activeOpenChatUserId = null;
    setState(() {
      _activeChatUser = null;
      _replyToMessage = null;
      _tappedMessageIndex = null;
      _highlightedMessageIndex = null;
      _showScrollToBottomBtn = false;
      _isSearchingInChat = false;
      _inChatSearchQuery = '';
      _inChatMatchIndices = [];
      _inChatCurrentMatchPos = 0;
      _inChatSearchController.clear();
      _messageItemKeys.clear();
    });
    context.read<MessagerieProvider>().clearCurrentChat();
  }

  void _togglePinConversation(MessagerieUser user) {
    HapticFeedback.lightImpact();
    final currentUserId = context.read<AuthProvider>().currentUser?.id;
    setState(() {
      if (_pinnedIds.contains(user.id)) {
        _pinnedIds.remove(user.id);
      } else {
        _pinnedIds.insert(0, user.id);
      }
    });
    StorageService.savePinnedConversationIds(_pinnedIds, currentUserId);
  }

  void _removeConversationFromList(MessagerieUser user, int? currentUserId) {
    HapticFeedback.mediumImpact();
    setState(() {
      _historyIds.remove(user.id);
      _pinnedIds.remove(user.id);
      if (!_dismissedIds.contains(user.id)) {
        _dismissedIds.add(user.id);
      }
    });
    StorageService.saveConversationHistoryIds(_historyIds, currentUserId);
    StorageService.savePinnedConversationIds(_pinnedIds, currentUserId);
    StorageService.saveDismissedConversationIds(_dismissedIds, currentUserId);
    context.read<MessagerieProvider>().removeContactPreview(user.id, currentUserId);
  }

  void _showConversationOptionsSheet(MessagerieUser user, int? currentUserId) {
    HapticFeedback.mediumImpact();
    final isPinned = _pinnedIds.contains(user.id);
    final avatarBg = _getAvatarColor(user);
    final initial = user.nom.isNotEmpty ? user.nom[0].toUpperCase() : 'U';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: avatarBg, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.nom.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                        ),
                        Text(
                          user.roleLabel,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              ListTile(
                leading: Icon(
                  isPinned ? LucideIcons.pinOff : LucideIcons.pin,
                  color: AppColors.primaryGreenDark,
                ),
                title: Text(
                  isPinned ? 'Désépingler la discussion' : 'Épingler en haut',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _togglePinConversation(user);
                },
              ),
              if (currentUserId != null)
                ListTile(
                  leading: const Icon(LucideIcons.checkCheck, color: Color(0xFF3B82F6)),
                  title: const Text(
                    'Marquer comme lu',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A)),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.read<MessagerieProvider>().markAsRead(
                          idSender: user.id,
                          idReceiver: currentUserId,
                        );
                  },
                ),
              ListTile(
                leading: const Icon(LucideIcons.info, color: Color(0xFF64748B)),
                title: const Text(
                  'Informations du contact',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F172A)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openUserDetails(user);
                },
              ),
              ListTile(
                leading: const Icon(LucideIcons.trash2, color: Color(0xFFEF4444)),
                title: const Text(
                  'Retirer de la liste récente',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFFEF4444)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _removeConversationFromList(user, currentUserId);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getMessageReactionKey(ChatMessage msg, int index) {
    if (msg.id != null) return 'msg_${msg.id}';
    return 'msg_${msg.idSender}_${msg.idReceiver}_${msg.createdAt.millisecondsSinceEpoch}_$index';
  }

  /// Separates visible chat messages from `[[REACT:...]]` protocol messages and computes the synced reaction per message key.
  ({List<ChatMessage> visibleMessages, Map<String, String> syncedReactions})
      _extractVisibleMessagesAndReactions(List<ChatMessage> rawMessages) {
    final visible = <ChatMessage>[];
    final reactionEvents = <({int? targetMsgId, String emoji, String? snippet})>[];

    for (final m in rawMessages) {
      if (MessagerieProvider.isReactionMessage(m.content)) {
        final parsed = MessagerieProvider.parseReactionMessage(m.content);
        if (parsed != null) {
          reactionEvents.add(parsed);
        }
      } else {
        visible.add(m);
      }
    }

    final synced = <String, String>{};
    for (final ev in reactionEvents) {
      int targetIdx = -1;
      if (ev.targetMsgId != null && ev.targetMsgId! > 0) {
        targetIdx = visible.indexWhere((m) => m.id == ev.targetMsgId);
      }
      if (targetIdx == -1 && ev.snippet != null && ev.snippet!.isNotEmpty) {
        final targetClean = ev.snippet!.toLowerCase();
        for (int idx = visible.length - 1; idx >= 0; idx--) {
          final candidate = _getCleanSnippetForReply(visible[idx]).toLowerCase();
          if (candidate == targetClean ||
              (targetClean.length > 2 && candidate.contains(targetClean))) {
            targetIdx = idx;
            break;
          }
        }
      }

      if (targetIdx != -1) {
        final key = _getMessageReactionKey(visible[targetIdx], targetIdx);
        if (ev.emoji.isEmpty || ev.emoji == 'NONE') {
          synced.remove(key);
        } else {
          synced[key] = ev.emoji;
        }
      }
    }

    return (visibleMessages: visible, syncedReactions: synced);
  }

  void _showMessageActionMenu({
    required ChatMessage msg,
    required int index,
    required int currentUserId,
    required List<MessagerieUser> allUsers,
    String? activeReaction,
  }) {
    HapticFeedback.mediumImpact();
    final parsed = _parseMessageContent(msg.content);
    final reactionKey = _getMessageReactionKey(msg, index);
    final currentReaction = activeReaction ?? _messageReactions[reactionKey];
    const emojis = ['❤️', '👍', '😂', '😮', '😢', '🙏'];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              // Messenger Emoji Reaction Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: emojis.map((emoji) {
                    final isSelected = currentReaction == emoji;
                    return InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        HapticFeedback.selectionClick();
                        final newEmoji = isSelected ? 'NONE' : emoji;
                        setState(() {
                          if (isSelected) {
                            _messageReactions[reactionKey] = 'NONE';
                          } else {
                            _messageReactions[reactionKey] = emoji;
                          }
                        });
                        StorageService.saveMessageReactions(_messageReactions, currentUserId);
                        if (_activeChatUser != null) {
                          context.read<MessagerieProvider>().sendReaction(
                                idSender: currentUserId,
                                idReceiver: _activeChatUser!.id,
                                targetMessageId: msg.id,
                                emoji: newEmoji,
                                targetSnippet: _getCleanSnippetForReply(msg),
                              );
                        }
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primaryGreen.withValues(alpha: 0.18)
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 24)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(LucideIcons.reply, color: AppColors.primaryGreenDark),
                title: const Text(
                  'Répondre',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: Color(0xFF0F172A)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _triggerReplyTo(msg);
                },
              ),
              if (parsed.body.trim().isNotEmpty)
                ListTile(
                  leading: const Icon(LucideIcons.copy, color: Color(0xFF3B82F6)),
                  title: const Text(
                    'Copier le texte',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: Color(0xFF0F172A)),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Clipboard.setData(ClipboardData(text: parsed.body.trim()));
                    if (mounted) {
                      AppToast.showSuccess('Message copié dans le presse-papiers', context);
                    }
                  },
                ),
              ListTile(
                leading: const Icon(LucideIcons.forward, color: Color(0xFF8B5CF6)),
                title: const Text(
                  'Transférer à un contact',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: Color(0xFF0F172A)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showForwardMessageModal(msg, currentUserId, allUsers);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showForwardMessageModal(
    ChatMessage msg,
    int currentUserId,
    List<MessagerieUser> allUsers,
  ) {
    final parsed = _parseMessageContent(msg.content);
    final forwardText = parsed.body.trim().isNotEmpty
        ? parsed.body.trim()
        : _getCleanSnippetForReply(msg);
    String searchQ = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final contacts = allUsers.where((u) {
            if (searchQ.isEmpty) return true;
            return u.nom.toLowerCase().contains(searchQ.toLowerCase());
          }).toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.72,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Transférer le message',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TextField(
                        onChanged: (v) => setModalState(() => searchQ = v),
                        decoration: InputDecoration(
                          icon: const Icon(LucideIcons.search, size: 17, color: Color(0xFF94A3B8)),
                          hintText: 'Rechercher un destinataire...',
                          hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      itemCount: contacts.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 56),
                      itemBuilder: (c, i) {
                        final target = contacts[i];
                        final avatarBg = _getAvatarColor(target);
                        final initial = target.nom.isNotEmpty ? target.nom[0].toUpperCase() : 'U';
                        return ListTile(
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: avatarBg, shape: BoxShape.circle),
                            alignment: Alignment.center,
                            child: Text(
                              initial,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                          ),
                          title: Text(
                            target.nom.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          ),
                          trailing: ElevatedButton(
                            onPressed: () async {
                              Navigator.pop(modalCtx);
                              await context.read<MessagerieProvider>().sendMessage(
                                    idSender: currentUserId,
                                    idReceiver: target.id,
                                    content: forwardText,
                                    filePath: msg.localPath,
                                    fileBytes: msg.localBytes,
                                  );
                              if (mounted) {
                                AppToast.showSuccess('Transféré à ${target.nom}', context);
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryGreen,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            child: const Text('Envoyer', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  bool _isImagePath(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw == 'null') return false;
    final clean = raw.split('?').first.split('#').first.toLowerCase().trim();
    const imgExts = ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic', '.heif', '.jfif', '.avif'];
    return imgExts.any((ext) => clean.endsWith(ext));
  }

  bool _isImageMessage(ChatMessage msg) {
    if (msg.localPath != null && _isImagePath(msg.localPath)) return true;
    if (msg.fileUrl != null && _isImagePath(msg.fileUrl)) return true;
    return false;
  }

  String? _resolveMessageFileUrl(ChatMessage msg) {
    final rawPath = msg.fileUrl;
    if (rawPath == null || rawPath.isEmpty || rawPath == 'null') return null;
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) {
      return rawPath;
    } else if (rawPath.startsWith('/')) {
      return '${AppConstants.backBaseUrl.replaceAll(RegExp(r'/+$'), '')}$rawPath';
    } else {
      return '${AppConstants.backBaseUrl.replaceAll(RegExp(r'/+$'), '')}/$rawPath';
    }
  }

  Future<void> _shareOrSaveImageInApp({
    String? imageUrl,
    String? localPath,
    List<int>? localBytes,
  }) async {
    try {
      String? targetFilePath = localPath;
      if (targetFilePath == null && localBytes != null) {
        final dir = await getTemporaryDirectory();
        final f = File('${dir.path}/photo_${DateTime.now().millisecondsSinceEpoch}.jpg');
        await f.writeAsBytes(localBytes, flush: true);
        targetFilePath = f.path;
      } else if (targetFilePath == null && imageUrl != null) {
        final dir = await getTemporaryDirectory();
        final ext = imageUrl.split('?').first.split('.').last;
        final safeExt = ['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(ext.toLowerCase()) ? ext : 'jpg';
        final f = File('${dir.path}/photo_${DateTime.now().millisecondsSinceEpoch}.$safeExt');
        await Dio().download(imageUrl, f.path);
        targetFilePath = f.path;
      }
      if (targetFilePath != null) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(targetFilePath)],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.showError('Impossible d\'enregistrer l\'image', context);
      }
    }
  }

  void _openFullScreenImageViewer({
    String? imageUrl,
    String? localPath,
    List<int>? localBytes,
    required DateTime createdAt,
  }) {
    final TransformationController transformCtrl = TransformationController();

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Fermer',
      barrierColor: Colors.black.withValues(alpha: 0.96),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                // Full screen zoomable photo (double-tap or pinch-to-zoom)
                Positioned.fill(
                  child: GestureDetector(
                    onDoubleTap: () {
                      if (transformCtrl.value != Matrix4.identity()) {
                        transformCtrl.value = Matrix4.identity();
                      } else {
                        transformCtrl.value = Matrix4.diagonal3Values(2.4, 2.4, 1.0);
                      }
                    },
                    child: Center(
                      child: InteractiveViewer(
                        transformationController: transformCtrl,
                        minScale: 0.8,
                        maxScale: 5.0,
                        child: localPath != null
                            ? Image.file(
                                File(localPath),
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: double.infinity,
                              )
                            : localBytes != null
                                ? Image.memory(
                                    Uint8List.fromList(localBytes),
                                    fit: BoxFit.contain,
                                    width: double.infinity,
                                    height: double.infinity,
                                  )
                                : (imageUrl != null
                                    ? CachedNetworkImage(
                                        imageUrl: imageUrl,
                                        fit: BoxFit.contain,
                                        width: double.infinity,
                                        height: double.infinity,
                                        placeholder: (_, __) => const Center(
                                          child: CircularProgressIndicator(
                                            color: AppColors.primaryGreen,
                                          ),
                                        ),
                                        errorWidget: (_, __, ___) => const Center(
                                          child: Icon(
                                            LucideIcons.imageOff,
                                            color: Colors.white54,
                                            size: 42,
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink()),
                      ),
                    ),
                  ),
                ),

                // Top Bar inside the app (Close, Date/Time, Share/Save in-app without opening browser)
                Positioned(
                  top: 10,
                  left: 14,
                  right: 14,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                        ),
                        icon: const Icon(LucideIcons.x, color: Colors.white, size: 22),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          DateFormat('dd/MM/yyyy • HH:mm').format(createdAt),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _shareOrSaveImageInApp(
                          imageUrl: imageUrl,
                          localPath: localPath,
                          localBytes: localBytes,
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                        ),
                        icon: const Icon(LucideIcons.download, color: Colors.white, size: 20),
                        tooltip: 'Enregistrer / Partager',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _updateInChatSearch(String query, List<ChatMessage> messages) {
    final clean = query.trim().toLowerCase();
    final matches = <int>[];
    if (clean.isNotEmpty) {
      for (int i = 0; i < messages.length; i++) {
        final body = _parseMessageContent(messages[i].content).body.toLowerCase();
        if (body.contains(clean)) {
          matches.add(i);
        }
      }
    }
    setState(() {
      _inChatSearchQuery = query;
      _inChatMatchIndices = matches;
      _inChatCurrentMatchPos = matches.isNotEmpty ? matches.length - 1 : 0;
    });
    if (matches.isNotEmpty) {
      _jumpToMatchIndex(matches[_inChatCurrentMatchPos], messages);
    }
  }

  Future<void> _jumpToMatchIndex(int targetIndex, List<ChatMessage> messages) async {
    setState(() {
      _highlightedMessageIndex = targetIndex;
    });
    final key = _messageItemKeys[targetIndex];
    if (key?.currentContext != null) {
      await Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
        alignment: 0.35,
      );
    } else if (_chatScrollController.hasClients && messages.isNotEmpty) {
      final maxScroll = _chatScrollController.position.maxScrollExtent;
      final ratio = (targetIndex / messages.length).clamp(0.0, 1.0);
      await _chatScrollController.animateTo(
        (maxScroll * ratio).clamp(0.0, maxScroll),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _focusComposerInput() {
    if (!mounted || _activeChatUser == null) return;
    FocusScope.of(context).requestFocus(_msgInputFocusNode);
    _msgInputFocusNode.requestFocus();
    try {
      SystemChannels.textInput.invokeMethod('TextInput.show');
    } catch (_) {}
    final textLen = _msgInputController.text.length;
    _msgInputController.selection = TextSelection.fromPosition(
      TextPosition(offset: textLen),
    );
  }

  void _triggerReplyTo(ChatMessage msg) {
    HapticFeedback.lightImpact();
    setState(() {
      _replyToMessage = msg;
    });
    _focusComposerInput();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusComposerInput();
      Future.delayed(const Duration(milliseconds: 120), () {
        _focusComposerInput();
        _scrollToBottomIfNearBottom();
      });
    });
  }

  void _clearReplyTo() {
    setState(() {
      _replyToMessage = null;
    });
  }

  bool _isMissedOrRefusedCallBody(String rawBody) {
    final lower = rawBody.trim().toLowerCase();
    if (!lower.startsWith('📞 appel ') && !lower.startsWith('📹 appel ')) {
      return false;
    }
    return lower.contains('manqué') ||
        lower.contains('refusé') ||
        lower.contains('(occupé)');
  }

  ({String? replyAuthor, String? replySnippet, int? replyMsgId, String body}) _parseMessageContent(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('[[REPLY:')) {
      final endIdx = trimmed.indexOf(']]');
      if (endIdx != -1) {
        final header = trimmed.substring(8, endIdx);
        final parts = header.split('|');
        final author = parts.isNotEmpty ? parts[0].trim() : '';
        final snippet = parts.length > 1 ? parts[1].trim() : header.trim();
        final replyId = parts.length > 2 ? int.tryParse(parts[2].trim()) : null;
        final body = trimmed.substring(endIdx + 2).trim();
        return (
          replyAuthor: author.isNotEmpty ? author : 'Message',
          replySnippet: snippet.isNotEmpty ? snippet : '📷 Pièce jointe',
          replyMsgId: replyId,
          body: body,
        );
      }
    }
    return (replyAuthor: null, replySnippet: null, replyMsgId: null, body: raw);
  }

  Future<void> _scrollToRepliedMessage({
    int? targetMsgId,
    String? targetSnippet,
    required int currentIndex,
    required List<ChatMessage> messages,
  }) async {
    int targetIndex = -1;

    // 1. Recherche exacte par ID du message d'origine
    if (targetMsgId != null) {
      for (int idx = currentIndex - 1; idx >= 0; idx--) {
        if (messages[idx].id == targetMsgId) {
          targetIndex = idx;
          break;
        }
      }
      if (targetIndex == -1) {
        targetIndex = messages.indexWhere((m) => m.id == targetMsgId);
      }
    }

    // 2. Fallback par extrait (texte ou pièce jointe) pour les messages existants
    if (targetIndex == -1 && targetSnippet != null && targetSnippet.trim().isNotEmpty) {
      final cleanTarget = targetSnippet.trim().toLowerCase();
      final isPhotoTarget = cleanTarget.contains('photo');
      final isDocTarget = cleanTarget.contains('document');
      for (int idx = currentIndex - 1; idx >= 0; idx--) {
        final m = messages[idx];
        final candidateSnippet = _getCleanSnippetForReply(m).trim().toLowerCase();
        final hasAttachment = (m.fileUrl != null && m.fileUrl!.isNotEmpty && m.fileUrl != 'null') ||
            m.localPath != null ||
            m.localBytes != null;
        if (candidateSnippet == cleanTarget ||
            (cleanTarget.length > 2 && candidateSnippet.contains(cleanTarget)) ||
            ((isPhotoTarget || isDocTarget) && hasAttachment)) {
          targetIndex = idx;
          break;
        }
      }
    }

    if (targetIndex == -1) return;

    HapticFeedback.selectionClick();
    setState(() {
      _highlightedMessageIndex = targetIndex;
    });

    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && _highlightedMessageIndex == targetIndex) {
        setState(() {
          _highlightedMessageIndex = null;
        });
      }
    });

    final key = _messageItemKeys[targetIndex];
    if (key?.currentContext != null) {
      await Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
        alignment: 0.35,
      );
      return;
    }

    // Si le message est plus haut hors de la zone rendue par ListView.builder, on scrolle d'abord vers sa position estimée
    if (_chatScrollController.hasClients && messages.isNotEmpty) {
      final maxScroll = _chatScrollController.position.maxScrollExtent;
      final ratio = (targetIndex / messages.length).clamp(0.0, 1.0);
      final estimatedOffset = (maxScroll * ratio).clamp(0.0, maxScroll);
      await _chatScrollController.animateTo(
        estimatedOffset,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final builtCtx = _messageItemKeys[targetIndex]?.currentContext;
        if (builtCtx != null) {
          Scrollable.ensureVisible(
            builtCtx,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: 0.35,
          );
        }
      });
    }
  }

  String _getCleanSnippetForReply(ChatMessage msg) {
    final parsed = _parseMessageContent(msg.content);
    final cleanBody = parsed.body.trim();
    if (cleanBody.isNotEmpty) {
      final singleLine = cleanBody.replaceAll('\n', ' ').replaceAll(']]', '').replaceAll('|', ' ');
      return singleLine.length > 70 ? '${singleLine.substring(0, 70)}…' : singleLine;
    }
    if ((msg.fileUrl != null && msg.fileUrl!.isNotEmpty && msg.fileUrl != 'null') ||
        msg.localPath != null ||
        msg.localBytes != null) {
      final name = (msg.fileUrl ?? msg.localPath ?? '').toLowerCase();
      final isImg = ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'].any((ext) => name.endsWith(ext));
      return isImg ? '📷 Photo' : '📎 Document';
    }
    return 'Message';
  }

  void _openUserDetails(MessagerieUser user) {
    // Identique React Messenger.jsx :
    // rawValue = `${selectedUser?.id}-${selectedUser?.tva}-${selectedUser?.nom}`
    // encodedValue = AES.encrypt(rawValue, SECURE_KEY) -> user/getPharmacie (header 'code')
    final originalNom = (user.fullNom != null && user.fullNom!.isNotEmpty) ? user.fullNom! : user.nom;
    final rawValue = '${user.id}-${user.tva ?? 'undefined'}-$originalNom';
    final encoded = CryptoHelper.encryptCryptoJS(rawValue);

    Navigator.pushNamed(
      context,
      AppRoutes.fichePharmacie,
      arguments: GardeModel(
        id: user.id,
        nomPharmacie: originalNom,
        adresse: user.adresse,
        tel: user.tel,
        lat: user.lat,
        lng: user.lng,
        tva: user.tva,
        gouvernorat: user.gouvernorat,
        rawCode: encoded,
      ),
    );
  }

  void _scrollToBottom({bool jump = false}) {
    void performScroll({required bool forceJump}) {
      if (!mounted || !_chatScrollController.hasClients) return;
      final maxScroll = _chatScrollController.position.maxScrollExtent;
      if (maxScroll <= 0) return;

      final current = _chatScrollController.position.pixels;
      if ((maxScroll - current).abs() > 1.0) {
        if (forceJump) {
          _chatScrollController.jumpTo(maxScroll);
        } else {
          _chatScrollController.animateTo(
            maxScroll,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutQuad,
          );
        }
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      performScroll(forceJump: jump);

      // Second frame pass: once lazy bottom items in ListView.builder are built and measured
      WidgetsBinding.instance.addPostFrameCallback((_) {
        performScroll(forceJump: true);

        final visibleMsgs = _extractVisibleMessagesAndReactions(
          context.read<MessagerieProvider>().currentMessages,
        ).visibleMessages;
        if (visibleMsgs.isNotEmpty) {
          final lastCtx = _messageItemKeys[visibleMsgs.length - 1]?.currentContext;
          if (lastCtx != null) {
            Scrollable.ensureVisible(
              lastCtx,
              duration: Duration.zero,
              alignment: 1.0,
            );
          }
        }
        performScroll(forceJump: true);
      });

      // Follow-up passes to absorb any asynchronous image/font layout settling
      for (final delayMs in [60, 160, 320]) {
        Future.delayed(Duration(milliseconds: delayMs), () {
          if (!mounted || !_chatScrollController.hasClients) return;
          performScroll(forceJump: jump || delayMs > 100);
        });
      }
    });
  }

  PlatformFile? _selectedFile;
  XFile? _selectedImage;
  final ImagePicker _imagePicker = ImagePicker();

  void _clearAttachment() {
    setState(() {
      _selectedFile = null;
      _selectedImage = null;
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
      );
      if (picked != null) {
        setState(() {
          _selectedImage = picked;
          _selectedFile = null;
        });
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
    }
  }

  Future<void> _pickDocument() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        setState(() {
          _selectedFile = result.files.first;
          _selectedImage = null;
        });
      }
    } catch (e) {
      debugPrint('Error picking file: $e');
    }
  }

  void _showAttachmentOptionsModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Joindre une pièce',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildAttachmentOption(
                    icon: LucideIcons.camera,
                    label: 'Appareil photo',
                    color: const Color(0xFF3B82F6),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickImage(ImageSource.camera);
                    },
                  ),
                  _buildAttachmentOption(
                    icon: LucideIcons.image,
                    label: 'Galerie photo',
                    color: const Color(0xFF10B981),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickImage(ImageSource.gallery);
                    },
                  ),
                  _buildAttachmentOption(
                    icon: LucideIcons.fileText,
                    label: 'Document',
                    color: const Color(0xFF8B5CF6),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickDocument();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAttachmentOption({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF334155),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendMessage() async {
    final text = _msgInputController.text.trim();
    final hasAttachment = _selectedImage != null || _selectedFile != null;
    if ((text.isEmpty && !hasAttachment) || _activeChatUser == null) return;

    final auth = context.read<AuthProvider>();
    final currentUser = auth.currentUser;
    if (currentUser?.id == null) return;

    final targetUser = _activeChatUser!;
    _msgInputController.clear();

    String finalContent = text;
    if (_replyToMessage != null) {
      final replyMsg = _replyToMessage!;
      final isMyMsg = replyMsg.idSender == currentUser?.id;
      final authorName = (isMyMsg ? 'Vous' : targetUser.nom)
          .replaceAll('|', ' ')
          .replaceAll(']]', '');
      final snippet = _getCleanSnippetForReply(replyMsg);
      final idPart = replyMsg.id != null ? '|${replyMsg.id}' : '';
      finalContent = '[[REPLY:$authorName|$snippet$idPart]]\n$text';
    }

    String? filePath;
    List<int>? fileBytes;
    String? fileName;

    if (_selectedImage != null) {
      filePath = _selectedImage!.path;
      fileName = _selectedImage!.name;
    } else if (_selectedFile != null) {
      filePath = _selectedFile!.path;
      fileBytes = _selectedFile!.bytes;
      fileName = _selectedFile!.name;
    }

    _clearAttachment();
    _clearReplyTo();

    // Ensure target is in history at the top and un-dismissed
    setState(() {
      _dismissedIds.remove(targetUser.id);
      _historyIds.remove(targetUser.id);
      _historyIds.insert(0, targetUser.id);
    });
    StorageService.saveConversationHistoryIds(_historyIds, currentUser?.id);
    StorageService.saveDismissedConversationIds(_dismissedIds, currentUser?.id);

    _scrollToBottom(jump: false);

    final ok = await context.read<MessagerieProvider>().sendMessage(
          idSender: currentUser!.id!,
          idReceiver: targetUser.id,
          content: finalContent,
          filePath: filePath,
          fileBytes: fileBytes,
          fileName: fileName,
        );

    if (ok) {
      _scrollToBottom(jump: false);
    }
  }

  Future<void> _sendQuickLike() async {
    if (_activeChatUser == null) return;
    final auth = context.read<AuthProvider>();
    final currentUser = auth.currentUser;
    if (currentUser?.id == null) return;
    final targetUser = _activeChatUser!;
    String finalContent = '👍';
    if (_replyToMessage != null) {
      final replyMsg = _replyToMessage!;
      final isMyMsg = replyMsg.idSender == currentUser?.id;
      final authorName = (isMyMsg ? 'Vous' : targetUser.nom)
          .replaceAll('|', ' ')
          .replaceAll(']]', '');
      final snippet = _getCleanSnippetForReply(replyMsg);
      final idPart = replyMsg.id != null ? '|${replyMsg.id}' : '';
      finalContent = '[[REPLY:$authorName|$snippet$idPart]]\n👍';
      _clearReplyTo();
    }
    setState(() {
      _dismissedIds.remove(targetUser.id);
      _historyIds.remove(targetUser.id);
      _historyIds.insert(0, targetUser.id);
    });
    StorageService.saveConversationHistoryIds(_historyIds, currentUser?.id);
    StorageService.saveDismissedConversationIds(_dismissedIds, currentUser?.id);
    _scrollToBottom(jump: false);
    final ok = await context.read<MessagerieProvider>().sendMessage(
          idSender: currentUser!.id!,
          idReceiver: targetUser.id,
          content: finalContent,
        );
    if (ok) {
      _scrollToBottom(jump: false);
    }
  }

  String _formatMessengerListTime(String? rawDate) {
    if (rawDate == null || rawDate.isEmpty || rawDate == 'null') return '';
    DateTime? dt = DateTime.tryParse(rawDate) ?? DateTime.tryParse(rawDate.replaceAll(' ', 'T'));
    if (dt == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(msgDay).inDays;

    if (diffDays == 0) {
      return DateFormat('HH:mm').format(dt);
    } else if (diffDays == 1) {
      return 'Hier';
    } else if (diffDays < 7) {
      return DateFormat('EEE', 'fr_FR').format(dt);
    } else if (dt.year == now.year) {
      return DateFormat('d MMM', 'fr_FR').format(dt);
    }
    return DateFormat('dd/MM/yy').format(dt);
  }

  String _formatChatDayHeader(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(msgDay).inDays;

    if (diffDays == 0) {
      return "Aujourd'hui";
    } else if (diffDays == 1) {
      return 'Hier';
    } else if (dt.year == now.year) {
      return DateFormat('EEEE d MMMM', 'fr_FR').format(dt);
    }
    return DateFormat('d MMMM yyyy', 'fr_FR').format(dt);
  }

  Color _getAvatarColor(MessagerieUser user) {
    switch (user.idRole) {
      case 1:
        return const Color(0xFF22C55E); // Admin : Vert
      case 2:
        return const Color(0xFF3B82F6); // Pharmacien : Bleu
      case 3:
        return const Color(0xFF10B981); // Patient : Émeraude
      case 4:
        return const Color(0xFFF97316); // Conseil Régional : Orange
      case 5:
        return const Color(0xFFEC4899); // Grossiste / Partenaire : Rose
      case 6:
        return const Color(0xFF8B5CF6); // Industrie / Laboratoire : Violet
      case 7:
        return const Color(0xFF06B6D4); // Jeune Pharmacien : Cyan / Turquoise
      case 8:
        return const Color(0xFF0D9488); // Pharmacien Assistant : Teal
      default:
        return const Color(0xFF3B82F6); // Par défaut : Bleu
    }
  }

  Widget _buildSimpleFilterPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF45873B) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF45873B)
                : const Color(0xFFE5E7EB),
            width: 1.1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : const Color(0xFF374151),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icon,
    Color activeColor = AppColors.primaryGreen,
    int unreadCount = 0,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: isSelected ? activeColor : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSelected ? activeColor : const Color(0xFFCBD5E1),
                width: isSelected ? 1.5 : 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.28),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 13,
                    color: isSelected ? Colors.white : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected ? Colors.white : const Color(0xFF334155),
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withValues(alpha: 0.25)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    count.toString(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Red notification badge for unread messages
          if (unreadCount > 0)
            Positioned(
              top: -6,
              right: -3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                      blurRadius: 4,
                      offset: const Offset(0, 1.5),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.messageSquare, size: 8, color: Colors.white),
                    const SizedBox(width: 2.5),
                    Text(
                      unreadCount > 99 ? '99+' : unreadCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showNewConversationModal(List<MessagerieUser> allUsers, {String initialFilter = 'all'}) {
    _newChatSearchController.clear();
    _newChatSearchQuery = '';
    String modalFilter = initialFilter;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final pharmacienTotalCount = allUsers.where((u) => u.isPharmacien).length;
          final industrieTotalCount = allUsers.where((u) => u.isIndustrie).length;

          final unreadCounts = context.read<MessagerieProvider>().unreadCounts;
          int modalPharmacienUnread = 0;
          int modalIndustrieUnread = 0;
          int modalTotalUnread = 0;

          for (final u in allUsers) {
            final count = unreadCounts[u.id] ?? u.unreadCount;
            if (count > 0) {
              modalTotalUnread += count;
              if (u.isIndustrie) {
                modalIndustrieUnread += count;
              } else if (u.isPharmacien) {
                modalPharmacienUnread += count;
              }
            }
          }

          final filtered = allUsers.where((u) {
            if (modalFilter == 'pharmacien' && !u.isPharmacien) return false;
            if (modalFilter == 'industrie' && !u.isIndustrie) return false;
            if (_newChatSearchQuery.isNotEmpty) {
              final q = _newChatSearchQuery.toLowerCase();
              final matchName = u.nom.toLowerCase().contains(q);
              final matchLogin = (u.login ?? '').toLowerCase().contains(q);
              final matchGouv = (u.gouvernorat ?? '').toLowerCase().contains(q);
              final matchTel = (u.tel ?? '').toLowerCase().contains(q);
              if (!matchName && !matchLogin && !matchGouv && !matchTel) {
                return false;
              }
            }
            return true;
          }).toList()
            ..sort((a, b) => a.nom.compareTo(b.nom));

          return Container(
            height: MediaQuery.of(context).size.height * 0.85,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(28),
                topRight: Radius.circular(28),
              ),
            ),
            child: SafeArea(
              top: false,
              bottom: true,
              child: Column(
              children: [
                // Modal Handle Bar
                const SizedBox(height: 12),
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 14),

                // Modal Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nouvelle conversation',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Sélectionnez un contact pour échanger',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(modalCtx),
                        icon: const Icon(LucideIcons.x, color: Color(0xFF64748B)),
                        splashRadius: 20,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Search Bar inside Modal
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TextField(
                      controller: _newChatSearchController,
                      autofocus: false,
                      onChanged: (val) {
                        setModalState(() {
                          _newChatSearchQuery = val;
                        });
                      },
                      decoration: InputDecoration(
                        icon: const Icon(LucideIcons.search, color: Color(0xFF94A3B8), size: 18),
                        hintText: 'Rechercher par nom, gouvernorat, tél...',
                        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        suffixIcon: _newChatSearchQuery.isNotEmpty
                            ? IconButton(
                                onPressed: () {
                                  _newChatSearchController.clear();
                                  setModalState(() => _newChatSearchQuery = '');
                                },
                                icon: const Icon(LucideIcons.x, size: 16, color: Color(0xFF94A3B8)),
                                constraints: const BoxConstraints(),
                                padding: EdgeInsets.zero,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Modal Filter Chips
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    clipBehavior: Clip.none,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: Row(
                        children: [
                          _buildFilterChip(
                            label: 'Tous',
                            count: allUsers.length,
                            unreadCount: modalTotalUnread,
                            isSelected: modalFilter == 'all',
                            icon: LucideIcons.messagesSquare,
                            activeColor: AppColors.primaryGreen,
                            onTap: () => setModalState(() => modalFilter = 'all'),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Pharmaciens',
                            count: pharmacienTotalCount,
                            unreadCount: modalPharmacienUnread,
                            isSelected: modalFilter == 'pharmacien',
                            icon: LucideIcons.pill,
                            activeColor: AppColors.primaryGreen,
                            onTap: () => setModalState(() => modalFilter = 'pharmacien'),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Industrie',
                            count: industrieTotalCount,
                            unreadCount: modalIndustrieUnread,
                            isSelected: modalFilter == 'industrie',
                            icon: LucideIcons.building2,
                            activeColor: AppColors.primaryGreen,
                            onTap: () => setModalState(() => modalFilter = 'industrie'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // Contact list
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LucideIcons.searchX, size: 40, color: Color(0xFFCBD5E1)),
                              SizedBox(height: 8),
                              Text('Aucun contact correspondant',
                                  style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          itemCount: filtered.length,
                          separatorBuilder: (c, i) => const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 56),
                          itemBuilder: (c, i) {
                            final u = filtered[i];
                            final initial = u.nom.isNotEmpty ? u.nom[0].toUpperCase() : 'U';
                            final avatarBg = _getAvatarColor(u);

                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: avatarBg,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      u.nom.toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (u.isIndustrie)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryGreen.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: AppColors.primaryGreen.withValues(alpha: 0.35),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(LucideIcons.building2, size: 9, color: AppColors.primaryGreenDark),
                                          SizedBox(width: 2.5),
                                          Text(
                                            'INDUS',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.primaryGreenDark,
                                              letterSpacing: 0.2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                u.isIndustrie
                                    ? 'Laboratoire / Industrie pharmaceutique'
                                    : (u.login != null && u.login!.isNotEmpty ? u.login! : 'Pharmacien'),
                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                maxLines: 1,
                              ),
                              trailing: const Icon(LucideIcons.messageSquarePlus, size: 18, color: AppColors.primaryGreen),
                              onTap: () {
                                Navigator.pop(modalCtx);
                                _openChat(u);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
        },
      ),
    );
  }

  void _showContactIndustrieModal() {
    String searchQuery = '';
    bool isLoading = true;
    String? errorMsg;
    List<MessagerieUser> industries = [];
    bool didFetch = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          if (!didFetch) {
            didFetch = true;
            ApiClient().get('user/getIndustriesContact').then((resp) {
              final rawList = resp.data is List ? (resp.data as List) : const [];
              final parsed = rawList
                  .whereType<Map>()
                  .map((m) => MessagerieUser.fromMap(m))
                  .toList();
              if (modalCtx.mounted) {
                setModalState(() {
                  industries = parsed;
                  isLoading = false;
                });
              }
            }).catchError((_) {
              if (modalCtx.mounted) {
                setModalState(() {
                  errorMsg = 'Impossible de charger les industries.';
                  isLoading = false;
                });
              }
            });
          }

          final filtered = industries.where((u) {
            if (searchQuery.isEmpty) return true;
            final q = searchQuery.toLowerCase();
            return u.nom.toLowerCase().contains(q) ||
                (u.tel ?? '').toLowerCase().contains(q) ||
                (u.email ?? '').toLowerCase().contains(q);
          }).toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.78,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: AppColors.primaryGreen.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        LucideIcons.building2,
                        color: AppColors.primaryGreen,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Contact industrie',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.forestGreen,
                            ),
                          ),
                          Text(
                            isLoading
                                ? 'Chargement...'
                                : '${filtered.length} industrie${filtered.length > 1 ? 's' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(modalCtx),
                      icon: const Icon(LucideIcons.x, size: 20, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(
                    hintText: 'Rechercher une industrie...',
                    prefixIcon: const Icon(LucideIcons.search, size: 18, color: Color(0xFF64748B)),
                    filled: true,
                    fillColor: const Color(0xFFF3F6F2),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onChanged: (v) => setModalState(() => searchQuery = v.trim()),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primaryGreen,
                          ),
                        )
                      : errorMsg != null
                          ? Center(
                              child: Text(
                                errorMsg!,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFEF4444),
                                ),
                              ),
                            )
                          : filtered.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.building2,
                                        size: 42,
                                        color: Colors.grey.shade300,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        searchQuery.isEmpty
                                            ? 'Aucune industrie disponible.'
                                            : 'Aucun résultat pour « $searchQuery ».',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF64748B),
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, __) => const Divider(
                                    height: 1,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  itemBuilder: (_, idx) {
                                    final u = filtered[idx];
                                    final initial = u.nom.isNotEmpty
                                        ? u.nom[0].toUpperCase()
                                        : 'I';
                                    return ListTile(
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 4,
                                      ),
                                      leading: Container(
                                        width: 42,
                                        height: 42,
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              AppColors.primaryGreen,
                                              AppColors.primaryGreenDark,
                                            ],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          initial,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      title: Text(
                                        u.nom.toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1E293B),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        (u.tel ?? '').trim().isNotEmpty
                                            ? u.tel!.trim()
                                            : 'Laboratoire / Industrie pharmaceutique',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: const Icon(
                                        LucideIcons.messageSquarePlus,
                                        size: 18,
                                        color: AppColors.primaryGreen,
                                      ),
                                      onTap: () {
                                        Navigator.pop(modalCtx);
                                        _openChat(u);
                                      },
                                    );
                                  },
                                ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;
    if (index == 0) {
      Navigator.pushNamedAndRemoveUntil(context, user?.homeRoute ?? AppRoutes.homePharmacien, (r) => false);
    } else if (index == 1) {
      Navigator.pushNamed(context, AppRoutes.rechercheGarde);
    } else if (index == 2) {
      Navigator.pushNamed(context, user?.profileRoute ?? AppRoutes.profile);
    } else if (index == 3) {
      _showLogoutDialog();
    }
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Déconnexion', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.forestGreen)),
        content: const Text('Êtes-vous sûr de vouloir vous déconnecter ?'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await context.read<AuthProvider>().logout();
              if (mounted) {
                Navigator.pushNamedAndRemoveUntil(context, AppRoutes.signIn, (route) => false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Déconnexion', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final auth = context.watch<AuthProvider>();
    final messagerie = context.watch<MessagerieProvider>();

    final allUsers = messagerie.users;
    final unreadCounts = messagerie.unreadCounts;

    final currentUserId = auth.currentUser?.id;
    _syncScopedStorageForUser(currentUserId);

    final dismissedSet = _dismissedIds.toSet();
    final pinnedSet = _pinnedIds.toSet();
    final historyIndexMap = <int, int>{
      for (int i = 0; i < _historyIds.length; i++) _historyIds[i]: i,
    };

    // 1. Filter to ONLY conversations belonging to currentUserId with real messages, unread counts, or in current user's history
    final activeUsers = allUsers.where((u) {
      final hasUnread = (unreadCounts[u.id] ?? u.unreadCount) > 0;
      if (dismissedSet.contains(u.id) && !hasUnread) {
        return false;
      }
      final previewDate = messagerie.getPreviewDate(u);
      final previewText = messagerie.getPreviewText(u, currentUserId);
      final hasLastDate = previewDate != null &&
          previewDate.isNotEmpty &&
          previewDate != 'null';
      final hasLastMsg = previewText != null &&
          previewText.isNotEmpty &&
          previewText != 'null';
      final inHistory = historyIndexMap.containsKey(u.id);

      return hasLastDate || hasLastMsg || hasUnread || inHistory;
    }).toList();

    // Pre-compute epoch ms per active user for O(1) comparison during sort
    final epochByUserId = <int, int>{
      for (final u in activeUsers) u.id: messagerie.getPreviewEpochMs(u),
    };

    // 2. Sort active conversations: pinned first, unread first, latest message timestamp first, then history order
    activeUsers.sort((a, b) {
      // Pinned priority
      final pinA = pinnedSet.contains(a.id);
      final pinB = pinnedSet.contains(b.id);
      if (pinA != pinB) {
        return pinA ? -1 : 1;
      }

      // Unread count priority
      final unreadA = unreadCounts[a.id] ?? a.unreadCount;
      final unreadB = unreadCounts[b.id] ?? b.unreadCount;
      if (unreadA != unreadB && (unreadA > 0 || unreadB > 0)) {
        return unreadB.compareTo(unreadA);
      }

      // Date priority (most recent first) using pre-computed epoch ms
      final tsA = epochByUserId[a.id] ?? 0;
      final tsB = epochByUserId[b.id] ?? 0;
      if (tsA != tsB) {
        return tsB.compareTo(tsA);
      }

      // History priority
      final idxA = historyIndexMap[a.id];
      final idxB = historyIndexMap[b.id];
      if (idxA != null && idxB != null) {
        return idxA.compareTo(idxB);
      } else if (idxA != null) {
        return -1;
      } else if (idxB != null) {
        return 1;
      }

      return a.nom.toLowerCase().compareTo(b.nom.toLowerCase());
    });

    // 2b. Group Admins with Pharmaciens under the "Pharmaciens" tab, and Industries under "Industrie"
    final pharmacienActiveUsers = activeUsers.where((u) => !u.isIndustrie).toList();
    final pharmacienActiveCount = pharmacienActiveUsers.length;
    final allIndustries = allUsers.where((u) => u.isIndustrie).toList();
    final industrieActiveIds = activeUsers.where((u) => u.isIndustrie).map((u) => u.id).toSet();
    final industrieTabUsers = [
      ...activeUsers.where((u) => u.isIndustrie),
      ...allIndustries.where((u) => !industrieActiveIds.contains(u.id)),
    ];
    final industrieTabCount = industrieTabUsers.length;

    final segmentUsers =
        _activeSegment == 'industrie' ? industrieTabUsers : pharmacienActiveUsers;
    final unreadConvCount =
        segmentUsers.where((u) => (unreadCounts[u.id] ?? u.unreadCount) > 0).length;

    final filteredByRole = segmentUsers.where((u) {
      if (_selectedFilter == 'unread') {
        return (unreadCounts[u.id] ?? u.unreadCount) > 0;
      }
      return true;
    }).toList();

    // 3. Apply search query on active conversations (matches name or last message)
    final displayConversations = filteredByRole.where((u) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      final preview = (messagerie.getPreviewText(u, currentUserId) ?? '').toLowerCase();
      return u.nom.toLowerCase().contains(q) || preview.contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8F5),
      body: _activeChatUser != null
          ? _buildChatView(topPadding, currentUserId ?? 0, messagerie)
          : _buildConversationListView(
              topPadding,
              messagerie,
              allUsers,
              activeUsers,
              displayConversations,
              unreadCounts,
              currentUserId: currentUserId,
              totalActiveCount: segmentUsers.length,
              unreadConvCount: unreadConvCount,
              pharmacienActiveCount: pharmacienActiveCount,
              industrieActiveCount: industrieTabCount,
            ),
      bottomNavigationBar: _activeChatUser == null
          ? AppBottomNavBar(
              currentIndex: 0,
              notifCount: auth.unreadNotifications,
              onTap: _onBottomNavTapped,
            )
          : null,
    );
  }

  Widget _buildConversationListView(
    double topPadding,
    MessagerieProvider messagerie,
    List<MessagerieUser> allUsers,
    List<MessagerieUser> activeUsers,
    List<MessagerieUser> conversations,
    Map<int, int> unreadCounts, {
    required int? currentUserId,
    required int totalActiveCount,
    required int unreadConvCount,
    required int pharmacienActiveCount,
    required int industrieActiveCount,
  }) {
    // Unread counts per filter category (lookups O(1))
    int pharmacienUnreadCount = 0;
    int industrieUnreadCount = 0;
    int totalUnreadCount = 0;
    final allUserIds = <int>{};

    for (final u in allUsers) {
      allUserIds.add(u.id);
      final count = unreadCounts[u.id] ?? u.unreadCount;
      if (count > 0) {
        totalUnreadCount += count;
        if (u.isIndustrie) {
          industrieUnreadCount += count;
        } else if (u.isPharmacien) {
          pharmacienUnreadCount += count;
        }
      }
    }

    for (final entry in unreadCounts.entries) {
      if (allUserIds.contains(entry.key)) continue;
      if (entry.value > 0) {
        totalUnreadCount += entry.value;
      }
    }

    final pinnedSet = _pinnedIds.toSet();
    final showInitialLoader = conversations.isEmpty &&
        (messagerie.isLoadingUsers ||
            (!messagerie.hasLoadedUsers && !messagerie.usersLoadFailed));
    final showLoadError = conversations.isEmpty &&
        messagerie.usersLoadFailed &&
        !messagerie.isLoadingUsers;

    return RefreshIndicator(
      color: AppColors.primaryGreen,
      onRefresh: () => _loadUsersAndCheckPendingChat(forceRefresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
          // ─── SOFT GREEN HEADER (Style Messagerie de l'Ordre) ───
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: Color(0xFFE3EFE0),
              border: Border(
                bottom: BorderSide(color: Color(0xFFD3E4CF), width: 1),
              ),
            ),
            padding: EdgeInsets.only(
              top: topPadding + 12,
              bottom: 16,
              left: 16,
              right: 16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Bar: < Retour  &  + Nouveau message
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () {
                        dismissAppKeyboard();
                        Navigator.pop(context);
                      },
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: const Color(0xFF45873B).withValues(alpha: 0.45),
                            width: 1.2,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.chevronLeft,
                              size: 16,
                              color: Color(0xFF2F5E29),
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Retour',
                              style: TextStyle(
                                color: Color(0xFF2F5E29),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        if (_activeSegment == 'industrie') {
                          _showContactIndustrieModal();
                        } else {
                          _showNewConversationModal(
                            allUsers,
                            initialFilter: 'pharmacien',
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF45873B),
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF45873B).withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.plus, size: 16, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'Nouveau message',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Title Row
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF45873B),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        LucideIcons.messageCircle,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Messagerie sécurisée de l\'Ordre',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4A6247),
                            ),
                          ),
                          SizedBox(height: 1),
                          Text(
                            'Mes discussions',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                              letterSpacing: -0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (messagerie.isLoadingUsers)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF45873B),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                // Segmented 2-Tab Bar: Pharmaciens (incl. Admin) | Industrie
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() {
                            _activeSegment = 'pharmacien';
                            _selectedFilter = 'all';
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: _activeSegment == 'pharmacien'
                                  ? const Color(0xFF45873B)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.userPlus,
                                  size: 18,
                                  color: _activeSegment == 'pharmacien'
                                      ? Colors.white
                                      : const Color(0xFF2F5E29),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Pharmaciens',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: _activeSegment == 'pharmacien'
                                              ? Colors.white
                                              : const Color(0xFF1F2937),
                                        ),
                                      ),
                                      Text(
                                        '$pharmacienActiveCount discussion${pharmacienActiveCount > 1 ? 's' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: _activeSegment == 'pharmacien'
                                              ? Colors.white.withValues(alpha: 0.88)
                                              : const Color(0xFF6B7280),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() {
                            _activeSegment = 'industrie';
                            _selectedFilter = 'all';
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: _activeSegment == 'industrie'
                                  ? const Color(0xFF45873B)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.factory,
                                  size: 18,
                                  color: _activeSegment == 'industrie'
                                      ? Colors.white
                                      : const Color(0xFF2F5E29),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Industrie',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: _activeSegment == 'industrie'
                                              ? Colors.white
                                              : const Color(0xFF1F2937),
                                        ),
                                      ),
                                      Text(
                                        '$industrieActiveCount laboratoire${industrieActiveCount > 1 ? 's' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: _activeSegment == 'industrie'
                                              ? Colors.white.withValues(alpha: 0.88)
                                              : const Color(0xFF6B7280),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ─── SEARCH BAR & FILTER PILLS (Tous | Non lus | Appels) ───
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search Bar
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    decoration: InputDecoration(
                      icon: const Icon(
                        LucideIcons.search,
                        color: Color(0xFF9CA3AF),
                        size: 18,
                      ),
                      hintText: _activeSegment == 'industrie'
                          ? 'Rechercher un laboratoire...'
                          : 'Rechercher un confrère...',
                      hintStyle: const TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 13.5,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(
                                LucideIcons.x,
                                size: 16,
                                color: Color(0xFF9CA3AF),
                              ),
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.zero,
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Pills: Tous | Non lus | Appels
                Row(
                  children: [
                    _buildSimpleFilterPill(
                      label: 'Tous',
                      isSelected: _selectedFilter == 'all',
                      onTap: () => setState(() => _selectedFilter = 'all'),
                    ),
                    const SizedBox(width: 8),
                    _buildSimpleFilterPill(
                      label: unreadConvCount > 0
                          ? 'Non lus ($unreadConvCount)'
                          : 'Non lus',
                      isSelected: _selectedFilter == 'unread',
                      onTap: () => setState(() => _selectedFilter = 'unread'),
                    ),
                    const SizedBox(width: 8),
                    _buildSimpleFilterPill(
                      label: 'Appels',
                      isSelected: false,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CallHistoryScreen(),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (messagerie.totalUnreadCount > 0 && currentUserId != null)
                      InkWell(
                        onTap: () => messagerie.markAllAsRead(currentUserId),
                        borderRadius: BorderRadius.circular(14),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Text(
                            'Tout lire',
                            style: TextStyle(
                              color: Color(0xFF45873B),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Rounded top cap for the conversations card
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Container(
              height: 12,
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
            ),
          ),
              ],
            ),
          ),

          // Loading / Error / Empty / Lazy SliverList
          if (showInitialLoader)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: AppColors.primaryGreen,
                          ),
                        ),
                        SizedBox(height: 14),
                        Text(
                          'Chargement des discussions...',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else if (showLoadError)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFEF2F2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.wifiOff, size: 28, color: Color(0xFFEF4444)),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Impossible de charger les discussions',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () => _loadUsersAndCheckPendingChat(forceRefresh: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(LucideIcons.refreshCw, size: 16),
                        label: const Text('Réessayer', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (conversations.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.messageSquarePlus, size: 28, color: Color(0xFF94A3B8)),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _selectedFilter == 'industrie'
                            ? 'Aucune discussion avec l\'industrie'
                            : (_selectedFilter == 'pharmacien'
                                ? 'Aucune discussion avec un pharmacien'
                                : 'Aucune conversation récente'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _selectedFilter != 'all'
                            ? 'Appuyez ci-dessous pour démarrer un nouvel échange.'
                            : 'Appuyez sur le bouton "+" pour démarrer un échange avec un confrère ou partenaire.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        onPressed: () => _showNewConversationModal(allUsers, initialFilter: _selectedFilter),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 16),
                        label: const Text('Démarrer une discussion', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: conversations.length,
                itemBuilder: (ctx, i) {
                  final u = conversations[i];
                  final isLast = i == conversations.length - 1;
                  final unread = unreadCounts[u.id] ?? u.unreadCount;
                  final initial = u.nom.isNotEmpty ? u.nom[0].toUpperCase() : 'U';
                  final avatarBg = _getAvatarColor(u);
                  final previewText = messagerie.getPreviewText(u, currentUserId);
                  final previewDate = messagerie.getPreviewDate(u);
                  final timeLabel = _formatMessengerListTime(previewDate);
                  final isFromMe = messagerie.isLastMessageFromMe(u, currentUserId);
                  final isRead = messagerie.isLastMessageRead(u);
                  final isPinned = pinnedSet.contains(u.id);
                  final isMissedPreviewFromOther = !isFromMe &&
                      previewText != null &&
                      _isMissedOrRefusedCallBody(previewText);

                  return Container(
                    clipBehavior: isLast ? Clip.antiAlias : Clip.none,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: isLast
                          ? const BorderRadius.vertical(bottom: Radius.circular(24))
                          : null,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => _openChat(u),
                          onLongPress: () => _showConversationOptionsSheet(u, currentUserId),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: unread > 0 ? const Color(0xFFF0FDF4) : Colors.transparent,
                            ),
                            child: Row(
                              children: [
                                // Messenger Avatar circle with green online dot
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: avatarBg,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: avatarBg.withValues(alpha: 0.30),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        initial,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF22C55E),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 2.3),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 13),

                                // Name and real message preview
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    u.nom.toUpperCase(),
                                                    style: TextStyle(
                                                      fontSize: 14.5,
                                                      fontWeight: unread > 0 ? FontWeight.w900 : FontWeight.w700,
                                                      color: const Color(0xFF0F172A),
                                                      letterSpacing: -0.2,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (u.isIndustrie) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.primaryGreen.withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(
                                                        color: AppColors.primaryGreen.withValues(alpha: 0.35),
                                                        width: 0.8,
                                                      ),
                                                    ),
                                                    child: const Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(LucideIcons.building2, size: 9, color: AppColors.primaryGreenDark),
                                                        SizedBox(width: 2.5),
                                                        Text(
                                                          'INDUS',
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            fontWeight: FontWeight.w800,
                                                            color: AppColors.primaryGreenDark,
                                                            letterSpacing: 0.2,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          if (isPinned) ...[
                                            const SizedBox(width: 6),
                                            const Icon(
                                              LucideIcons.pin,
                                              size: 13,
                                              color: AppColors.primaryGreenDark,
                                            ),
                                          ],
                                          if (timeLabel.isNotEmpty) ...[
                                            const SizedBox(width: 5),
                                            Text(
                                              timeLabel,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w500,
                                                color: unread > 0 ? AppColors.primaryGreenDark : const Color(0xFF94A3B8),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (previewText != null || unread > 0) ...[
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            if (isFromMe && unread == 0 && previewText != null) ...[
                                              Icon(
                                                isRead ? LucideIcons.checkCheck : LucideIcons.check,
                                                size: 14,
                                                color: isRead ? AppColors.primaryGreen : const Color(0xFF94A3B8),
                                              ),
                                              const SizedBox(width: 4),
                                            ],
                                            Expanded(
                                              child: Text(
                                                previewText ?? '$unread nouveau(x) message(s)',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: unread > 0
                                                      ? FontWeight.w800
                                                      : (isMissedPreviewFromOther ? FontWeight.w700 : FontWeight.w500),
                                                  color: isMissedPreviewFromOther
                                                      ? const Color(0xFFDC2626)
                                                      : (unread > 0
                                                          ? const Color(0xFF0F172A)
                                                          : const Color(0xFF64748B)),
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (unread > 0) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                                decoration: BoxDecoration(
                                                  color: AppColors.primaryGreen,
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  unread > 99 ? '99+' : unread.toString(),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (!isLast)
                          const Divider(height: 1, color: Color(0xFFF1F5F9), indent: 74),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 30)),
          ],
        ],
      ),
    );
  }

  // ─── MESSENGER CHAT VIEW SCREEN ───
  Widget _buildChatView(double topPadding, int currentUserId, MessagerieProvider messagerie) {
    final extracted = _extractVisibleMessagesAndReactions(messagerie.currentMessages);
    final messages = extracted.visibleMessages;
    final syncedReactions = extracted.syncedReactions;
    final user = _activeChatUser!;
    final avatarBg = _getAvatarColor(user);
    final initial = user.nom.isNotEmpty ? user.nom[0].toUpperCase() : 'U';
    final canSendMessage = _isTypingText || _selectedImage != null || _selectedFile != null;

    return Column(
      children: [
        // ─── MESSENGER CHAT HEADER ───
        Container(
          padding: EdgeInsets.fromLTRB(8, topPadding + 8, 12, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(
              bottom: BorderSide(color: Color(0xFFE2E8F0), width: 0.8),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: _closeChat,
                icon: const Icon(LucideIcons.arrowLeft, color: AppColors.primaryGreenDark, size: 22),
                splashRadius: 22,
              ),
              Expanded(
                child: InkWell(
                  onTap: () => _openUserDetails(user),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: avatarBg,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF22C55E),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.nom.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                user.isIndustrie ? 'Industrie • En ligne' : 'En ligne',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF16A34A),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  dismissAppKeyboard();
                  CallService.instance.startOutgoingCall(
                    peerId: user.id,
                    peerName: user.nom,
                    peerAvatar: user.photoProfil,
                    isVideo: false,
                  );
                },
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: const Icon(LucideIcons.phone, color: AppColors.primaryGreen, size: 20),
                splashRadius: 20,
                tooltip: 'Appel audio',
              ),
              IconButton(
                onPressed: () {
                  dismissAppKeyboard();
                  CallService.instance.startOutgoingCall(
                    peerId: user.id,
                    peerName: user.nom,
                    peerAvatar: user.photoProfil,
                    isVideo: true,
                  );
                },
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: const Icon(LucideIcons.video, color: AppColors.primaryGreen, size: 21),
                splashRadius: 20,
                tooltip: 'Appel vidéo',
              ),
              IconButton(
                onPressed: () {
                  setState(() {
                    _isSearchingInChat = !_isSearchingInChat;
                    if (!_isSearchingInChat) {
                      dismissAppKeyboard();
                      _inChatSearchController.clear();
                      _inChatSearchQuery = '';
                      _inChatMatchIndices = [];
                      _highlightedMessageIndex = null;
                    }
                  });
                },
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: Icon(
                  _isSearchingInChat ? LucideIcons.searchX : LucideIcons.search,
                  color: AppColors.primaryGreen,
                  size: 19,
                ),
                splashRadius: 20,
                tooltip: 'Rechercher dans la conversation',
              ),
              IconButton(
                onPressed: () => _openUserDetails(user),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: const EdgeInsets.all(6),
                icon: const Icon(LucideIcons.info, color: AppColors.primaryGreen, size: 20),
                splashRadius: 20,
                tooltip: 'Informations du contact',
              ),
            ],
          ),
        ),

        // ─── IN-CHAT SEARCH BAR (MESSENGER STYLE) ───
        if (_isSearchingInChat)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border(
                bottom: BorderSide(color: Color(0xFFE2E8F0), width: 0.8),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TextField(
                      controller: _inChatSearchController,
                      autofocus: true,
                      onChanged: (q) => _updateInChatSearch(q, messages),
                      decoration: InputDecoration(
                        icon: const Icon(LucideIcons.search, size: 16, color: Color(0xFF94A3B8)),
                        hintText: 'Rechercher dans la discussion...',
                        hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ),
                if (_inChatSearchQuery.trim().isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    _inChatMatchIndices.isEmpty
                        ? '0/0'
                        : '${_inChatCurrentMatchPos + 1}/${_inChatMatchIndices.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF475569),
                    ),
                  ),
                  IconButton(
                    onPressed: _inChatMatchIndices.isEmpty
                        ? null
                        : () {
                            setState(() {
                              _inChatCurrentMatchPos = (_inChatCurrentMatchPos - 1 + _inChatMatchIndices.length) %
                                  _inChatMatchIndices.length;
                            });
                            _jumpToMatchIndex(_inChatMatchIndices[_inChatCurrentMatchPos], messages);
                          },
                    icon: const Icon(LucideIcons.chevronUp, size: 18, color: Color(0xFF334155)),
                    splashRadius: 18,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(6),
                  ),
                  IconButton(
                    onPressed: _inChatMatchIndices.isEmpty
                        ? null
                        : () {
                            setState(() {
                              _inChatCurrentMatchPos = (_inChatCurrentMatchPos + 1) % _inChatMatchIndices.length;
                            });
                            _jumpToMatchIndex(_inChatMatchIndices[_inChatCurrentMatchPos], messages);
                          },
                    icon: const Icon(LucideIcons.chevronDown, size: 18, color: Color(0xFF334155)),
                    splashRadius: 18,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(6),
                  ),
                ],
              ],
            ),
          ),

        // ─── MESSENGER MESSAGE THREAD ───
        Expanded(
          child: Container(
            color: Colors.white,
            child: messagerie.isLoadingMessages
                ? const Center(child: AppLoadingIndicator.page(message: 'Chargement de la discussion...'))
                : messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: avatarBg,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: avatarBg.withValues(alpha: 0.3),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                user.nom.toUpperCase(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                user.roleLabel,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 14),
                              InkWell(
                                onTap: _sendQuickLike,
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: const Color(0xFFBBF7D0)),
                                  ),
                                  child: const Text(
                                    'Dites bonjour 👋',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primaryGreenDark,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Stack(
                        children: [
                          ListView.builder(
                        controller: _chatScrollController,
                        physics: const ClampingScrollPhysics(),
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                        itemCount: messages.length,
                        itemBuilder: (ctx, i) {
                          final msg = messages[i];
                          final isMe = msg.idSender == currentUserId;
                          final prevMsg = i > 0 ? messages[i - 1] : null;
                          final nextMsg = i + 1 < messages.length ? messages[i + 1] : null;

                          // Day separator check
                          final bool showDayHeader = prevMsg == null ||
                              prevMsg.createdAt.year != msg.createdAt.year ||
                              prevMsg.createdAt.month != msg.createdAt.month ||
                              prevMsg.createdAt.day != msg.createdAt.day;

                          // Messenger grouping logic (same sender within 5 minutes & same day)
                          final bool isSameGroupAsPrev = !showDayHeader &&
                              prevMsg.idSender == msg.idSender &&
                              msg.createdAt.difference(prevMsg.createdAt).inMinutes.abs() < 5;

                          final bool isNextSameDay = nextMsg != null &&
                              nextMsg.createdAt.year == msg.createdAt.year &&
                              nextMsg.createdAt.month == msg.createdAt.month &&
                              nextMsg.createdAt.day == msg.createdAt.day;

                          final bool isSameGroupAsNext = isNextSameDay &&
                              nextMsg.idSender == msg.idSender &&
                              nextMsg.createdAt.difference(msg.createdAt).inMinutes.abs() < 5;

                          final bool isLastInGroup = !isSameGroupAsNext;
                          final bool isVeryLastSentByMe = isMe &&
                              i == messages.lastIndexWhere((m) => m.idSender == currentUserId);
                          final parsedContent = _parseMessageContent(msg.content);
                          final bool isMissedCallFromOther =
                              !isMe && _isMissedOrRefusedCallBody(parsedContent.body);
                          final bool isQuickEmojiOnly = parsedContent.replyAuthor == null &&
                              parsedContent.body.trim() == '👍' &&
                              (msg.fileUrl == null || msg.fileUrl!.isEmpty) &&
                              msg.localPath == null &&
                              msg.localBytes == null;

                          final timeStr = DateFormat('HH:mm').format(msg.createdAt);
                          final itemKey = _messageItemKeys.putIfAbsent(i, () => GlobalKey());
                          final isHighlighted = _highlightedMessageIndex == i;
                          final reactionKey = _getMessageReactionKey(msg, i);
                          final rawReaction = syncedReactions[reactionKey] ?? _messageReactions[reactionKey];
                          final reactionEmoji = (rawReaction == null || rawReaction == 'NONE' || rawReaction.isEmpty)
                              ? null
                              : rawReaction;

                          // Messenger dynamic corner radii
                          const double rFull = 20;
                          const double rGrouped = 5;
                          final BorderRadius bubbleRadius = isMe
                              ? BorderRadius.only(
                                  topLeft: const Radius.circular(rFull),
                                  bottomLeft: const Radius.circular(rFull),
                                  topRight: Radius.circular(isSameGroupAsPrev ? rGrouped : rFull),
                                  bottomRight: Radius.circular(isSameGroupAsNext ? rGrouped : rFull),
                                )
                              : BorderRadius.only(
                                  topRight: const Radius.circular(rFull),
                                  bottomRight: const Radius.circular(rFull),
                                  topLeft: Radius.circular(isSameGroupAsPrev ? rGrouped : rFull),
                                  bottomLeft: Radius.circular(isSameGroupAsNext ? rGrouped : rFull),
                                );

                          return Column(
                            key: itemKey,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Day Separator Pill
                              if (showDayHeader)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10, bottom: 12),
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        _formatChatDayHeader(msg.createdAt),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              // Tapped message full timestamp
                              if (_tappedMessageIndex == i)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4, top: 2),
                                  child: Center(
                                    child: Text(
                                      DateFormat('dd/MM/yyyy • HH:mm').format(msg.createdAt),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                ),

                              // Message Row (with Swipe-to-Reply & left mini avatar for incoming messages)
                              _MessengerSwipeToReply(
                                isMe: isMe,
                                onReply: () => _triggerReplyTo(msg),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 300),
                                  padding: EdgeInsets.only(
                                    top: isSameGroupAsPrev ? 1.5 : 6,
                                    bottom: isSameGroupAsNext ? 1.5 : 4,
                                    left: isHighlighted ? 6 : 0,
                                    right: isHighlighted ? 6 : 0,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isHighlighted
                                        ? AppColors.primaryGreen.withValues(alpha: 0.16)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (!isMe) ...[
                                        if (isLastInGroup)
                                          Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: avatarBg,
                                              shape: BoxShape.circle,
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              initial,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          )
                                        else
                                          const SizedBox(width: 28),
                                        const SizedBox(width: 8),
                                      ],

                                      // Bubble
                                      GestureDetector(
                                        onTap: () {
                                          if (_isImageMessage(msg)) {
                                            _openFullScreenImageViewer(
                                              imageUrl: _resolveMessageFileUrl(msg),
                                              localPath: msg.localPath,
                                              localBytes: msg.localBytes,
                                              createdAt: msg.createdAt,
                                            );
                                            return;
                                          }
                                          if (parsedContent.replyAuthor != null) {
                                            _scrollToRepliedMessage(
                                              targetMsgId: parsedContent.replyMsgId,
                                              targetSnippet: parsedContent.replySnippet,
                                              currentIndex: i,
                                              messages: messages,
                                            );
                                            return;
                                          }
                                          setState(() {
                                            _tappedMessageIndex =
                                                (_tappedMessageIndex == i) ? null : i;
                                          });
                                        },
                                        onLongPress: () => _showMessageActionMenu(
                                          msg: msg,
                                          index: i,
                                          currentUserId: currentUserId,
                                          allUsers: messagerie.users,
                                          activeReaction: reactionEmoji,
                                        ),
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Padding(
                                              padding: EdgeInsets.only(
                                                bottom: reactionEmoji != null ? 10 : 0,
                                              ),
                                              child: isQuickEmojiOnly
                                                  ? Padding(
                                                      padding: const EdgeInsets.symmetric(
                                                          horizontal: 4, vertical: 2),
                                                      child: Text(
                                                        '👍',
                                                        style: const TextStyle(fontSize: 34),
                                                      ),
                                                    )
                                                  : Container(
                                                      constraints: BoxConstraints(
                                                        maxWidth:
                                                            MediaQuery.of(context).size.width * 0.72,
                                                      ),
                                                      padding: const EdgeInsets.symmetric(
                                                          horizontal: 14, vertical: 9),
                                                      decoration: BoxDecoration(
                                                        gradient: isMe
                                                            ? const LinearGradient(
                                                                colors: [
                                                                  AppColors.primaryGreen,
                                                                  AppColors.primaryGreenDark
                                                                ],
                                                                begin: Alignment.topLeft,
                                                                end: Alignment.bottomRight,
                                                              )
                                                            : null,
                                                        color: isMe
                                                            ? null
                                                            : (isMissedCallFromOther
                                                                ? const Color(0xFFFEE2E2)
                                                                : const Color(0xFFF1F5F9)),
                                                        borderRadius: bubbleRadius,
                                                        border: isHighlighted
                                                            ? Border.all(
                                                                color: AppColors.primaryGreen,
                                                                width: 2,
                                                              )
                                                            : (isMissedCallFromOther
                                                                ? Border.all(
                                                                    color: const Color(0xFFFCA5A5),
                                                                    width: 1,
                                                                  )
                                                                : null),
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment: isMe
                                                            ? CrossAxisAlignment.end
                                                            : CrossAxisAlignment.start,
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          // Quoted Reply Box inside Bubble (Messenger style - cliquable pour scroller vers le message d'origine)
                                                          if (parsedContent.replyAuthor != null) ...[
                                                            GestureDetector(
                                                              onTap: () => _scrollToRepliedMessage(
                                                                targetMsgId: parsedContent.replyMsgId,
                                                                targetSnippet: parsedContent.replySnippet,
                                                                currentIndex: i,
                                                                messages: messages,
                                                              ),
                                                              child: Container(
                                                                margin: const EdgeInsets.only(bottom: 6),
                                                                padding: const EdgeInsets.symmetric(
                                                                  horizontal: 10,
                                                                  vertical: 6,
                                                                ),
                                                                decoration: BoxDecoration(
                                                                  color: isMe
                                                                      ? Colors.black.withValues(alpha: 0.14)
                                                                      : Colors.white.withValues(alpha: 0.85),
                                                                  borderRadius: BorderRadius.circular(10),
                                                                  border: Border(
                                                                    left: BorderSide(
                                                                      color: isMe
                                                                          ? Colors.white
                                                                          : AppColors.primaryGreen,
                                                                      width: 3,
                                                                    ),
                                                                  ),
                                                                ),
                                                                child: Column(
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment.start,
                                                                  mainAxisSize: MainAxisSize.min,
                                                                  children: [
                                                                    Row(
                                                                      mainAxisSize: MainAxisSize.min,
                                                                      children: [
                                                                        Icon(
                                                                          LucideIcons.reply,
                                                                          size: 11,
                                                                          color: isMe
                                                                              ? Colors.white.withValues(alpha: 0.9)
                                                                              : AppColors.primaryGreenDark,
                                                                        ),
                                                                        const SizedBox(width: 4),
                                                                        Flexible(
                                                                          child: Text(
                                                                            (!isMe &&
                                                                                    parsedContent.replyAuthor ==
                                                                                        'Vous')
                                                                                ? user.nom
                                                                                : parsedContent.replyAuthor!,
                                                                            maxLines: 1,
                                                                            overflow: TextOverflow.ellipsis,
                                                                            style: TextStyle(
                                                                              fontSize: 11,
                                                                              fontWeight: FontWeight.w800,
                                                                              color: isMe
                                                                                  ? Colors.white
                                                                                  : AppColors.primaryGreenDark,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                    const SizedBox(height: 2),
                                                                    Text(
                                                                      parsedContent.replySnippet ?? '',
                                                                      maxLines: 2,
                                                                      overflow: TextOverflow.ellipsis,
                                                                      style: TextStyle(
                                                                        fontSize: 12,
                                                                        fontWeight: FontWeight.w500,
                                                                        color: isMe
                                                                            ? Colors.white.withValues(alpha: 0.88)
                                                                            : const Color(0xFF475569),
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                          _buildMessageAttachment(msg, isMe),
                                                          if (parsedContent.body.trim().isNotEmpty)
                                                            Text(
                                                              parsedContent.body,
                                                              style: TextStyle(
                                                                fontSize: 14.5,
                                                                height: 1.3,
                                                                color: isMe
                                                                    ? Colors.white
                                                                    : (isMissedCallFromOther
                                                                        ? const Color(0xFFDC2626)
                                                                        : const Color(0xFF0F172A)),
                                                                fontWeight: isMissedCallFromOther
                                                                    ? FontWeight.w700
                                                                    : FontWeight.w500,
                                                              ),
                                                            ),
                                                          if (isLastInGroup ||
                                                              _tappedMessageIndex == i) ...[
                                                            const SizedBox(height: 3),
                                                            Row(
                                                              mainAxisSize: MainAxisSize.min,
                                                              children: [
                                                                Text(
                                                                  timeStr,
                                                                  style: TextStyle(
                                                                    fontSize: 10,
                                                                    color: isMe
                                                                        ? Colors.white
                                                                            .withValues(alpha: 0.78)
                                                                        : (isMissedCallFromOther
                                                                            ? const Color(0xFFEF4444)
                                                                                .withValues(alpha: 0.85)
                                                                            : const Color(0xFF94A3B8)),
                                                                    fontWeight: FontWeight.w600,
                                                                  ),
                                                                ),
                                                                if (isMe) ...[
                                                                  const SizedBox(width: 4),
                                                                  Icon(
                                                                    msg.lu == 1
                                                                        ? LucideIcons.checkCheck
                                                                        : LucideIcons.check,
                                                                    size: 12.5,
                                                                    color: msg.lu == 1
                                                                        ? const Color(0xFFBBF7D0)
                                                                        : Colors.white70,
                                                                  ),
                                                                ],
                                                              ],
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                            ),
                                            if (reactionEmoji != null)
                                              Positioned(
                                                bottom: 0,
                                                right: isMe ? 8 : null,
                                                left: isMe ? null : 8,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 5, vertical: 1.5),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius: BorderRadius.circular(12),
                                                    border: Border.all(
                                                        color: const Color(0xFFE2E8F0)),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color:
                                                            Colors.black.withValues(alpha: 0.08),
                                                        blurRadius: 4,
                                                        offset: const Offset(0, 1),
                                                      ),
                                                    ],
                                                  ),
                                                  child: Text(
                                                    reactionEmoji,
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // Messenger "Vu" / "Envoyé" status indicator under the very last sent message
                              if (isVeryLastSentByMe && i == messages.length - 1)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4, top: 1),
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      msg.lu == 1 ? 'Vu' : 'Envoyé',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                          if (_showScrollToBottomBtn)
                            Positioned(
                              right: 16,
                              bottom: 14,
                              child: InkWell(
                                onTap: () => _scrollToBottom(jump: false),
                                borderRadius: BorderRadius.circular(24),
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.primaryGreen.withValues(alpha: 0.4),
                                      width: 1.5,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.12),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    LucideIcons.arrowDown,
                                    size: 19,
                                    color: AppColors.primaryGreenDark,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
          ),
        ),

        // ─── MESSENGER REPLY-TO PREVIEW BANNER ───
        if (_replyToMessage != null)
          GestureDetector(
            onTap: _focusComposerInput,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(
                  top: BorderSide(color: Color(0xFFE2E8F0), width: 0.8),
                ),
              ),
            child: Row(
              children: [
                Container(
                  width: 3.5,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.reply,
                            size: 13,
                            color: AppColors.primaryGreenDark,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              _replyToMessage!.idSender == currentUserId
                                  ? 'Répondre à vous-même'
                                  : 'Répondre à ${user.nom}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryGreenDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _getCleanSnippetForReply(_replyToMessage!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 18, color: Color(0xFF64748B)),
                  onPressed: _clearReplyTo,
                  splashRadius: 18,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(6),
                  tooltip: 'Annuler la réponse',
                ),
              ],
            ),
            ),
          ),

        // ─── ATTACHMENT PREVIEW BANNER ───
        if (_selectedImage != null || _selectedFile != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F8EB),
              border: Border(
                top: BorderSide(color: AppColors.primaryGreen.withValues(alpha: 0.25)),
                bottom: BorderSide(color: AppColors.primaryGreen.withValues(alpha: 0.25)),
              ),
            ),
            child: Row(
              children: [
                if (_selectedImage != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(_selectedImage!.path),
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Photo sélectionnée',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                        ),
                        Text(
                          _selectedImage!.name,
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ] else if (_selectedFile != null) ...[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.fileText, color: AppColors.primaryGreen, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Document sélectionné',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                        ),
                        Text(
                          _selectedFile!.name,
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 18, color: Color(0xFFEF4444)),
                  onPressed: _clearAttachment,
                  splashRadius: 18,
                  tooltip: 'Supprimer la pièce jointe',
                ),
              ],
            ),
          ),

        // ─── MESSENGER COMPOSER BAR ───
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(
              top: BorderSide(color: Color(0xFFE2E8F0), width: 0.8),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!_isTypingText) ...[
                  IconButton(
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(LucideIcons.camera, color: AppColors.primaryGreen, size: 21),
                    splashRadius: 20,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                    tooltip: 'Appareil photo',
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    icon: const Icon(LucideIcons.image, color: AppColors.primaryGreen, size: 21),
                    splashRadius: 20,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                    tooltip: 'Galerie photo',
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    onPressed: _pickDocument,
                    icon: const Icon(LucideIcons.paperclip, color: AppColors.primaryGreen, size: 20),
                    splashRadius: 20,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                    tooltip: 'Document',
                  ),
                  const SizedBox(width: 6),
                ] else ...[
                  IconButton(
                    onPressed: _showAttachmentOptionsModal,
                    icon: const Icon(LucideIcons.circlePlus, color: AppColors.primaryGreen, size: 22),
                    splashRadius: 20,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                    tooltip: 'Plus d\'options',
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: _replyToMessage != null
                          ? Colors.white
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(22),
                      border: _replyToMessage != null
                          ? Border.all(color: AppColors.primaryGreen, width: 1.4)
                          : null,
                    ),
                    child: TextField(
                      controller: _msgInputController,
                      focusNode: _msgInputFocusNode,
                      autofocus: _replyToMessage != null,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onTap: () {
                        Future.delayed(const Duration(milliseconds: 300), () {
                          if (mounted) _scrollToBottomIfNearBottom();
                        });
                      },
                      decoration: InputDecoration(
                        hintText: _replyToMessage != null
                            ? 'Écrire votre réponse...'
                            : 'Aa',
                        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: canSendMessage ? _sendMessage : _sendQuickLike,
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: canSendMessage
                          ? const LinearGradient(
                              colors: [AppColors.primaryGreen, AppColors.primaryGreenDark],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : null,
                      color: canSendMessage ? null : const Color(0xFFF0FDF4),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: messagerie.isSending
                        ? const AppLoadingIndicator.small(color: Colors.white, size: 17)
                        : canSendMessage
                            ? const Icon(LucideIcons.send, color: Colors.white, size: 17)
                            : const Text('👍', style: TextStyle(fontSize: 19)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageAttachment(ChatMessage msg, bool isMe) {
    // 1. If it's a local file just sent optimistically
    if (msg.localPath != null || msg.localBytes != null) {
      final name = msg.fileUrl ?? msg.localPath ?? 'Fichier';
      final ext = name.split('?').first.split('.').last.toLowerCase();
      final isImg = _isImagePath(name);

      if (isImg) {
        return GestureDetector(
          onTap: () => _openFullScreenImageViewer(
            localPath: msg.localPath,
            localBytes: msg.localBytes,
            createdAt: msg.createdAt,
          ),
          child: Container(
            margin: const EdgeInsets.only(top: 4, bottom: 6),
            width: 230,
            height: 210,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Colors.black12,
            ),
            clipBehavior: Clip.antiAlias,
            child: msg.localPath != null
                ? Image.file(
                    File(msg.localPath!),
                    fit: BoxFit.cover,
                    width: 230,
                    height: 210,
                  )
                : Image.memory(
                    Uint8List.fromList(msg.localBytes!),
                    fit: BoxFit.cover,
                    width: 230,
                    height: 210,
                  ),
          ),
        );
      } else {
        return Container(
          margin: const EdgeInsets.only(top: 4, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isMe ? Colors.white.withValues(alpha: 0.15) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isMe ? Colors.white.withValues(alpha: 0.25) : const Color(0xFFCBD5E1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _getFileIcon(ext),
                size: 22,
                color: isMe ? Colors.white : AppColors.primaryGreenDark,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name.split(RegExp(r'[/\\]')).last,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isMe ? Colors.white : const Color(0xFF1E293B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      }
    }

    if (msg.fileUrl == null || msg.fileUrl!.isEmpty || msg.fileUrl == 'null') {
      return const SizedBox.shrink();
    }

    final rawPath = msg.fileUrl!;
    final String fullUrl;
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) {
      fullUrl = rawPath;
    } else if (rawPath.startsWith('/')) {
      fullUrl = '${AppConstants.backBaseUrl.replaceAll(RegExp(r'/+$'), '')}$rawPath';
    } else {
      fullUrl = '${AppConstants.backBaseUrl.replaceAll(RegExp(r'/+$'), '')}/$rawPath';
    }

    final fileName = rawPath.split('?').first.split('/').last.split('\\').last;
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
    final isImg = _isImagePath(rawPath);

    if (isImg) {
      return GestureDetector(
        onTap: () => _openFullScreenImageViewer(
          imageUrl: fullUrl,
          createdAt: msg.createdAt,
        ),
        child: Container(
          margin: const EdgeInsets.only(top: 4, bottom: 6),
          width: 230,
          height: 210,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: Colors.black12,
          ),
          clipBehavior: Clip.antiAlias,
          child: CachedNetworkImage(
            imageUrl: fullUrl,
            fit: BoxFit.cover,
            width: 230,
            height: 210,
            placeholder: (ctx, _) => Container(
              height: 210,
              width: 230,
              color: const Color(0xFFE2E8F0),
              alignment: Alignment.center,
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryGreen),
              ),
            ),
            errorWidget: (ctx, _, __) => Container(
              height: 210,
              width: 230,
              color: const Color(0xFFE2E8F0),
              alignment: Alignment.center,
              child: const Icon(LucideIcons.imageOff, color: Color(0xFF94A3B8)),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () => _openUrl(fullUrl),
      child: Container(
        margin: const EdgeInsets.only(top: 4, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? Colors.white.withValues(alpha: 0.15) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isMe ? Colors.white.withValues(alpha: 0.25) : const Color(0xFFCBD5E1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _getFileIcon(ext),
              size: 22,
              color: isMe ? Colors.white : AppColors.primaryGreenDark,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    fileName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isMe ? Colors.white : const Color(0xFF1E293B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Appuyer pour ouvrir',
                    style: TextStyle(
                      fontSize: 10,
                      color: isMe ? Colors.white70 : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              LucideIcons.download,
              size: 16,
              color: isMe ? Colors.white70 : const Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getFileIcon(String ext) {
    switch (ext) {
      case 'pdf':
        return LucideIcons.fileText;
      case 'doc':
      case 'docx':
        return LucideIcons.fileText;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return LucideIcons.fileSpreadsheet;
      case 'zip':
      case 'rar':
      case '7z':
        return LucideIcons.fileArchive;
      default:
        return LucideIcons.file;
    }
  }

  Future<void> _openUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Error launching url: $e');
    }
  }
}

/// Widget permettant de glisser (swipe) un message horizontalement façon Messenger pour y répondre
class _MessengerSwipeToReply extends StatefulWidget {
  final Widget child;
  final bool isMe;
  final VoidCallback onReply;

  const _MessengerSwipeToReply({
    required this.child,
    required this.isMe,
    required this.onReply,
  });

  @override
  State<_MessengerSwipeToReply> createState() => _MessengerSwipeToReplyState();
}

class _MessengerSwipeToReplyState extends State<_MessengerSwipeToReply> {
  double _dragOffset = 0.0;
  bool _hasTriggeredHaptic = false;
  static const double _triggerThreshold = 48.0;
  static const double _maxDrag = 72.0;

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0.0;
    setState(() {
      // Permet de glisser vers la droite (messages reçus) ou vers la gauche (messages envoyés), ou dans les deux sens
      final next = (_dragOffset + delta).clamp(-_maxDrag, _maxDrag);
      _dragOffset = next;
    });

    if (_dragOffset.abs() >= _triggerThreshold && !_hasTriggeredHaptic) {
      _hasTriggeredHaptic = true;
      HapticFeedback.selectionClick();
    } else if (_dragOffset.abs() < _triggerThreshold && _hasTriggeredHaptic) {
      _hasTriggeredHaptic = false;
    }
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final shouldTrigger = _dragOffset.abs() >= _triggerThreshold;
    setState(() {
      _dragOffset = 0.0;
      _hasTriggeredHaptic = false;
    });
    if (shouldTrigger) {
      widget.onReply();
    }
  }

  void _onHorizontalDragCancel() {
    if (_dragOffset != 0.0) {
      setState(() {
        _dragOffset = 0.0;
        _hasTriggeredHaptic = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dragOffset.abs() / _triggerThreshold).clamp(0.0, 1.0);
    final isSwipingRight = _dragOffset >= 0;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _onHorizontalDragUpdate,
      onHorizontalDragEnd: _onHorizontalDragEnd,
      onHorizontalDragCancel: _onHorizontalDragCancel,
      child: Stack(
        alignment: isSwipingRight ? Alignment.centerLeft : Alignment.centerRight,
        children: [
          if (progress > 0.05)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Transform.scale(
                scale: 0.6 + (0.4 * progress),
                child: Opacity(
                  opacity: progress,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: progress >= 1.0
                          ? AppColors.primaryGreen
                          : const Color(0xFFE2E8F0),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.reply,
                      size: 16,
                      color: progress >= 1.0
                          ? Colors.white
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dragOffset == 0.0
                ? const Duration(milliseconds: 180)
                : Duration.zero,
            curve: Curves.easeOutBack,
            transform: Matrix4.translationValues(_dragOffset, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
