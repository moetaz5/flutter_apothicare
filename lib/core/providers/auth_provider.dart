import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';
import '../network/api_client.dart';
import '../services/call_service.dart';
import '../services/notification_service.dart';
import '../services/websocket_service.dart';
import '../storage/storage_service.dart';
import '../utils/app_toast.dart';
import 'actualite_provider.dart';
import 'admin_provider.dart';
import 'conge_provider.dart';
import 'garde_provider.dart';
import 'medicament_provider.dart';
import 'messagerie_provider.dart';
import 'patient_provider.dart';
import 'procedure_provider.dart';
import 'traitement_provider.dart';

class UserImageFileItem {
  final int imageId;
  final int fileId;
  final String filename;
  final String type;
  final String? titre;
  final String? description;

  const UserImageFileItem({
    required this.imageId,
    required this.fileId,
    required this.filename,
    required this.type,
    this.titre,
    this.description,
  });
}

class AuthProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  UserModel? _currentUser;
  bool _isLoading = false;
  String? _errorMessage;
  int _unreadNotifications = 0;
  int _unreadMessages = 0;
  Timer? _notificationPollingTimer;
  Map<String, List<UserImageFileItem>> _userImageItems = {
    'facade': [],
    'para': [],
    'injection': [],
  };

  List<UserImageFileItem> getUserImageItems(String category) =>
      List.unmodifiable(_userImageItems[category] ?? const []);

  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  int get unreadNotifications => _unreadNotifications;
  int get unreadMessages => _unreadMessages;
  int get totalUnreadAll => _unreadNotifications + _unreadMessages;
  bool get isAuthenticated => _currentUser != null && StorageService.getToken() != null;

  AuthProvider() {
    ApiClient.onSessionExpired = handleSessionExpiredLocally;
    _loadStoredUser();
  }

  void handleSessionExpiredLocally() {
    _stopNotificationPolling();
    _purgeAllAppMemoryCaches();
    _currentUser = null;
    _unreadNotifications = 0;
    _unreadMessages = 0;
    notifyListeners();
  }

  void _purgeAllAppMemoryCaches({int? newUserId}) {
    // 1. Clear HTTP response cache in ApiClient
    try {
      _api.clearCache();
    } catch (_) {}

    // 2. Clear pending chat notification routing
    try {
      NotificationService.pendingOpenChatUserId = null;
      NotificationService.activeOpenChatUserId = null;
    } catch (_) {}

    // 3. Clear Flutter in-memory image cache
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}

    // 4. Reset all ChangeNotifierProviders in the widget tree
    try {
      final ctx = AppToast.navigatorKey.currentContext;
      if (ctx != null) {
        try {
          final messagerie = ctx.read<MessagerieProvider>();
          if (newUserId != null) {
            messagerie.ensureActiveUser(newUserId);
          } else {
            messagerie.clearCache();
          }
        } catch (_) {}
        try {
          ctx.read<PatientProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<TraitementProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<GardeProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<ActualiteProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<CongeProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<MedicamentProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<ProcedureProvider>().clearCache();
        } catch (_) {}
        try {
          ctx.read<AdminProvider>().clearCache();
        } catch (_) {}
      }
    } catch (_) {}
  }

  void _loadStoredUser() {
    _currentUser = StorageService.getUser();
    if (_currentUser != null &&
        StorageService.getToken() != null &&
        StorageService.getToken()!.isNotEmpty) {
      _startNotificationPolling();
    }
    notifyListeners();
  }

  /// Ensures token + user are reloaded from StorageService if cold boot was slow.
  Future<void> ensureSessionHydrated() async {
    if (_currentUser == null || StorageService.getToken() == null) {
      try {
        await StorageService.init().timeout(const Duration(seconds: 4));
      } catch (_) {}
      final storedUser = StorageService.getUser();
      final token = StorageService.getToken();
      if (storedUser != null && token != null && token.isNotEmpty) {
        _currentUser = storedUser;
        _startNotificationPolling();
        notifyListeners();
      }
    }
  }

  void _startNotificationPolling() {
    _notificationPollingTimer?.cancel();
    fetchUnreadNotifications();
    NotificationService.requestPermissions();
    NotificationService.syncFcmToken(_api);

    // Instant real-time WebSocket connection
    WebSocketService().connect();
    WebSocketService().addListener(_onWebSocketMessage);
    CallService.instance.onLogin();

    // Fast polling fallback every 3 seconds for instant notifications
    _notificationPollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (isAuthenticated) {
        fetchUnreadNotifications();
      }
    });
  }

  void _onWebSocketMessage(Map<String, dynamic> data) {
    final action = data['action']?.toString();
    if (action == 'call_signal' || action == 'pong' || action == 'auth_ok') {
      return;
    }
    if (isAuthenticated) {
      debugPrint('[AuthProvider] Real-time message detected via WebSocket -> Fetching notifications instantly');
      fetchUnreadNotifications();
    }
  }

  void _stopNotificationPolling() {
    _notificationPollingTimer?.cancel();
    _notificationPollingTimer = null;
    _unreadMessages = 0;
    WebSocketService().removeListener(_onWebSocketMessage);
    WebSocketService().disconnect();
  }

  bool _isFetchingNotifications = false;
  bool _isFetchingProfile = false;

  // Login
  Future<bool> login({required String login, required String password}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.post(
        'user/login',
        data: {
          'login': login.trim(),
          'password': password.trim(),
        },
        timeout: const Duration(seconds: 8),
      );

      Map<String, dynamic>? dataMap;
      if (response.data is Map<String, dynamic>) {
        dataMap = response.data as Map<String, dynamic>;
      } else if (response.data is Map) {
        dataMap = Map<String, dynamic>.from(response.data as Map);
      } else if (response.data is String) {
        try {
          final decoded = jsonDecode(response.data as String);
          if (decoded is Map) {
            dataMap = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }

      final statusCode = response.statusCode ?? 200;
      final hasToken = dataMap != null && dataMap['token'] != null;

      if ((statusCode == 200 || statusCode == 201) && hasToken) {
        final token = dataMap['token'].toString();
        final rawData = dataMap['data'] is Map ? Map<String, dynamic>.from(dataMap['data'] as Map) : <String, dynamic>{};
        
        final user = UserModel.fromJson({
          ...rawData,
          'nb_point': dataMap['nb_point'],
        });

        // Verify if user has an authorized role (Admin, Pharmacien, Patient, etc.)
        final int roleId = user.idRole ?? 0;
        final bool isAuthorizedRole = roleId == 1 || roleId == 2 || roleId == 3 || roleId == 4 || roleId == 7 || roleId == 8;
        if (!isAuthorizedRole) {
          await StorageService.clearAll();
          _currentUser = null;
          _errorMessage = "Vous n'avez pas l'accès pour utiliser cette application.";
          _isLoading = false;
          notifyListeners();
          return false;
        }

        await StorageService.saveToken(token);
        await StorageService.saveUser(user);

        // Purge any previous account's in-memory caches and bind to the new user
        _purgeAllAppMemoryCaches(newUserId: user.id);

        _currentUser = user;
        _isLoading = false;
        _startNotificationPolling();
        notifyListeners();

        // Background update for fresh profile details & unread badge (non-blocking)
        Future.microtask(() {
          fetchCurrentUserProfile();
          fetchUnreadNotifications();
        });

        return true;
      } else {
        final msg = dataMap?['message']?.toString() ??
            (statusCode == 401 ? 'Vérifier votre Login et Mot de passe !' : 'Login ou mot de passe incorrect.');
        _errorMessage = msg;
        _isLoading = false;
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = 'Erreur de connexion au serveur. Vérifiez vos identifiants ou votre connexion.';
      _isLoading = false;
      notifyListeners();
      return false;
    } finally {
      if (_isLoading) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  // Google Login (Identique React googleLoginFetch: POST user/googleLogin avec { email, idToken, accessToken })
  Future<bool> loginWithGoogle({
    required String email,
    String? idToken,
    String? accessToken,
  }) async {
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.post(
        'user/googleLogin',
        data: {
          'email': email.trim(),
          'idToken': idToken,
          'accessToken': accessToken,
        },
        timeout: const Duration(seconds: 12),
      );

      Map<String, dynamic>? dataMap;
      if (response.data is Map<String, dynamic>) {
        dataMap = response.data as Map<String, dynamic>;
      } else if (response.data is Map) {
        dataMap = Map<String, dynamic>.from(response.data as Map);
      } else if (response.data is String) {
        try {
          final decoded = jsonDecode(response.data as String);
          if (decoded is Map) {
            dataMap = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }

      final statusCode = response.statusCode ?? 200;
      final hasToken = dataMap != null && dataMap['token'] != null;

      if ((statusCode == 200 || statusCode == 201) && hasToken) {
        final token = dataMap['token'].toString();
        final rawData = dataMap['data'] is Map
            ? Map<String, dynamic>.from(dataMap['data'] as Map)
            : <String, dynamic>{};

        final user = UserModel.fromJson({
          ...rawData,
          'nb_point': dataMap['nb_point'],
        });

        final int roleId = user.idRole ?? 0;
        final bool isAuthorizedRole = roleId == 1 ||
            roleId == 2 ||
            roleId == 3 ||
            roleId == 4 ||
            roleId == 7 ||
            roleId == 8;
        if (!isAuthorizedRole) {
          await StorageService.clearAll();
          _currentUser = null;
          _errorMessage =
              "Vous n'avez pas l'accès pour utiliser cette application.";
          notifyListeners();
          return false;
        }

        await StorageService.saveToken(token);
        await StorageService.saveUser(user);

        _purgeAllAppMemoryCaches(newUserId: user.id);

        _currentUser = user;
        _startNotificationPolling();
        notifyListeners();

        Future.microtask(() {
          fetchCurrentUserProfile();
          fetchUnreadNotifications();
        });

        return true;
      } else {
        _errorMessage = dataMap?['message']?.toString() ??
            "Aucun compte ApothiCare n'est associé à ce compte Google.";
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = 'Erreur lors de la connexion avec Google.';
      notifyListeners();
      return false;
    }
  }

  // Apple / iCloud Login (Identique React appleLoginFetch: POST user/appleLogin avec { email, idToken })
  Future<bool> loginWithApple({
    required String email,
    String? idToken,
  }) async {
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.post(
        'user/appleLogin',
        data: {
          'email': email.trim(),
          'idToken': idToken,
        },
        timeout: const Duration(seconds: 12),
      );

      Map<String, dynamic>? dataMap;
      if (response.data is Map<String, dynamic>) {
        dataMap = response.data as Map<String, dynamic>;
      } else if (response.data is Map) {
        dataMap = Map<String, dynamic>.from(response.data as Map);
      } else if (response.data is String) {
        try {
          final decoded = jsonDecode(response.data as String);
          if (decoded is Map) {
            dataMap = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }

      final statusCode = response.statusCode ?? 200;
      final hasToken = dataMap != null && dataMap['token'] != null;

      if ((statusCode == 200 || statusCode == 201) && hasToken) {
        final token = dataMap['token'].toString();
        final rawData = dataMap['data'] is Map
            ? Map<String, dynamic>.from(dataMap['data'] as Map)
            : <String, dynamic>{};

        final user = UserModel.fromJson({
          ...rawData,
          'nb_point': dataMap['nb_point'],
        });

        final int roleId = user.idRole ?? 0;
        final bool isAuthorizedRole = roleId == 1 ||
            roleId == 2 ||
            roleId == 3 ||
            roleId == 4 ||
            roleId == 7 ||
            roleId == 8;
        if (!isAuthorizedRole) {
          await StorageService.clearAll();
          _currentUser = null;
          _errorMessage =
              "Vous n'avez pas l'accès pour utiliser cette application.";
          notifyListeners();
          return false;
        }

        await StorageService.saveToken(token);
        await StorageService.saveUser(user);

        _purgeAllAppMemoryCaches(newUserId: user.id);

        _currentUser = user;
        _startNotificationPolling();
        notifyListeners();

        Future.microtask(() {
          fetchCurrentUserProfile();
          fetchUnreadNotifications();
        });

        return true;
      } else {
        _errorMessage = dataMap?['message']?.toString() ??
            "Aucun compte ApothiCare n'est associé à ce compte iCloud.";
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = 'Erreur lors de la connexion avec iCloud.';
      notifyListeners();
      return false;
    }
  }

  // Register
  Future<bool> register(Map<String, dynamic> registrationData) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.post('user/addInscription', data: registrationData);
      _isLoading = false;

      // Check response body for backend specific messages / errors
      if (response.data is Map) {
        final data = response.data as Map<String, dynamic>;
        
        // If backend returned message
        if (data.containsKey('message') && data['message'] != null && data['message'].toString().trim().isNotEmpty) {
          final msg = data['message'].toString().trim();
          if (msg.toLowerCase().contains('succ') || msg.toLowerCase().contains('réussi')) {
            notifyListeners();
            return true;
          } else {
            _errorMessage = msg;
            notifyListeners();
            return false;
          }
        }

        // If backend returned error
        if (data.containsKey('error') && data['error'] != null && data['error'].toString().trim().isNotEmpty) {
          _errorMessage = data['error'].toString().trim();
          notifyListeners();
          return false;
        }

        if (data.containsKey('msg') && data['msg'] != null && data['msg'].toString().trim().isNotEmpty) {
          final msg = data['msg'].toString().trim();
          if (!msg.toLowerCase().contains('succ') && !msg.toLowerCase().contains('réussi')) {
            _errorMessage = msg;
            notifyListeners();
            return false;
          }
        }
      } else if (response.data is String) {
        final str = (response.data as String).trim();
        if (str.startsWith('{') && str.endsWith('}')) {
          try {
            final parsed = jsonDecode(str);
            if (parsed is Map) {
              if (parsed['message'] != null) {
                final msg = parsed['message'].toString().trim();
                if (!msg.toLowerCase().contains('succ') && !msg.toLowerCase().contains('réussi')) {
                  _errorMessage = msg;
                  notifyListeners();
                  return false;
                }
              }
              if (parsed['error'] != null) {
                _errorMessage = parsed['error'].toString().trim();
                notifyListeners();
                return false;
              }
            }
          } catch (_) {}
        }
      }

      // Check HTTP status code
      if (response.statusCode != null && response.statusCode! >= 400) {
        if (response.statusCode == 409) {
          _errorMessage = "Ce compte ou cette adresse e-mail existe déjà.";
        } else if (response.statusCode == 400) {
          _errorMessage = "Données d'inscription invalides ou incomplètes.";
        } else if (response.statusCode == 401 || response.statusCode == 403) {
          _errorMessage = "Action non autorisée.";
        } else if (response.statusCode == 404) {
          _errorMessage = "Service d'inscription introuvable sur le serveur (404).";
        } else if (response.statusCode! >= 500) {
          _errorMessage = "Erreur interne du serveur (${response.statusCode}). Veuillez réessayer plus tard.";
        } else {
          _errorMessage = "Erreur HTTP ${response.statusCode} lors de l'inscription.";
        }
        notifyListeners();
        return false;
      }

      notifyListeners();
      return true;
    } on DioException catch (e) {
      _isLoading = false;
      if (e.response != null) {
        final resData = e.response?.data;
        if (resData is Map && resData['message'] != null) {
          final rawMsg = resData['message'].toString().trim();
          if (rawMsg.toLowerCase().contains('identifiant') && rawMsg.toLowerCase().contains('déjà')) {
            _errorMessage = "Cet identifiant (Date de naissance + 3 chiffres CIN) est déjà associé à un compte. Veuillez modifier la date de naissance ou les 3 chiffres CIN.";
          } else {
            _errorMessage = rawMsg;
          }
        } else if (resData is Map && resData['error'] != null) {
          final rawErr = resData['error'].toString().trim();
          if (rawErr.toLowerCase().contains('identifiant') && rawErr.toLowerCase().contains('déjà')) {
            _errorMessage = "Cet identifiant (Date de naissance + 3 chiffres CIN) est déjà associé à un compte. Veuillez modifier la date de naissance ou les 3 chiffres CIN.";
          } else {
            _errorMessage = rawErr;
          }
        } else if (e.response?.statusCode == 409) {
          _errorMessage = "Ce compte ou cet e-mail est déjà enregistré.";
        } else if (e.response?.statusCode == 400) {
          _errorMessage = "Informations invalides ou incomplètes.";
        } else if (e.response?.statusCode != null && e.response!.statusCode! >= 500) {
          _errorMessage = "Erreur du serveur (${e.response?.statusCode}). Veuillez réessayer plus tard.";
        } else {
          _errorMessage = "Erreur serveur : ${e.response?.statusCode ?? 'Inconnue'}.";
        }
      } else if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        _errorMessage = "Délai d'attente dépassé. Vérifiez votre connexion internet.";
      } else if (e.type == DioExceptionType.connectionError) {
        _errorMessage = "Impossible de contacter le serveur. Vérifiez votre connexion internet.";
      } else {
        _errorMessage = "Erreur de connexion : ${e.message ?? 'Connexion interrompue.'}";
      }
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = "Erreur : $e";
      notifyListeners();
      return false;
    }
  }

  // Reset Password (send reset email)
  Future<bool> sendResetPasswordEmail(String email) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.post('sendMail/sendEmail', data: {
        'email': email,
        // 'url': 'https://www.apothicare.tn/',
        'url': AppConstants.frontBaseUrl,
      });
      _isLoading = false;
      notifyListeners();

      if (response.statusCode == 200 && (response.data == true || response.data.toString().contains('true'))) {
        return true;
      } else {
        _errorMessage = 'Vérifiez votre adresse e-mail.';
        return false;
      }
    } catch (e) {
      _errorMessage = 'Impossible d\'envoyer le lien de réinitialisation.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // Fetch Notification Count & Unread Messages
  Future<void> fetchUnreadNotifications() async {
    if (_currentUser?.id == null || _isFetchingNotifications) return;
    _isFetchingNotifications = true;
    try {
      // 1. Check Actualités count for badge
      try {
        final response = await _api.post(
          'apinotif/getNotifActualites',
          data: {'id_user': _currentUser!.id},
          timeout: const Duration(seconds: 3),
        );
        if (response.statusCode != null &&
            response.statusCode! >= 200 &&
            response.statusCode! < 300 &&
            response.data is Map &&
            response.data['nbRestant'] != null) {
          final newCount = int.tryParse(response.data['nbRestant'].toString()) ?? 0;
          if (_unreadNotifications != newCount) {
            _unreadNotifications = newCount;
            notifyListeners();
          }
        }
      } catch (_) {}

      // 2. Check Unread Messages count for badge using the same verified endpoint logic
      try {
        final userId = _currentUser?.id;
        if (userId != null) {
          final snapshot = await MessagerieProvider.fetchUnreadCountsSnapshot(
            _api,
            idReceiver: userId,
            type: 2,
            timeout: const Duration(seconds: 4),
          );
          if (snapshot != null && _currentUser?.id == userId) {
            if (_unreadMessages != snapshot.total) {
              _unreadMessages = snapshot.total;
              notifyListeners();
            }
          }
        }
      } catch (_) {}
    } catch (e) {
      // Silently catch error
    } finally {
      _isFetchingNotifications = false;
    }
  }

  // Fetch Current User Profile
  Future<UserModel?> fetchCurrentUserProfile() async {
    if (_currentUser?.id == null || _isFetchingProfile) return _currentUser;
    _isFetchingProfile = true;
    try {
      var updatedUser = _currentUser!;

      try {
        final response = await _api.post(
          'user/getUser',
          data: {'id': _currentUser!.id},
          options: Options(headers: {'id': _currentUser!.id.toString()}),
        );
        if (response.data is Map) {
          final raw = response.data as Map<String, dynamic>;
          updatedUser = UserModel.fromJson({
            ...updatedUser.toJson(),
            ...raw,
          });
        }
      } catch (_) {}

      // Also check user/getInfo for photo_profil, fonction, and cv_jeune
      try {
        final infoRes = await _api.post(
          'user/getInfo',
          data: {'id_user': _currentUser!.id},
          options: Options(headers: {'id': _currentUser!.id.toString()}),
        );
        if (infoRes.data is Map) {
          final resMap = infoRes.data as Map<String, dynamic>;
          final innerResult = resMap['result'] ?? resMap;
          if (innerResult is Map) {
            final pPhoto = innerResult['photo_profil'] ?? innerResult['photo'];
            final pFonction = innerResult['fonction']?.toString();
            final pCv = (innerResult['cv_jeune'] ?? innerResult['cv'])?.toString();

            updatedUser = updatedUser.copyWith(
              photo: (pPhoto != null && pPhoto.toString().trim().isNotEmpty) ? pPhoto.toString().trim() : updatedUser.photo,
              fonction: (pFonction != null && pFonction.isNotEmpty) ? pFonction : updatedUser.fonction,
              cvJeune: (pCv != null && pCv.isNotEmpty) ? pCv : updatedUser.cvJeune,
            );
          }
        }
      } catch (_) {}

      _currentUser = updatedUser;
      await StorageService.saveUser(updatedUser);
      notifyListeners();
      return updatedUser;
    } catch (_) {} finally {
      _isFetchingProfile = false;
    }
    return _currentUser;
  }

  // Update Profile
  Future<bool> updateProfile({
    required String nom,
    required String login,
    String? tel,
    String? password,
    String? photoProfil,
    String? fonction,
    String? cvJeune,
    int? idGouvernorat,
    String? gouvernoratNom,
    String? dateNaissance,
    String? cin,
    String? identifiant,
    String? adresse,
    String? allergie,
    String? delegation,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final userId = _currentUser?.id;
      final payload = <String, dynamic>{
        if (userId != null) 'id': userId,
        if (userId != null) 'id_user': userId,
        'nom': nom.trim(),
        'login': login.trim(),
        'email': login.trim(),
        'tel': (tel != null && !tel.contains('@')) ? tel.trim() : (tel?.trim() ?? ''),
        'password': (password != null && password.trim().isNotEmpty) ? password.trim() : '',
        if (photoProfil != null) 'photo_profil': photoProfil,
        'fonction': fonction ?? '',
        if (cvJeune != null) 'cv_jeune': cvJeune,
        if (idGouvernorat != null) 'id_gouvernorat': idGouvernorat,
        if (dateNaissance != null) 'date_naissance': dateNaissance,
        if (dateNaissance != null) 'dateNaissance': dateNaissance,
        if (cin != null) 'cin': cin,
        if (identifiant != null) 'identifiant': identifiant,
        if (adresse != null) 'adresse': adresse,
        if (allergie != null) 'allergie': allergie,
        if (delegation != null) 'delegation': delegation,
      };

      Response? response;
      try {
        response = await _api.post(
          'user/updateProfile',
          data: payload,
          options: Options(
            headers: {
              if (userId != null) 'id': userId.toString(),
            },
          ),
        );
      } catch (postErr) {
        // Fallback to PUT user/UpdateUser if POST user/updateProfile fails
        try {
          response = await _api.put(
            'user/UpdateUser',
            data: payload,
            options: Options(
              headers: {
                if (userId != null) 'id': userId.toString(),
              },
            ),
          );
        } catch (_) {
          rethrow;
        }
      }

      final data = response.data;
      bool isSuccess = false;

      if (response.statusCode == 200 || response.statusCode == 201) {
        if (data == true || data == 1 || data == '1' || data == 'true') {
          isSuccess = true;
        } else if (data is Map) {
          if (data['success'] == false) {
            _errorMessage = data['message']?.toString() ?? 'Erreur lors de la mise à jour';
            _isLoading = false;
            notifyListeners();
            return false;
          } else {
            isSuccess = true;
          }
        } else {
          isSuccess = true;
        }
      }

      if (isSuccess) {
        if (_currentUser != null) {
          final updated = _currentUser!.copyWith(
            nom: nom.trim(),
            login: login.trim(),
            tel: tel?.trim() ?? _currentUser!.tel,
            photo: photoProfil ?? _currentUser!.photo,
            fonction: (fonction != null && fonction.trim().isNotEmpty) ? fonction.trim() : _currentUser!.fonction,
            cvJeune: (cvJeune != null && cvJeune.trim().isNotEmpty) ? cvJeune.trim() : _currentUser!.cvJeune,
            idGouvernorat: idGouvernorat ?? _currentUser!.idGouvernorat,
            gouvernoratNom: gouvernoratNom ?? _currentUser!.gouvernoratNom,
            dateNaissance: dateNaissance ?? _currentUser!.dateNaissance,
            cin: cin ?? _currentUser!.cin,
            identifiant: identifiant ?? _currentUser!.identifiant,
            adresse: adresse ?? _currentUser!.adresse,
            allergie: allergie ?? _currentUser!.allergie,
            delegation: delegation ?? _currentUser!.delegation,
          );
          _currentUser = updated;
          await StorageService.saveUser(updated);
        }
        await fetchCurrentUserProfile();
        _isLoading = false;
        notifyListeners();
        return true;
      } else {
        _errorMessage = 'Erreur lors de la mise à jour du profil';
        _isLoading = false;
        notifyListeners();
        return false;
      }
    } on DioException catch (e) {
      if (e.response?.data is Map && e.response?.data['message'] != null) {
        _errorMessage = e.response!.data['message'].toString();
      } else if (e.response?.data is String && (e.response!.data as String).isNotEmpty) {
        _errorMessage = e.response!.data.toString();
      } else {
        _errorMessage = 'Erreur serveur lors de la mise à jour du profil';
      }
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Erreur serveur lors de la mise à jour du profil';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // Delete / Deactivate User Account (Identique React: POST user/etatUpdated & DELETE user/deleteUser avec { id, etat: 0 })
  Future<bool> deleteAccount() async {
    final userId = _currentUser?.id;
    if (userId == null) return false;
    _errorMessage = null;

    bool isOkResponse(Response? res) {
      if (res == null) return false;
      if (res.statusCode != 200 && res.statusCode != 201) return false;
      final d = res.data;
      if (d == false || d == 'false') return false;
      if (d is Map && (d['success'] == false || d['error'] == true)) return false;
      return true;
    }

    bool succeeded = false;

    // 1. Endpoint React ProfilePharmacien.jsx & userController.js (/user/etatUpdated)
    try {
      final resEtat = await _api.post(
        'user/etatUpdated',
        data: {'id': userId, 'etat': 0},
      );
      if (isOkResponse(resEtat)) {
        succeeded = true;
      }
    } catch (e) {
      debugPrint('deleteAccount etatUpdated error: $e');
    }

    // 2. Endpoint React Profile.jsx & usersReduce.js (DELETE /user/deleteUser avec body { id, etat: 0 })
    if (!succeeded) {
      try {
        final resDel = await _api.delete(
          'user/deleteUser',
          data: {'id': userId, 'etat': 0},
        );
        if (isOkResponse(resDel)) {
          succeeded = true;
        }
      } catch (e) {
        debugPrint('deleteAccount deleteUser body error: $e');
      }
    }

    // 3. Fallback Admin endpoint (DELETE /user/deleteUser/:id)
    if (!succeeded) {
      try {
        final resAdminDel = await _api.delete('user/deleteUser/$userId');
        if (isOkResponse(resAdminDel)) {
          succeeded = true;
        }
      } catch (e) {
        debugPrint('deleteAccount deleteUser/:id error: $e');
      }
    }

    if (succeeded) {
      await logout();
      return true;
    }

    _errorMessage = 'Impossible de supprimer votre compte.';
    notifyListeners();
    return false;
  }

  // Fetch User Images (Facade, Para, Injection)
  Future<Map<String, List<String>>> fetchUserImages(int? userId) async {
    final targetId = userId ?? _currentUser?.id;
    final result = <String, List<String>>{
      'facade': [],
      'para': [],
      'injection': [],
    };
    final itemsResult = <String, List<UserImageFileItem>>{
      'facade': [],
      'para': [],
      'injection': [],
    };
    if (targetId == null) return result;
    try {
      final response = await _api.post(
        'image/allImages',
        data: {'id': targetId},
        options: Options(headers: {'id': targetId.toString()}),
      );
      if (response.data is List) {
        for (final item in response.data as List) {
          if (item is Map) {
            final imageId = int.tryParse(item['id']?.toString() ?? '') ?? 0;
            final type = item['type']?.toString() ?? '';
            final titre = item['titre']?.toString();
            final description = item['description']?.toString();
            final typeLower = type.toLowerCase();
            final String? category =
                (typeLower.contains('façade') || typeLower.contains('facade'))
                    ? 'facade'
                    : typeLower.contains('para')
                        ? 'para'
                        : typeLower.contains('injection')
                            ? 'injection'
                            : null;
            if (category == null) continue;

            final files = item['files'];
            if (files is List) {
              for (final f in files) {
                if (f is! Map) continue;
                final fn = f['filename']?.toString();
                if (fn != null && fn.isNotEmpty) {
                  final fileId = int.tryParse(f['id']?.toString() ?? '') ?? 0;
                  result[category]!.add(fn);
                  itemsResult[category]!.add(
                    UserImageFileItem(
                      imageId: imageId,
                      fileId: fileId,
                      filename: fn,
                      type: type,
                      titre: titre,
                      description: description,
                    ),
                  );
                }
              }
            }
          }
        }
        _userImageItems = itemsResult;
      }
    } catch (_) {}
    return result;
  }

  // Delete a single user image file (or the entire image group if it was the last file)
  Future<bool> deleteUserImageFile(UserImageFileItem target) async {
    if (target.imageId <= 0) return false;
    final userId = _currentUser?.id;
    _isLoading = true;
    notifyListeners();

    bool success = false;
    try {
      final siblingFileIds = _userImageItems.values
          .expand((list) => list)
          .where((item) =>
              item.imageId == target.imageId &&
              item.fileId != target.fileId &&
              item.fileId > 0)
          .map((item) => item.fileId.toString())
          .toList();

      if (siblingFileIds.isEmpty) {
        final response = await _api.delete('image/deleteImage/${target.imageId}');
        if (response.statusCode == 200 || response.statusCode == 201) {
          success = true;
        }
      } else {
        final formData = FormData.fromMap({
          'id': target.imageId,
          'titre': target.titre ?? target.type,
          'description': target.description ?? '',
        });
        for (final keepId in siblingFileIds) {
          formData.fields.add(MapEntry('existingImages', keepId));
        }
        final response = await _api.post('image/addImage', data: formData);
        if (response.statusCode == 200 || response.statusCode == 201) {
          success = true;
        }
      }

      if (success && userId != null) {
        await fetchUserImages(userId);
      }
    } catch (e) {
      debugPrint('deleteUserImageFile error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    return success;
  }

  // Upload User Image (Facade, Para, Injection)
  Future<bool> uploadUserImage({
    required String filePath,
    required String type,
    String? titre,
    String? description,
    int? serviceId,
  }) async {
    return uploadUserImages(
      filePaths: [filePath],
      type: type,
      titre: titre,
      description: description,
      serviceId: serviceId,
    );
  }

  Future<FormData> _buildImageFormData({
    required int userId,
    required String type,
    required List<String> filePaths,
    String? titre,
    String? description,
    int? serviceId,
  }) async {
    final multipartFiles = <MultipartFile>[];
    for (final path in filePaths) {
      final fileName = path.split('/').last.split(r'\').last;
      multipartFiles.add(
        await MultipartFile.fromFile(path, filename: fileName),
      );
    }
    return FormData.fromMap({
      'id': 0,
      'id_user': userId,
      'type': type,
      'titre': titre ?? type,
      'description': description ?? 'Ajoutée depuis le profil mobile',
      if (serviceId != null) 'serviceId': serviceId,
      'images': multipartFiles.length == 1 ? multipartFiles.first : multipartFiles,
    });
  }

  // Upload one or multiple User Images (Facade, Para, Injection)
  Future<bool> uploadUserImages({
    required List<String> filePaths,
    required String type,
    String? titre,
    String? description,
    int? serviceId,
  }) async {
    if (filePaths.isEmpty) return false;
    final userId = _currentUser?.id;
    if (userId == null) return false;
    _isLoading = true;
    notifyListeners();

    bool batchSuccess = false;
    try {
      final formData = await _buildImageFormData(
        userId: userId,
        type: type,
        filePaths: filePaths,
        titre: titre,
        description: description,
        serviceId: serviceId,
      );
      final response = await _api.post('image/addImage', data: formData);
      if (response.statusCode == 200 || response.statusCode == 201) {
        batchSuccess = true;
      }
    } catch (e) {
      debugPrint('uploadUserImages error: $e');
    }

    // Fallback séquentiel si le serveur n'accepte qu'un seul fichier par requête
    if (!batchSuccess && filePaths.length > 1) {
      try {
        bool anySuccess = false;
        for (final path in filePaths) {
          final singleForm = await _buildImageFormData(
            userId: userId,
            type: type,
            filePaths: [path],
            titre: titre,
            description: description,
            serviceId: serviceId,
          );
          final response = await _api.post('image/addImage', data: singleForm);
          if (response.statusCode == 200 || response.statusCode == 201) {
            anySuccess = true;
          }
        }
        batchSuccess = anySuccess;
      } catch (e) {
        debugPrint('uploadUserImages sequential fallback error: $e');
      }
    }

    if (batchSuccess) {
      await fetchUserImages(userId);
    }
    _isLoading = false;
    notifyListeners();
    return batchSuccess;
  }

  // Update Full Pharmacien Profile
  Future<bool> updatePharmacienDetails({
    required String nom,
    String? nomAr,
    String? numCnopt,
    String? login,
    String? tel,
    String? tel2,
    String? adresse,
    String? adresseAr,
    String? delegation,
    int? idGouvernorat,
    int? idGarde,
    double? lat,
    double? lng,
    String? password,
    List<int>? serviceIds,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final userId = _currentUser?.id;
      final payload = <String, dynamic>{
        if (userId != null) 'id': userId,
        'nom': nom.trim(),
        'nom_ar': (nomAr != null && nomAr.trim().isNotEmpty) ? nomAr.trim() : '',
        'tva': (numCnopt != null && numCnopt.trim().isNotEmpty) ? numCnopt.trim() : '',
        'num_cnopt': (numCnopt != null && numCnopt.trim().isNotEmpty) ? numCnopt.trim() : '',
        'login': (login != null && login.trim().isNotEmpty) ? login.trim() : (_currentUser?.login ?? ''),
        'email': (login != null && login.trim().isNotEmpty) ? login.trim() : (_currentUser?.email ?? ''),
        'tel': (tel != null && tel.trim().isNotEmpty) ? tel.trim() : '',
        'tel2': (tel2 != null && tel2.trim().isNotEmpty) ? tel2.trim() : '',
        'adresse': (adresse != null && adresse.trim().isNotEmpty) ? adresse.trim() : '',
        'adresse_ar': (adresseAr != null && adresseAr.trim().isNotEmpty) ? adresseAr.trim() : '',
        'delegation': (delegation != null && delegation.trim().isNotEmpty) ? delegation.trim() : '',
        if (idGouvernorat != null) 'id_gouvernorat': idGouvernorat,
        if (idGarde != null) 'id_garde': idGarde,
        if (idGarde != null) 'id_zonegarde': idGarde,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (password != null && password.trim().isNotEmpty) 'password': password.trim(),
        if (serviceIds != null) 'services': serviceIds,
      };

      try {
        await _api.put(
          'user/UpdateUser',
          data: payload,
          options: Options(headers: {if (userId != null) 'id': userId.toString()}),
        );
      } catch (_) {
        try {
          await _api.post(
            'user/updateProfile',
            data: payload,
            options: Options(headers: {if (userId != null) 'id': userId.toString()}),
          );
        } catch (_) {}
      }

      // Update local storage and current user immediately
      if (_currentUser != null) {
        final updated = UserModel(
          id: _currentUser!.id,
          nom: nom.trim(),
          nomAr: nomAr?.trim() ?? _currentUser!.nomAr,
          idRole: _currentUser!.idRole,
          login: (login != null && login.trim().isNotEmpty) ? login.trim() : _currentUser!.login,
          tel: tel?.trim() ?? _currentUser!.tel,
          tel2: tel2?.trim() ?? _currentUser!.tel2,
          idGarde: idGarde ?? _currentUser!.idGarde,
          idGouvernorat: idGouvernorat ?? _currentUser!.idGouvernorat,
          identifiant: _currentUser!.identifiant,
          nbPoint: _currentUser!.nbPoint,
          numCnopt: numCnopt?.trim() ?? _currentUser!.numCnopt,
          codeClient: _currentUser!.codeClient,
          typeIndus: _currentUser!.typeIndus,
          type: _currentUser!.type,
          heureRamadan: _currentUser!.heureRamadan,
          adresse: adresse?.trim() ?? _currentUser!.adresse,
          adresseAr: adresseAr?.trim() ?? _currentUser!.adresseAr,
          delegation: delegation?.trim() ?? _currentUser!.delegation,
          gouvernoratNom: _currentUser!.gouvernoratNom,
          zoneGardeNom: _currentUser!.zoneGardeNom,
          lat: lat ?? _currentUser!.lat,
          lng: lng ?? _currentUser!.lng,
          photo: _currentUser!.photo,
          services: _currentUser!.services,
        );
        _currentUser = updated;
        await StorageService.saveUser(updated);
      }

      _api.clearCache('user');
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Erreur lors de la mise à jour des informations.';
      _isLoading = false;
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Fetch Gouvernorats
  Future<List<Map<String, dynamic>>> fetchGouvernorats() async {
    try {
      final response = await _api.post('user/allGouvernorat');
      if (response.data is List) {
        return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } catch (_) {}
    return [];
  }

  // Fetch Delegations
  Future<List<Map<String, dynamic>>> fetchDelegations() async {
    try {
      final response = await _api.post('user/allDelegations');
      if (response.data is List) {
        return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } catch (_) {}
    return [];
  }

  // Fetch Active Zones de Garde
  Future<List<Map<String, dynamic>>> fetchActiveZones() async {
    try {
      final response = await _api.post('zone/fetchActiveZone');
      if (response.data is List) {
        return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } catch (_) {
      try {
        final response = await _api.post('zone/allZone');
        if (response.data is List) {
          return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        }
      } catch (_) {}
    }
    return [];
  }

  // Fetch Active Services
  Future<List<Map<String, dynamic>>> fetchActiveServices() async {
    try {
      final response = await _api.post('service/allActiveService');
      if (response.data is List) {
        return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } catch (_) {
      try {
        final response = await _api.post('service/allServices');
        if (response.data is List) {
          return (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        }
      } catch (_) {}
    }
    return [];
  }

  // Logout
  Future<void> logout() async {
    final previousToken = StorageService.getToken();
    _stopNotificationPolling();

    // 1. Disconnect WebSocket cleanly
    try {
      WebSocketService().disconnect();
    } catch (_) {}

    // 2. Purge all in-memory caches across all providers, API client, and image cache immediately
    _purgeAllAppMemoryCaches();

    // 3. Clear AuthProvider state and persistent storage immediately
    _currentUser = null;
    _unreadNotifications = 0;
    _unreadMessages = 0;
    notifyListeners();

    final clearStorageFuture = StorageService.clearAll();

    // 4. Detach push notification token and notify backend in background with captured token
    unawaited(() async {
      try {
        await NotificationService.onLogout(
          _api,
          authToken: previousToken,
        ).timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('[Logout Background] NotificationService.onLogout error: $e');
      }
      try {
        await _api
            .post(
              'user/logout',
              options: (previousToken != null && previousToken.isNotEmpty)
                  ? Options(headers: {'x-access-token': previousToken})
                  : null,
            )
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[Logout Background] user/logout error: $e');
      }
    }());

    await clearStorageFuture;
  }
}
