import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import '../network/api_client.dart';
import '../services/notification_service.dart';
import '../storage/storage_service.dart';

class MessagerieUser {
  final int id;
  final String nom;
  final String? fullNom;
  final String? login;
  final String? tel;
  final String? email;
  final String? adresse;
  final String? tva;
  final String? gouvernorat;
  final double? lat;
  final double? lng;
  final String? photoProfil;
  final int? idRole;
  final int? idGouvernorat;
  final String? lastMessageDate;
  final String? lastMessage;
  final int? lastMessageSenderId;
  final int? lastMessageLu;
  final int unreadCount;

  MessagerieUser({
    required this.id,
    required this.nom,
    this.fullNom,
    this.login,
    this.tel,
    this.email,
    this.adresse,
    this.tva,
    this.gouvernorat,
    this.lat,
    this.lng,
    this.photoProfil,
    this.idRole,
    this.idGouvernorat,
    this.lastMessageDate,
    this.lastMessage,
    this.lastMessageSenderId,
    this.lastMessageLu,
    this.unreadCount = 0,
  });

  bool get isIndustrie => idRole == 6;
  bool get isPharmacien => idRole == 2 || idRole == 7 || idRole == 8 || (idRole != 6 && idRole != 1 && idRole != 3);
  bool get isAdmin => idRole == 1;

  String get roleLabel {
    if (isIndustrie) return 'Industrie';
    if (isAdmin) return 'Admin';
    return 'Pharmacien';
  }

  factory MessagerieUser.fromMap(Map<dynamic, dynamic> json, {int? currentUserId}) {
    final originalNom = (json['nom'] ?? json['username'] ?? json['login'] ?? 'Utilisateur').toString().trim();
    var rawNom = originalNom;
    final parts = rawNom.split(' ');
    if (parts.isNotEmpty && parts[0].toLowerCase() == 'pharmacie' && parts.length > 1) {
      rawNom = parts.sublist(1).join(' ').trim();
    }

    int parsedId = 0;
    if (json['id'] is int) {
      parsedId = json['id'];
    } else if (json['id'] != null) {
      parsedId = int.tryParse(json['id'].toString()) ?? 0;
    } else if (json['id_user'] != null) {
      parsedId = int.tryParse(json['id_user'].toString()) ?? 0;
    }

    // Do NOT fall back to json['updatedAt'] (which is the user profile row update date, not a message date)
    var rawLastDate = json['lastMessageDate'] ??
        json['last_message_date'] ??
        json['lastMessageTime'] ??
        json['date_dernier_message'];

    var rawLastMsg = json['lastMessage'] ??
        json['last_message'] ??
        json['dernier_message'] ??
        json['message_content'];
    if ((rawLastMsg == null || rawLastMsg.toString().trim().isEmpty || rawLastMsg.toString() == 'null') &&
        json['lastMessageFile'] != null &&
        json['lastMessageFile'].toString().isNotEmpty &&
        json['lastMessageFile'].toString() != 'null') {
      rawLastMsg = '📎 ${json['lastMessageFile']}';
    }

    final rawSenderId = json['lastMessageSenderId'] ??
        json['last_message_sender_id'] ??
        json['id_sender'];
    int? parsedSenderId = rawSenderId is int ? rawSenderId : int.tryParse(rawSenderId?.toString() ?? '');

    final rawReceiverId = json['lastMessageReceiverId'] ??
        json['last_message_receiver_id'] ??
        json['id_receiver'];
    final int? parsedReceiverId = rawReceiverId is int ? rawReceiverId : int.tryParse(rawReceiverId?.toString() ?? '');

    final rawLastLu = json['lastMessageLu'] ?? json['last_message_lu'];
    int? parsedLastLu = rawLastLu is int ? rawLastLu : int.tryParse(rawLastLu?.toString() ?? '');

    // Verify that the last message actually belongs to a conversation with currentUserId
    if (currentUserId != null) {
      final senderMismatch = parsedSenderId != null &&
          parsedSenderId != currentUserId &&
          parsedSenderId != parsedId;
      final receiverMismatch = parsedReceiverId != null &&
          parsedReceiverId != currentUserId &&
          parsedReceiverId != parsedId;
      final neitherIsCurrentUser = parsedSenderId != null &&
          parsedReceiverId != null &&
          parsedSenderId != currentUserId &&
          parsedReceiverId != currentUserId;

      if (senderMismatch || receiverMismatch || neitherIsCurrentUser) {
        rawLastMsg = null;
        rawLastDate = null;
        parsedSenderId = null;
        parsedLastLu = null;
      }
    }

    final hasValidMessage = rawLastMsg != null &&
        rawLastMsg.toString().trim().isNotEmpty &&
        rawLastMsg.toString() != 'null';
    if (!hasValidMessage) {
      rawLastMsg = null;
      rawLastDate = null;
    }

    final rawUnread = json['unreadCount'] ??
        json['unread'] ??
        json['unread_count'] ??
        json['count_unread'] ??
        json['nb_non_lu'] ??
        json['non_lu'];
    final parsedUnread = int.tryParse(rawUnread?.toString() ?? '') ?? 0;

    String? parsedGouv;
    if (json['top_gouvernorat'] is Map) {
      parsedGouv = json['top_gouvernorat']['nom']?.toString();
    } else if (json['gouvernorat'] != null) {
      parsedGouv = json['gouvernorat'].toString();
    }

    final rawLat = json['lat'] ?? json['latitude'];
    final rawLng = json['lng'] ?? json['longitude'];

    final rawRole = json['id_role'] ??
        json['idRole'] ??
        (json['roles'] is Map ? json['roles']['id'] : null) ??
        (json['role'] is Map ? json['role']['id'] : json['role']);

    return MessagerieUser(
      id: parsedId,
      nom: rawNom,
      fullNom: originalNom,
      login: json['login']?.toString(),
      tel: json['tel']?.toString(),
      email: json['email']?.toString(),
      adresse: (json['adresse'] ?? json['address'])?.toString(),
      tva: json['tva']?.toString(),
      gouvernorat: parsedGouv,
      lat: rawLat != null ? double.tryParse(rawLat.toString()) : null,
      lng: rawLng != null ? double.tryParse(rawLng.toString()) : null,
      photoProfil: json['photo_profil']?.toString(),
      idRole: rawRole is int ? rawRole : int.tryParse(rawRole?.toString() ?? ''),
      idGouvernorat: json['id_gouvernorat'] is int
          ? json['id_gouvernorat']
          : int.tryParse(json['id_gouvernorat']?.toString() ?? ''),
      lastMessageDate: rawLastDate?.toString(),
      lastMessage: rawLastMsg?.toString(),
      lastMessageSenderId: parsedSenderId,
      lastMessageLu: parsedLastLu,
      unreadCount: parsedUnread,
    );
  }

  MessagerieUser copyWith({
    int? lastMessageLu,
    int? unreadCount,
  }) {
    return MessagerieUser(
      id: id,
      nom: nom,
      fullNom: fullNom,
      login: login,
      tel: tel,
      email: email,
      adresse: adresse,
      tva: tva,
      gouvernorat: gouvernorat,
      lat: lat,
      lng: lng,
      photoProfil: photoProfil,
      idRole: idRole,
      idGouvernorat: idGouvernorat,
      lastMessageDate: lastMessageDate,
      lastMessage: lastMessage,
      lastMessageSenderId: lastMessageSenderId,
      lastMessageLu: lastMessageLu ?? this.lastMessageLu,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }

  Map<String, dynamic> toCacheMap() {
    return {
      'id': id,
      'nom': fullNom ?? nom,
      if (login != null) 'login': login,
      if (tel != null) 'tel': tel,
      if (email != null) 'email': email,
      if (adresse != null) 'adresse': adresse,
      if (tva != null) 'tva': tva,
      if (gouvernorat != null) 'gouvernorat': gouvernorat,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (photoProfil != null) 'photo_profil': photoProfil,
      if (idRole != null) 'id_role': idRole,
      if (idGouvernorat != null) 'id_gouvernorat': idGouvernorat,
      if (lastMessageDate != null) 'lastMessageDate': lastMessageDate,
      if (lastMessage != null) 'lastMessage': lastMessage,
      if (lastMessageSenderId != null) 'lastMessageSenderId': lastMessageSenderId,
      if (lastMessageLu != null) 'lastMessageLu': lastMessageLu,
      'unreadCount': unreadCount,
    };
  }
}

({List<MessagerieUser> users, bool serverProvidesLastMessages})
    _parseMessagerieUsersIsolate(Map<String, dynamic> args) {
  final rawList = args['rawList'] as List;
  final currentUserId = args['currentUserId'] as int?;
  final parsed = <MessagerieUser>[];
  bool serverProvidesLastMessages = false;

  for (final item in rawList) {
    if (item is Map) {
      if (!serverProvidesLastMessages &&
          (item.containsKey('lastMessage') ||
              item.containsKey('last_message') ||
              item.containsKey('dernier_message') ||
              item.containsKey('lastMessageDate') ||
              item.containsKey('last_message_date'))) {
        serverProvidesLastMessages = true;
      }
      final u = MessagerieUser.fromMap(item, currentUserId: currentUserId);
      if (u.id != 0 && (currentUserId == null || u.id != currentUserId)) {
        parsed.add(u);
      }
    }
  }

  return (users: parsed, serverProvidesLastMessages: serverProvidesLastMessages);
}

class ChatMessage {
  final int? id;
  final int idSender;
  final int idReceiver;
  final String content;
  final int lu;
  final DateTime createdAt;
  final String? fileUrl;
  final String? localPath;
  final List<int>? localBytes;

  ChatMessage({
    this.id,
    required this.idSender,
    required this.idReceiver,
    required this.content,
    required this.lu,
    required this.createdAt,
    this.fileUrl,
    this.localPath,
    this.localBytes,
  });

  factory ChatMessage.fromMap(Map<dynamic, dynamic> json) {
    DateTime parsedDate;
    try {
      final rawDate = json['createdAt'] ?? json['created_at'] ?? json['date'];
      parsedDate = rawDate != null ? DateTime.parse(rawDate.toString()) : DateTime.now();
    } catch (_) {
      parsedDate = DateTime.now();
    }

    return ChatMessage(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? ''),
      idSender: json['id_sender'] is int ? json['id_sender'] : int.tryParse(json['id_sender']?.toString() ?? '') ?? 0,
      idReceiver:
          json['id_receiver'] is int ? json['id_receiver'] : int.tryParse(json['id_receiver']?.toString() ?? '') ?? 0,
      content: (json['content'] ?? json['message'] ?? json['texte'] ?? '').toString(),
      lu: json['lu'] is int ? json['lu'] : int.tryParse(json['lu']?.toString() ?? '') ?? 0,
      createdAt: parsedDate,
      fileUrl: (json['file_path'] ?? json['file_url'] ?? json['file'] ?? json['filename'])?.toString(),
    );
  }
}

class MessagerieProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  List<MessagerieUser> _users = [];
  Map<int, int> _unreadCounts = {};
  Map<int, Map<String, dynamic>> _conversationPreviews = {};
  final Set<int> _sessionActiveContactIds = {};
  List<ChatMessage> _currentMessages = [];
  bool _isLoadingUsers = false;
  Future<void>? _inFlightUsersFetch;
  bool _hasLoadedUsersFromServer = false;
  bool _usersLoadFailed = false;
  bool _isLoadingMessages = false;
  bool _isSending = false;
  String? _errorMessage;
  int _aggregateUnreadCount = 0;
  final Map<int, DateTime> _locallyMarkedReadUntil = {};
  bool _hasInitialUnreadFetch = false;
  Future<void>? _inFlightUnreadFetch;
  Timer? _globalPollingTimer;
  int? _globalCurrentUserId;
  int? _activeOwnerUserId;

  static const List<String> _unreadEndpointCandidates = [
    'apinotif/getUnreadCounts',
    'message/getUnreadCounts',
    'api/getUnreadCounts',
  ];
  static String? _cachedWorkingUnreadEndpoint;

  MessagerieProvider() {
    final currentUser = StorageService.getUser();
    _activeOwnerUserId = currentUser?.id;
    _hydrateFromDisk(_activeOwnerUserId);
  }

  void _hydrateFromDisk(int? userId) {
    _conversationPreviews = StorageService.getConversationPreviews(userId);
    if (userId != null) {
      final cachedRaw = StorageService.getCachedMessagerieUsers(userId);
      if (cachedRaw.isNotEmpty) {
        _users = cachedRaw
            .map((m) => MessagerieUser.fromMap(m, currentUserId: userId))
            .where((u) => u.id != 0 && u.id != userId)
            .toList();
      }
    }
  }

  /// Ensures in-memory state belongs strictly to [userId].
  /// If the account changed, wipes previous user's state immediately.
  void ensureActiveUser(int? userId) {
    if (userId == null) {
      clearCache();
      return;
    }
    if (_activeOwnerUserId != userId) {
      _activeOwnerUserId = userId;
      _users = [];
      _unreadCounts = {};
      _aggregateUnreadCount = 0;
      _locallyMarkedReadUntil.clear();
      _currentMessages = [];
      _sessionActiveContactIds.clear();
      _hasInitialUnreadFetch = false;
      _inFlightUnreadFetch = null;
      _isLoadingUsers = false;
      _inFlightUsersFetch = null;
      _hasLoadedUsersFromServer = false;
      _usersLoadFailed = false;
      _isLoadingMessages = false;
      _isSending = false;
      _errorMessage = null;
      _hydrateFromDisk(userId);
    }
  }

  /// Completely wipes all in-memory messagerie caches (called on logout / session expiry).
  void clearCache() {
    stopGlobalPolling();
    _activeOwnerUserId = null;
    _users = [];
    _unreadCounts = {};
    _aggregateUnreadCount = 0;
    _locallyMarkedReadUntil.clear();
    _conversationPreviews = {};
    _sessionActiveContactIds.clear();
    _currentMessages = [];
    _hasInitialUnreadFetch = false;
    _inFlightUnreadFetch = null;
    _isLoadingUsers = false;
    _inFlightUsersFetch = null;
    _hasLoadedUsersFromServer = false;
    _usersLoadFailed = false;
    _isLoadingMessages = false;
    _isSending = false;
    _errorMessage = null;
    notifyListeners();
  }

  Map<int, Map<String, dynamic>> get conversationPreviews => _conversationPreviews;

  static bool isReactionMessage(String raw) {
    return raw.trim().startsWith('[[REACT:');
  }

  static ({int? targetMsgId, String emoji, String? snippet})? parseReactionMessage(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('[[REACT:')) return null;
    final endIdx = trimmed.indexOf(']]');
    if (endIdx == -1) return null;
    final header = trimmed.substring(8, endIdx);
    final parts = header.split('|');
    final targetId = parts.isNotEmpty ? int.tryParse(parts[0].trim()) : null;
    final emoji = parts.length > 1 ? parts[1].trim() : '';
    final snippet = parts.length > 2 ? parts.sublist(2).join('|').trim() : null;
    return (
      targetMsgId: (targetId != null && targetId > 0) ? targetId : null,
      emoji: emoji,
      snippet: snippet,
    );
  }

  static String stripReplyHeader(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('[[REACT:')) {
      final parsed = parseReactionMessage(trimmed);
      if (parsed != null) {
        if (parsed.emoji.isEmpty || parsed.emoji == 'NONE') {
          return 'Réaction';
        }
        if (parsed.snippet != null && parsed.snippet!.isNotEmpty) {
          return '${parsed.emoji} A réagi : "${parsed.snippet}"';
        }
        return '${parsed.emoji} A réagi à un message';
      }
    }
    if (trimmed.startsWith('[[REPLY:')) {
      final endIdx = trimmed.indexOf(']]');
      if (endIdx != -1) {
        final after = trimmed.substring(endIdx + 2).trim();
        return after.isNotEmpty ? '↩️ $after' : '↩️ Réponse';
      }
    }
    return trimmed;
  }

  String? getPreviewText(MessagerieUser u, int? currentUserId) {
    final cached = _conversationPreviews[u.id];
    final cachedOwner = cached?['ownerId'];
    final isValidCache = cached != null && (currentUserId == null || cachedOwner == null || cachedOwner == currentUserId);

    String? text = isValidCache ? cached['text']?.toString() : null;
    bool isMe = isValidCache && cached['isMe'] == true;

    if ((text == null || text.isEmpty || text == 'null') &&
        u.lastMessage != null &&
        u.lastMessage!.trim().isNotEmpty &&
        u.lastMessage != 'null') {
      text = u.lastMessage!.trim();
      isMe = currentUserId != null && u.lastMessageSenderId == currentUserId;
    }

    if (text == null || text.isEmpty || text == 'null') return null;
    final cleanText = stripReplyHeader(text);
    return isMe ? 'Vous : $cleanText' : cleanText;
  }

  String? getPreviewDate(MessagerieUser u) {
    final cached = _conversationPreviews[u.id];
    final cachedOwner = cached?['ownerId'];
    final isValidCache = cached != null &&
        (_activeOwnerUserId == null || cachedOwner == null || cachedOwner == _activeOwnerUserId);
    final cachedDate = isValidCache ? cached['date']?.toString() : null;
    final serverDate = u.lastMessageDate;
    if (cachedDate != null && cachedDate.isNotEmpty && cachedDate != 'null') {
      if (serverDate != null && serverDate.isNotEmpty && serverDate != 'null') {
        final d1 = DateTime.tryParse(cachedDate);
        final d2 = DateTime.tryParse(serverDate);
        if (d1 != null && d2 != null) {
          return d1.isAfter(d2) ? cachedDate : serverDate;
        }
      }
      return cachedDate;
    }
    return serverDate;
  }

  int getPreviewEpochMs(MessagerieUser u) {
    final cached = _conversationPreviews[u.id];
    final ts = cached?['ts'];
    if (ts is int && ts > 0) return ts;
    final raw = getPreviewDate(u);
    if (raw == null || raw.isEmpty || raw == 'null') return 0;
    final dt = DateTime.tryParse(raw) ?? DateTime.tryParse(raw.replaceAll(' ', 'T'));
    return dt?.millisecondsSinceEpoch ?? 0;
  }

  bool isLastMessageFromMe(MessagerieUser u, int? currentUserId) {
    final cached = _conversationPreviews[u.id];
    if (cached != null && cached.containsKey('isMe')) {
      return cached['isMe'] == true;
    }
    return currentUserId != null && u.lastMessageSenderId == currentUserId;
  }

  bool isLastMessageRead(MessagerieUser u) {
    final cached = _conversationPreviews[u.id];
    if (cached != null && cached.containsKey('lu')) {
      return cached['lu'] == 1 || cached['lu'] == true;
    }
    return u.lastMessageLu == 1;
  }

  void _updateContactPreview({
    required int contactId,
    required String text,
    required String dateIso,
    required bool isMe,
    int lu = 0,
    int? ownerId,
    bool persist = true,
  }) {
    final effectiveOwner = ownerId ?? _activeOwnerUserId ?? StorageService.getUser()?.id;
    if (effectiveOwner != null && contactId == effectiveOwner) return;
    final stripped = stripReplyHeader(text);
    final clean = stripped.isNotEmpty ? stripped : '📎 Pièce jointe';
    final dt = DateTime.tryParse(dateIso) ?? DateTime.tryParse(dateIso.replaceAll(' ', 'T'));
    _conversationPreviews[contactId] = {
      'text': clean,
      'date': dateIso,
      'ts': dt?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch,
      'isMe': isMe,
      'lu': lu,
      if (effectiveOwner != null) 'ownerId': effectiveOwner,
    };
    if (persist && effectiveOwner != null) {
      StorageService.saveConversationPreviews(_conversationPreviews, effectiveOwner);
    }
  }

  void removeContactPreview(int contactId, [int? userId]) {
    final effectiveOwner = userId ?? _activeOwnerUserId ?? StorageService.getUser()?.id;
    _sessionActiveContactIds.remove(contactId);
    if (_conversationPreviews.remove(contactId) != null) {
      if (effectiveOwner != null) {
        StorageService.saveConversationPreviews(_conversationPreviews, effectiveOwner);
      }
      notifyListeners();
    }
  }

  void startGlobalPolling(int userId) {
    ensureActiveUser(userId);
    if (_globalCurrentUserId == userId && _globalPollingTimer != null && _globalPollingTimer!.isActive) {
      return;
    }
    _globalCurrentUserId = userId;
    _globalPollingTimer?.cancel();
    fetchUnreadCounts(idReceiver: userId);
    _globalPollingTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_globalCurrentUserId != null) {
        fetchUnreadCounts(idReceiver: _globalCurrentUserId!);
      }
    });
  }

  void stopGlobalPolling() {
    _globalPollingTimer?.cancel();
    _globalPollingTimer = null;
    _globalCurrentUserId = null;
  }

  @override
  void dispose() {
    stopGlobalPolling();
    super.dispose();
  }

  List<MessagerieUser> get users => _users;
  Map<int, int> get unreadCounts => _unreadCounts;
  List<ChatMessage> get currentMessages => _currentMessages;
  bool get isLoadingUsers => _isLoadingUsers;
  bool get hasLoadedUsers => _hasLoadedUsersFromServer;
  bool get hasLoadedUnreadCounts => _hasInitialUnreadFetch;
  bool get usersLoadFailed => _usersLoadFailed;
  bool get isLoadingMessages => _isLoadingMessages;
  bool get isSending => _isSending;
  String? get errorMessage => _errorMessage;

  int get totalUnreadCount {
    final mapSum = _unreadCounts.values.fold(0, (sum, count) => sum + count);
    return mapSum > 0 ? mapSum : _aggregateUnreadCount;
  }

  /// Précharge silencieusement la liste complète des discussions dès l'écran d'accueil.
  void preWarmUsers({required int userId, int? idGouvernorat}) {
    ensureActiveUser(userId);
    if (_hasLoadedUsersFromServer || _inFlightUsersFetch != null) return;
    unawaited(
      fetchUsers(
        idGouvernorat: idGouvernorat,
        idUser: userId,
      ),
    );
  }

  Future<void> fetchUsers({
    int? idGouvernorat,
    int? idUser,
    bool forceRefresh = false,
  }) async {
    final effectiveUserId = idUser ?? StorageService.getUser()?.id;
    ensureActiveUser(effectiveUserId);

    if (_inFlightUsersFetch != null) {
      if (!forceRefresh) return _inFlightUsersFetch!;
      try {
        await _inFlightUsersFetch;
      } catch (_) {}
    }

    final future = _fetchUsersInternal(
      effectiveUserId: effectiveUserId,
      idGouvernorat: idGouvernorat,
      forceRefresh: forceRefresh,
    );
    _inFlightUsersFetch = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightUsersFetch, future)) {
        _inFlightUsersFetch = null;
      }
    }
  }

  Future<void> _fetchUsersInternal({
    required int? effectiveUserId,
    int? idGouvernorat,
    bool forceRefresh = false,
  }) async {
    final wasEmpty = _users.isEmpty;
    if (wasEmpty || forceRefresh) {
      _isLoadingUsers = true;
      if (forceRefresh) _usersLoadFailed = false;
      notifyListeners();
    } else if (_usersLoadFailed) {
      _usersLoadFailed = false;
    }

    try {
      final payload = <String, dynamic>{
        if (effectiveUserId != null) 'id_user': effectiveUserId,
        if (effectiveUserId != null) 'id': effectiveUserId,
        if (idGouvernorat != null && idGouvernorat != 0) 'id_gouvernorat': idGouvernorat,
      };

      Response? response;
      List<dynamic>? rawList;
      Object? lastError;

      for (int attempt = 0; attempt < 2; attempt++) {
        try {
          response = await _api.post(
            'user/getUsersMessagerie',
            data: payload,
            options: Options(
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 35),
            ),
            useCache: false,
            forceRefresh: true,
            timeout: const Duration(seconds: 35),
          );

          if (effectiveUserId != null &&
              _activeOwnerUserId != null &&
              _activeOwnerUserId != effectiveUserId) {
            return;
          }

          final data = response.data;
          if (data is List) {
            rawList = data;
          } else if (data is Map) {
            if (data['result'] is List) {
              rawList = data['result'] as List;
            } else if (data['data'] is List) {
              rawList = data['data'] as List;
            } else if (data['users'] is List) {
              rawList = data['users'] as List;
            }
          }

          if (rawList != null) {
            break;
          }
          lastError = Exception('Réponse invalide (${response.statusCode})');
        } catch (e) {
          lastError = e;
        }

        if (attempt == 0) {
          await Future.delayed(const Duration(milliseconds: 600));
          if (effectiveUserId != null &&
              _activeOwnerUserId != null &&
              _activeOwnerUserId != effectiveUserId) {
            return;
          }
        }
      }

      if (rawList == null) {
        if (lastError != null) {
          debugPrint('Error in fetchUsers after retry: $lastError');
        }
        _usersLoadFailed = !_hasLoadedUsersFromServer;
        _isLoadingUsers = false;
        notifyListeners();
        return;
      }

      final parseArgs = <String, dynamic>{
        'rawList': rawList,
        'currentUserId': effectiveUserId,
      };
      final parsedResult = rawList.length > 120
          ? await compute(_parseMessagerieUsersIsolate, parseArgs)
          : _parseMessagerieUsersIsolate(parseArgs);

      if (effectiveUserId != null &&
          _activeOwnerUserId != null &&
          _activeOwnerUserId != effectiveUserId) {
        return;
      }

      final parsedUsers = parsedResult.users;
      final serverProvidesLastMessages = parsedResult.serverProvidesLastMessages;

      bool hasChanges = wasEmpty || !_hasLoadedUsersFromServer;
      bool previewsModified = false;

      for (int i = 0; i < parsedUsers.length; i++) {
        var u = parsedUsers[i];
        final isRecentlyRead = _isLocallyMarkedRead(u.id);
        if (isRecentlyRead) {
          if (u.unreadCount > 0 || (u.lastMessageSenderId == u.id && u.lastMessageLu == 0)) {
            u = u.copyWith(
              unreadCount: 0,
              lastMessageLu: u.lastMessageSenderId == u.id ? 1 : u.lastMessageLu,
            );
            parsedUsers[i] = u;
          }
          _unreadCounts.remove(u.id);
        } else if (u.unreadCount > 0 && _unreadCounts[u.id] != u.unreadCount) {
          _unreadCounts[u.id] = u.unreadCount;
          hasChanges = true;
        }
        if (u.lastMessage != null &&
            u.lastMessage!.trim().isNotEmpty &&
            u.lastMessage != 'null') {
          final prev = _conversationPreviews[u.id];
          final newDate = u.lastMessageDate ?? DateTime.now().toIso8601String();
          final newIsMe = effectiveUserId != null && u.lastMessageSenderId == effectiveUserId;
          final newLu = isRecentlyRead && !newIsMe ? 1 : (u.lastMessageLu ?? 0);
          final cleanMsg = stripReplyHeader(u.lastMessage!);
          if (prev == null ||
              prev['text'] != cleanMsg ||
              prev['date'] != newDate ||
              prev['isMe'] != newIsMe ||
              prev['lu'] != newLu) {
            _updateContactPreview(
              contactId: u.id,
              text: u.lastMessage!,
              dateIso: newDate,
              isMe: newIsMe,
              lu: newLu,
              ownerId: effectiveUserId,
              persist: false,
            );
            previewsModified = true;
            hasChanges = true;
          }
        } else if (serverProvidesLastMessages &&
            u.unreadCount == 0 &&
            (_unreadCounts[u.id] ?? 0) == 0 &&
            !_sessionActiveContactIds.contains(u.id)) {
          if (_conversationPreviews.remove(u.id) != null) {
            previewsModified = true;
            hasChanges = true;
          }
        }
      }

      if (previewsModified && effectiveUserId != null) {
        unawaited(
          StorageService.saveConversationPreviews(_conversationPreviews, effectiveUserId),
        );
      }

      if (parsedUsers.length != _users.length) {
        hasChanges = true;
      }

      _users = parsedUsers;
      _hasLoadedUsersFromServer = true;
      _usersLoadFailed = false;
      _isLoadingUsers = false;

      if (effectiveUserId != null) {
        _saveActiveUsersToDisk(effectiveUserId);
      }

      if (hasChanges || forceRefresh) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error in fetchUsers: $e');
      _usersLoadFailed = !_hasLoadedUsersFromServer;
      if (_isLoadingUsers || _usersLoadFailed) {
        _isLoadingUsers = false;
        notifyListeners();
      }
    } finally {
      if (_isLoadingUsers) {
        _isLoadingUsers = false;
        notifyListeners();
      }
    }
  }

  Future<String?> _fetchLatestUnreadPreview({
    required int idSender,
    required int idReceiver,
  }) async {
    try {
      final res = await _api.post('message/getUnreadMessages', data: {
        'id_sender': idSender,
        'id_receiver': idReceiver,
      });
      if (res.data is List && (res.data as List).isNotEmpty) {
        final last = (res.data as List).last;
        if (last is Map) {
          final msg = ChatMessage.fromMap(last);
          final preview = msg.content.trim().isNotEmpty
              ? msg.content.trim()
              : '📷 Pièce jointe';
          _updateContactPreview(
            contactId: idSender,
            text: preview,
            dateIso: msg.createdAt.toIso8601String(),
            isMe: false,
            lu: 0,
          );
          return preview;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Probes known unread-count endpoints cleanly, verifies HTTP 2xx + valid body,
  /// and caches the working route so polling stays fast without wiping badges on 404/error.
  static Future<({Map<int, int> perSender, int aggregate, int total})?>
      fetchUnreadCountsSnapshot(
    ApiClient api, {
    required int idReceiver,
    int type = 2,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final candidates = _cachedWorkingUnreadEndpoint != null
        ? <String>[
            _cachedWorkingUnreadEndpoint!,
            ..._unreadEndpointCandidates.where((e) => e != _cachedWorkingUnreadEndpoint),
          ]
        : _unreadEndpointCandidates;

    ({Map<int, int> perSender, int aggregate, int total})? firstEmptyValid;
    String? firstEmptyEndpoint;

    for (final endpoint in candidates) {
      try {
        final response = await api.post(
          endpoint,
          data: {
            'id_receiver': idReceiver,
            'type': type,
          },
          timeout: timeout,
        );
        final status = response.statusCode ?? 0;
        if (status < 200 || status >= 300) {
          if (endpoint == _cachedWorkingUnreadEndpoint) {
            _cachedWorkingUnreadEndpoint = null;
          }
          continue;
        }
        final parsed = _parseUnreadCountsPayload(response.data);
        if (parsed == null) {
          if (endpoint == _cachedWorkingUnreadEndpoint) {
            _cachedWorkingUnreadEndpoint = null;
          }
          continue;
        }
        if (parsed.total > 0 || _cachedWorkingUnreadEndpoint == endpoint) {
          _cachedWorkingUnreadEndpoint = endpoint;
          return parsed;
        }
        if (firstEmptyValid == null) {
          firstEmptyValid = parsed;
          firstEmptyEndpoint = endpoint;
        }
      } catch (_) {
        if (endpoint == _cachedWorkingUnreadEndpoint) {
          _cachedWorkingUnreadEndpoint = null;
        }
      }
    }

    if (firstEmptyValid != null && firstEmptyEndpoint != null) {
      _cachedWorkingUnreadEndpoint = firstEmptyEndpoint;
      return firstEmptyValid;
    }
    return null;
  }

  static ({Map<int, int> perSender, int aggregate, int total})?
      _parseUnreadCountsPayload(dynamic rawData) {
    if (rawData == null) return null;

    if (rawData is num) {
      final agg = rawData.toInt() > 0 ? rawData.toInt() : 0;
      return (perSender: <int, int>{}, aggregate: agg, total: agg);
    }

    if (rawData is String) {
      final parsed = int.tryParse(rawData.trim());
      if (parsed != null) {
        final agg = parsed > 0 ? parsed : 0;
        return (perSender: <int, int>{}, aggregate: agg, total: agg);
      }
      return null;
    }

    const aggregateKeys = {
      'total',
      'count',
      'unread',
      'unread_count',
      'total_unread',
      'nb',
      'nb_non_lu',
      'nombre',
    };

    dynamic target = rawData;
    if (rawData is Map) {
      if (rawData['success'] == false ||
          rawData['ok'] == false ||
          rawData['status'] == false ||
          rawData.containsKey('error')) {
        return null;
      }
      final inner = rawData['data'] ??
          rawData['result'] ??
          rawData['counts'] ??
          rawData['unreadCounts'];
      if (inner != null) {
        target = inner;
      } else if (rawData.containsKey('message') && rawData.length <= 2) {
        final hasValidKey = rawData.keys.any((k) {
          final ks = k.toString().toLowerCase();
          return int.tryParse(ks) != null || aggregateKeys.contains(ks);
        });
        if (!hasValidKey) return null;
      }
    }

    final perSender = <int, int>{};
    int aggregate = 0;

    if (target is num) {
      aggregate = target.toInt() > 0 ? target.toInt() : 0;
    } else if (target is Map) {
      target.forEach((key, value) {
        final keyStr = key.toString().trim();
        final userId = int.tryParse(keyStr);
        final count = int.tryParse(value?.toString() ?? '') ?? 0;
        if (userId != null) {
          if (count > 0) {
            perSender[userId] = count;
          }
        } else if (count > 0 && aggregateKeys.contains(keyStr.toLowerCase())) {
          aggregate += count;
        }
      });
    } else if (target is List) {
      for (final item in target) {
        if (item is Map) {
          final senderId = int.tryParse(
            (item['id_sender'] ??
                    item['idSender'] ??
                    item['sender_id'] ??
                    item['id_user'] ??
                    item['id'])
                ?.toString() ??
                '',
          );
          final rawCnt = item['count'] ??
              item['unread'] ??
              item['unread_count'] ??
              item['nb'] ??
              item['nb_non_lu'];
          final count = int.tryParse(rawCnt?.toString() ?? '') ?? 1;
          if (count > 0) {
            if (senderId != null) {
              perSender[senderId] = (perSender[senderId] ?? 0) + count;
            } else {
              aggregate += count;
            }
          }
        }
      }
    } else {
      return null;
    }

    final perSenderSum = perSender.values.fold(0, (s, c) => s + c);
    final total = perSenderSum > 0 ? perSenderSum : aggregate;
    return (perSender: perSender, aggregate: aggregate, total: total);
  }

  Future<void> fetchUnreadCounts({required int idReceiver, int type = 2}) {
    if (_inFlightUnreadFetch != null) {
      return _inFlightUnreadFetch!;
    }
    final future = _fetchUnreadCountsInternal(idReceiver: idReceiver, type: type);
    _inFlightUnreadFetch = future;
    future.whenComplete(() {
      if (identical(_inFlightUnreadFetch, future)) {
        _inFlightUnreadFetch = null;
      }
    });
    return future;
  }

  Future<void> _fetchUnreadCountsInternal({
    required int idReceiver,
    int type = 2,
  }) async {
    try {
      final snapshot = await fetchUnreadCountsSnapshot(
        _api,
        idReceiver: idReceiver,
        type: type,
      );

      if (_activeOwnerUserId != null && _activeOwnerUserId != idReceiver) {
        return;
      }

      if (snapshot == null) {
        return;
      }

      final map = Map<int, int>.from(snapshot.perSender);
      final now = DateTime.now();
      _locallyMarkedReadUntil.removeWhere((_, until) => !now.isBefore(until));
      for (final readId in _locallyMarkedReadUntil.keys) {
        map.remove(readId);
      }
      final aggregate = snapshot.aggregate;

      // Trigger Messenger-style notification with real message content if new unread message is detected
      if (_hasInitialUnreadFetch && map.isNotEmpty) {
        for (final entry in map.entries) {
          final senderId = entry.key;
          final count = entry.value;
          final prevCount = _unreadCounts[senderId] ?? 0;
          if (count > prevCount) {
            final sender = _users.firstWhere(
              (u) => u.id == senderId,
              orElse: () => MessagerieUser(id: senderId, nom: 'Contact Apothicare'),
            );
            final realMsg = await _fetchLatestUnreadPreview(
              idSender: senderId,
              idReceiver: idReceiver,
            );
            NotificationService.showMessageNotification(
              senderId: senderId,
              senderName: sender.nom,
              message: realMsg ?? 'Vous a envoyé un message',
              payload: 'message:$senderId',
            );
          }
        }
      }

      final wasInitial = _hasInitialUnreadFetch;
      _hasInitialUnreadFetch = true;

      if (map.isEmpty && aggregate > 0) {
        final currentMapSum = _unreadCounts.values.fold(0, (s, c) => s + c);
        if (currentMapSum == aggregate) {
          if (_aggregateUnreadCount != 0 || !wasInitial) {
            _aggregateUnreadCount = 0;
            notifyListeners();
          }
          return;
        }
        final changed =
            _unreadCounts.isNotEmpty || _aggregateUnreadCount != aggregate || !wasInitial;
        if (changed) {
          _unreadCounts = {};
          _aggregateUnreadCount = aggregate;
          notifyListeners();
        }
        return;
      }

      bool countsChanged =
          map.length != _unreadCounts.length || _aggregateUnreadCount != 0 || !wasInitial;
      if (!countsChanged) {
        for (final entry in map.entries) {
          if (_unreadCounts[entry.key] != entry.value) {
            countsChanged = true;
            break;
          }
        }
      }
      if (countsChanged) {
        _unreadCounts = map;
        _aggregateUnreadCount = 0;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error in fetchUnreadCounts: $e');
    }
  }

  Future<void> fetchMessages({
    required int idSender,
    required int idReceiver,
    int type = 2,
    bool silent = false,
  }) async {
    if (!silent && _currentMessages.isEmpty) {
      _isLoadingMessages = true;
      notifyListeners();
    }

    try {
      final response = await _api.post('message/getMessages', data: {
        'id_sender': idSender,
        'id_receiver': idReceiver,
        'type': type,
      });

      List<dynamic>? rawList;
      if (response.data is List) {
        rawList = response.data as List;
      } else if (response.data is Map) {
        final map = response.data as Map;
        if (map['result'] is List) {
          rawList = map['result'] as List;
        } else if (map['data'] is List) {
          rawList = map['data'] as List;
        } else if (map['messages'] is List) {
          rawList = map['messages'] as List;
        }
      }

      bool hasChanges = false;
      if (rawList != null) {
        final newMessages = rawList
            .whereType<Map>()
            .map((m) => ChatMessage.fromMap(m))
            .toList();
        newMessages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

        hasChanges = newMessages.length != _currentMessages.length;
        if (!hasChanges) {
          for (int i = 0; i < newMessages.length; i++) {
            final oldM = _currentMessages[i];
            final newM = newMessages[i];
            if (oldM.id != newM.id || oldM.lu != newM.lu || oldM.content != newM.content) {
              hasChanges = true;
              break;
            }
          }
        }

        if (hasChanges || !silent) {
          _currentMessages = newMessages;
        }
        if (newMessages.isNotEmpty) {
          _sessionActiveContactIds.add(idReceiver);
          final lastMsg = newMessages.last;
          final isMe = lastMsg.idSender == idSender;
          _updateContactPreview(
            contactId: idReceiver,
            text: lastMsg.content.trim().isNotEmpty ? lastMsg.content : '📷 Pièce jointe',
            dateIso: lastMsg.createdAt.toIso8601String(),
            isMe: isMe,
            lu: isMe ? lastMsg.lu : 1,
            ownerId: idSender,
          );
        }
      }

      // Mark as read locally & on server immediately
      markAsRead(idSender: idReceiver, idReceiver: idSender);

      if (_isLoadingMessages) {
        _isLoadingMessages = false;
        notifyListeners();
      } else if (hasChanges || !silent) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error in fetchMessages: $e');
      if (_isLoadingMessages) {
        _isLoadingMessages = false;
        notifyListeners();
      }
    }
  }

  Future<bool> sendMessage({
    required int idSender,
    required int idReceiver,
    required String content,
    int type = 2,
    String? filePath,
    List<int>? fileBytes,
    String? fileName,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty && filePath == null && fileBytes == null) return false;
    _isSending = true;
    notifyListeners();

    // 1. Optimistic instant local insert for 0 latency
    final now = DateTime.now();
    final localMsg = ChatMessage(
      idSender: idSender,
      idReceiver: idReceiver,
      content: cleanContent,
      lu: 0,
      createdAt: now,
      fileUrl: fileName,
      localPath: filePath,
      localBytes: fileBytes,
    );
    _currentMessages.add(localMsg);
    _sessionActiveContactIds.add(idReceiver);
    _updateContactPreview(
      contactId: idReceiver,
      text: cleanContent.isNotEmpty ? cleanContent : '📷 Pièce jointe',
      dateIso: now.toIso8601String(),
      isMe: true,
      lu: 0,
      ownerId: idSender,
    );
    notifyListeners();

    try {
      dynamic payload;
      if (filePath != null || fileBytes != null) {
        MultipartFile multipartFile;
        if (filePath != null) {
          multipartFile = await MultipartFile.fromFile(
            filePath,
            filename: fileName ?? filePath.split(RegExp(r'[/\\]')).last,
          );
        } else {
          multipartFile = MultipartFile.fromBytes(
            fileBytes!,
            filename: fileName ?? 'attachment',
          );
        }

        payload = FormData.fromMap({
          'id_sender': idSender,
          'id_receiver': idReceiver,
          'type': type,
          if (cleanContent.isNotEmpty) 'content': cleanContent,
          'file': multipartFile,
        });
      } else {
        payload = {
          'id_sender': idSender,
          'id_receiver': idReceiver,
          'content': cleanContent,
          'type': type,
        };
      }

      final response = await _api.post('message/sendMessage', data: payload);

      _isSending = false;
      notifyListeners();

      // Silent background sync
      fetchMessages(idSender: idSender, idReceiver: idReceiver, type: type, silent: true);
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('Error in sendMessage: $e');
      _isSending = false;
      notifyListeners();
      return false;
    }
  }

  /// Sends a reaction event via `message/sendMessage` so the other user receives and displays the emoji reaction in real time.
  Future<bool> sendReaction({
    required int idSender,
    required int idReceiver,
    int? targetMessageId,
    required String emoji,
    required String targetSnippet,
    int type = 2,
  }) async {
    final safeSnippet = targetSnippet
        .replaceAll('\n', ' ')
        .replaceAll('|', ' ')
        .replaceAll(']]', '')
        .trim();
    final reactionPayloadContent = '[[REACT:${targetMessageId ?? 0}|$emoji|$safeSnippet]]';

    final now = DateTime.now();
    final localReactionMsg = ChatMessage(
      idSender: idSender,
      idReceiver: idReceiver,
      content: reactionPayloadContent,
      lu: 0,
      createdAt: now,
    );
    _currentMessages.add(localReactionMsg);
    _sessionActiveContactIds.add(idReceiver);
    if (emoji != 'NONE' && emoji.isNotEmpty) {
      _updateContactPreview(
        contactId: idReceiver,
        text: reactionPayloadContent,
        dateIso: now.toIso8601String(),
        isMe: true,
        lu: 0,
        ownerId: idSender,
      );
    }
    notifyListeners();

    try {
      final response = await _api.post('message/sendMessage', data: {
        'id_sender': idSender,
        'id_receiver': idReceiver,
        'content': reactionPayloadContent,
        'type': type,
      });
      fetchMessages(idSender: idSender, idReceiver: idReceiver, type: type, silent: true);
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('Error in sendReaction: $e');
      return false;
    }
  }

  bool _isLocallyMarkedRead(int contactId) {
    final until = _locallyMarkedReadUntil[contactId];
    if (until == null) return false;
    if (!DateTime.now().isBefore(until)) {
      _locallyMarkedReadUntil.remove(contactId);
      return false;
    }
    return true;
  }

  void _saveActiveUsersToDisk(int ownerId) {
    final activeToCache = _users
        .where((u) =>
            (u.lastMessageDate != null &&
                u.lastMessageDate!.isNotEmpty &&
                u.lastMessageDate != 'null') ||
            (u.lastMessage != null &&
                u.lastMessage!.isNotEmpty &&
                u.lastMessage != 'null') ||
            u.unreadCount > 0 ||
            (_unreadCounts[u.id] ?? 0) > 0)
        .take(250)
        .map((u) => u.toCacheMap())
        .toList(growable: false);
    unawaited(
      StorageService.saveCachedMessagerieUsers(activeToCache, ownerId),
    );
  }

  bool _clearUnreadForContactsLocally(
    Set<int> contactIds, {
    int? ownerId,
  }) {
    bool changed = false;
    bool usersChanged = false;
    bool previewsChanged = false;
    final effectiveOwner = ownerId ?? _activeOwnerUserId ?? StorageService.getUser()?.id;

    for (final cid in contactIds) {
      final removedCount = _unreadCounts.remove(cid) ?? 0;
      if (removedCount > 0) {
        changed = true;
        if (_aggregateUnreadCount > 0) {
          _aggregateUnreadCount = (_aggregateUnreadCount - removedCount).clamp(0, 999999);
        }
      }

      final prev = _conversationPreviews[cid];
      if (prev != null && prev['isMe'] != true && prev['lu'] != 1) {
        prev['lu'] = 1;
        previewsChanged = true;
        changed = true;
      }
    }

    if (contactIds.isNotEmpty) {
      for (int i = 0; i < _users.length; i++) {
        final u = _users[i];
        if (!contactIds.contains(u.id)) continue;
        final needsUnreadReset = u.unreadCount != 0;
        final needsLuUpdate = u.lastMessageSenderId == u.id && u.lastMessageLu == 0;
        if (needsUnreadReset || needsLuUpdate) {
          _users[i] = u.copyWith(
            unreadCount: 0,
            lastMessageLu: needsLuUpdate ? 1 : u.lastMessageLu,
          );
          usersChanged = true;
          changed = true;
        }
      }
    }

    if (previewsChanged && effectiveOwner != null) {
      unawaited(
        StorageService.saveConversationPreviews(_conversationPreviews, effectiveOwner),
      );
    }
    if (usersChanged && effectiveOwner != null) {
      _saveActiveUsersToDisk(effectiveOwner);
    }

    return changed;
  }

  Future<void> markAsRead({required int idSender, required int idReceiver}) async {
    try {
      _locallyMarkedReadUntil[idSender] = DateTime.now().add(const Duration(seconds: 6));
      final changed = _clearUnreadForContactsLocally({idSender}, ownerId: idReceiver);
      if (changed) {
        notifyListeners();
      }
      await _api.post('message/markAsRead', data: {
        'id_sender': idSender,
        'id_receiver': idReceiver,
      });
      _locallyMarkedReadUntil[idSender] = DateTime.now().add(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> markAllAsRead(int idReceiver) async {
    final senderIds = <int>{
      ..._unreadCounts.keys,
      ..._users.where((u) => u.unreadCount > 0).map((u) => u.id),
    };
    if (senderIds.isEmpty && _aggregateUnreadCount == 0) return;
    final guardUntil = DateTime.now().add(const Duration(seconds: 6));
    for (final sid in senderIds) {
      _locallyMarkedReadUntil[sid] = guardUntil;
    }
    _clearUnreadForContactsLocally(senderIds, ownerId: idReceiver);
    _aggregateUnreadCount = 0;
    notifyListeners();
    for (final sid in senderIds) {
      unawaited(
        _api.post('message/markAsRead', data: {
          'id_sender': sid,
          'id_receiver': idReceiver,
        }).catchError((_) => Response(requestOptions: RequestOptions())),
      );
    }
  }

  void clearCurrentChat() {
    _currentMessages = [];
    notifyListeners();
  }
}
