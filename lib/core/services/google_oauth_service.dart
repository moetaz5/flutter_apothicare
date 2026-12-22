import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter/services.dart';
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import '../storage/storage_service.dart';

class GoogleOAuthResult {
  final String email;
  final String fullName;
  final String? accessToken;
  final String? idToken;
  final String? photoUrl;
  final String? userIdentifier;
  final String? errorMessage;

  const GoogleOAuthResult({
    required this.email,
    required this.fullName,
    this.accessToken,
    this.idToken,
    this.photoUrl,
    this.userIdentifier,
    this.errorMessage,
  });
}

/// Official 4-color Google "G" SVG icon identical to React `GoogleIcon` in SignIn.jsx & SignUp.jsx
class GoogleLogoIcon extends StatelessWidget {
  final double size;

  const GoogleLogoIcon({super.key, this.size = 20});

  static const String _googleSvg = '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
  <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" fill="#4285F4"/>
  <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853"/>
  <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05"/>
  <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335"/>
</svg>
''';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _googleSvg,
      width: size,
      height: size,
    );
  }
}

/// Official Apple SVG icon identical to React `AppleIcon` in SignIn.jsx & SignUp.jsx
class AppleLogoIcon extends StatelessWidget {
  final double size;

  const AppleLogoIcon({super.key, this.size = 20});

  static const String _appleSvg = '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
  <path d="M17.05 20.28c-.98.95-2.05.8-3.08.35-1.09-.46-2.09-.48-3.24 0-1.44.62-2.2.44-3.06-.35C2.79 15.25 3.51 7.59 9.05 7.31c1.35.07 2.29.74 3.08.8 1.18-.24 2.31-.93 3.57-.84 1.51.12 2.65.72 3.4 1.8-3.12 1.87-2.38 5.98.48 7.13-.57 1.5-1.31 2.99-2.54 4.09l.01-.01zM12.03 7.25c-.15-2.23 1.66-4.07 3.74-4.25.29 2.58-2.34 4.5-3.74 4.25z" fill="#111827"/>
</svg>
''';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _appleSvg,
      width: size,
      height: size,
    );
  }
}

/// Reusable Apple / iCloud Auth Button matching React's button in SignIn.jsx and SignUp.jsx
class AppleAuthButton extends StatelessWidget {
  final String label;
  final String? loadingLabel;
  final bool isLoading;
  final bool isDisabled;
  final VoidCallback onPressed;

  const AppleAuthButton({
    super.key,
    required this.label,
    this.loadingLabel,
    this.isLoading = false,
    this.isDisabled = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveDisabled = isLoading || isDisabled;
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton(
        onPressed: effectiveDisabled ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF374151),
          disabledForegroundColor: const Color(0xFF9CA3AF),
          side: BorderSide(
            color: effectiveDisabled
                ? const Color(0xFFE5E7EB)
                : const Color(0xFFD1D5DB),
            width: 1.6,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Color(0xFF244082),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  loadingLabel ?? 'Sélection du compte iCloud...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ] else ...[
              const AppleLogoIcon(size: 20),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Bouton « Connexion rapide » affichant les deux logos Google et Apple côte à côte
class QuickSocialConnectButton extends StatelessWidget {
  final String label;
  final bool isDisabled;
  final VoidCallback onPressed;

  const QuickSocialConnectButton({
    super.key,
    this.label = 'Connexion rapide',
    this.isDisabled = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton(
        onPressed: isDisabled ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF374151),
          disabledForegroundColor: const Color(0xFF9CA3AF),
          side: BorderSide(
            color: isDisabled
                ? const Color(0xFFE5E7EB)
                : const Color(0xFFD1D5DB),
            width: 1.6,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const GoogleLogoIcon(size: 19),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7),
              child: Text(
                '|',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: Color(0xFFD1D5DB),
                ),
              ),
            ),
            const AppleLogoIcon(size: 20),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF374151),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable Google Auth Button matching React's button in SignIn.jsx and SignUp.jsx
class GoogleAuthButton extends StatelessWidget {
  final String label;
  final String? loadingLabel;
  final bool isLoading;
  final bool isDisabled;
  final VoidCallback onPressed;

  const GoogleAuthButton({
    super.key,
    required this.label,
    this.loadingLabel,
    this.isLoading = false,
    this.isDisabled = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveDisabled = isLoading || isDisabled;
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton(
        onPressed: effectiveDisabled ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF374151),
          disabledForegroundColor: const Color(0xFF9CA3AF),
          side: BorderSide(
            color: effectiveDisabled
                ? const Color(0xFFE5E7EB)
                : const Color(0xFFD1D5DB),
            width: 1.6,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Color(0xFF244082),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  loadingLabel ?? 'Sélection du compte Google...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ] else ...[
              const GoogleLogoIcon(size: 20),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class GoogleOAuthService {
  static String _generateNonce([int length = 24]) {
    const chars = 'AaBbCcDdEeFfGgHhIiJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz1234567890';
    final rnd = Random.secure();
    return String.fromCharCodes(
      Iterable.generate(length, (_) => chars.codeUnitAt(rnd.nextInt(chars.length))),
    );
  }

  static Uri buildGoogleAuthorizeUri() {
    final nonce = _generateNonce();
    return Uri.https(
      'accounts.google.com',
      '/o/oauth2/v2/auth',
      {
        'client_id': AppConstants.googleClientId,
        'redirect_uri': AppConstants.googleRedirectUri,
        'response_type': 'token id_token',
        'scope': 'openid email profile',
        'prompt': 'select_account',
        'nonce': nonce,
      },
    );
  }

  static Uri buildAppleAuthorizeUri() {
    final nonce = _generateNonce();
    final state = _generateNonce(16);
    return Uri.https(
      'appleid.apple.com',
      '/auth/authorize',
      {
        'client_id': AppConstants.appleClientId,
        'redirect_uri': AppConstants.appleRedirectUri,
        'response_type': 'code id_token',
        'response_mode': 'fragment',
        'scope': '',
        'state': state,
        'nonce': nonce,
      },
    );
  }

  static Map<String, String> _parseUrlParams(String url) {
    final result = <String, String>{};
    try {
      final uri = Uri.parse(url);
      result.addAll(uri.queryParameters);
      if (uri.fragment.isNotEmpty) {
        final fragParams = Uri.splitQueryString(uri.fragment);
        result.addAll(fragParams);
      }
    } catch (_) {
      final hashIdx = url.indexOf('#');
      if (hashIdx != -1 && hashIdx + 1 < url.length) {
        try {
          result.addAll(Uri.splitQueryString(url.substring(hashIdx + 1)));
        } catch (_) {}
      }
    }
    return result;
  }

  static Map<String, dynamic>? _decodeJwtPayload(String? jwt) {
    if (jwt == null) return null;
    final trimmed = jwt.trim();
    if (trimmed.isEmpty) return null;
    try {
      final parts = trimmed.split('.');
      if (parts.length < 2) return null;
      final normalized = base64Url.normalize(parts[1]);
      final payloadStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(payloadStr);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static Future<GoogleOAuthResult?> fetchGoogleUserProfile({
    String? accessToken,
    String? idToken,
  }) async {
    String email = '';
    String fullName = '';
    String? photoUrl;

    // 1. Fetch from Google OAuth2 userinfo endpoint (identical to React SignUp.jsx)
    if (accessToken != null && accessToken.isNotEmpty) {
      try {
        final res = await Dio().get(
          'https://www.googleapis.com/oauth2/v3/userinfo',
          options: Options(
            headers: {'Authorization': 'Bearer $accessToken'},
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        if (res.data is Map) {
          final profile = Map<String, dynamic>.from(res.data as Map);
          email = (profile['email'] ?? '').toString().trim();
          final given = (profile['given_name'] ?? '').toString().trim();
          final family = (profile['family_name'] ?? '').toString().trim();
          final combined = [given, family].where((s) => s.isNotEmpty).join(' ');
          fullName = (profile['name'] ?? combined).toString().trim();
          photoUrl = profile['picture']?.toString();
        }
      } catch (e) {
        debugPrint('[GoogleOAuthService] userinfo fetch error: $e');
      }
    }

    // 2. Fallback to decoding idToken JWT claims if needed
    if (email.isEmpty && idToken != null && idToken.isNotEmpty) {
      final claims = _decodeJwtPayload(idToken);
      if (claims != null) {
        email = (claims['email'] ?? '').toString().trim();
        final given = (claims['given_name'] ?? '').toString().trim();
        final family = (claims['family_name'] ?? '').toString().trim();
        final combined = [given, family].where((s) => s.isNotEmpty).join(' ');
        if (fullName.isEmpty) {
          fullName = (claims['name'] ?? combined).toString().trim();
        }
        photoUrl ??= claims['picture']?.toString();
      }
    }

    if (email.isEmpty && (accessToken == null || accessToken.isEmpty) && (idToken == null || idToken.isEmpty)) {
      return null;
    }

    return GoogleOAuthResult(
      email: email,
      fullName: fullName,
      accessToken: accessToken,
      idToken: idToken,
      photoUrl: photoUrl,
    );
  }

  static const MethodChannel _nativeAuthConfigChannel =
      MethodChannel('apothicare/native_auth_config');

  static Future<Map<String, dynamic>?> _getIosGoogleConfig() async {
    try {
      final res = await _nativeAuthConfigChannel
          .invokeMethod<dynamic>('getGoogleIosConfig');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      debugPrint('[GoogleOAuthService] getGoogleIosConfig error: $e');
    }
    return null;
  }

  static String? _resolveBackendCompatibleGoogleIdToken(
    String? idToken,
    String? accessToken,
  ) {
    if (idToken == null || idToken.isEmpty) return null;
    final claims = _decodeJwtPayload(idToken);
    final aud = claims?['aud']?.toString().trim();
    if (aud == AppConstants.googleClientId ||
        accessToken == null ||
        accessToken.isEmpty) {
      return idToken;
    }
    return null;
  }

  static Future<GoogleOAuthResult?> _selectAccountWebView(
    BuildContext context,
  ) async {
    final rawTokens = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _GoogleOAuthWebViewSheet(),
    );

    if (rawTokens == null) return null;

    final accessToken = rawTokens['access_token'];
    final idToken = rawTokens['id_token'];
    if ((accessToken == null || accessToken.isEmpty) &&
        (idToken == null || idToken.isEmpty)) {
      return null;
    }

    return fetchGoogleUserProfile(
      accessToken: accessToken,
      idToken: idToken,
    );
  }

  static Future<GoogleOAuthResult?> _selectAppleAccountWebView(
    BuildContext context,
  ) async {
    final rawTokens = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _GoogleOAuthWebViewSheet(isApple: true),
    );

    if (rawTokens == null) return null;

    final idToken = rawTokens['id_token'];
    final accessToken = rawTokens['access_token'] ?? rawTokens['code'];
    if ((idToken == null || idToken.isEmpty) &&
        (accessToken == null || accessToken.isEmpty)) {
      return null;
    }

    return fetchGoogleUserProfile(
      accessToken: null,
      idToken: idToken,
    );
  }

  /// Opens the native Google Account Picker showing existing device accounts (with safe WebView fallback).
  static Future<GoogleOAuthResult?> selectAccount(BuildContext context) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final googleSignIn = GoogleSignIn(
          scopes: const ['email', 'profile'],
          serverClientId: AppConstants.googleClientId,
        );
        try {
          await googleSignIn.signOut();
        } catch (_) {}

        final account = await googleSignIn.signIn();
        if (account == null) {
          return null;
        }

        final auth = await account.authentication;
        return GoogleOAuthResult(
          email: account.email.trim(),
          fullName: (account.displayName ?? '').trim(),
          accessToken: auth.accessToken,
          idToken: _resolveBackendCompatibleGoogleIdToken(
            auth.idToken,
            auth.accessToken,
          ),
          photoUrl: account.photoUrl,
        );
      } on PlatformException catch (e) {
        if (e.code == GoogleSignIn.kSignInCanceledError) {
          return null;
        }
        debugPrint(
          '[GoogleOAuthService] Native Android Google Sign-In error (${e.code}): ${e.message} -> fallback WebView',
        );
        if (!context.mounted) return null;
        return _selectAccountWebView(context);
      } catch (e) {
        debugPrint(
          '[GoogleOAuthService] Native Android Google Sign-In error: $e -> fallback WebView',
        );
        if (!context.mounted) return null;
        return _selectAccountWebView(context);
      }
    }

    if (!kIsWeb && Platform.isIOS) {
      final cfg = await _getIosGoogleConfig();
      final isConfigured = cfg?['configured'] == true;
      final iosClientId = (cfg?['clientId'] as String?)?.trim() ?? '';
      if (isConfigured && iosClientId.isNotEmpty) {
        try {
          final googleSignIn = GoogleSignIn(
            clientId: iosClientId,
            serverClientId: AppConstants.googleClientId,
            scopes: const ['email', 'profile'],
          );
          try {
            await googleSignIn.signOut();
          } catch (_) {}

          final account = await googleSignIn.signIn();
          if (account == null) {
            return null;
          }

          final auth = await account.authentication;
          return GoogleOAuthResult(
            email: account.email.trim(),
            fullName: (account.displayName ?? '').trim(),
            accessToken: auth.accessToken,
            idToken: _resolveBackendCompatibleGoogleIdToken(
              auth.idToken,
              auth.accessToken,
            ),
            photoUrl: account.photoUrl,
          );
        } on PlatformException catch (e) {
          if (e.code == GoogleSignIn.kSignInCanceledError) {
            return null;
          }
          debugPrint(
            '[GoogleOAuthService] Native iOS Google Sign-In error (${e.code}): ${e.message} -> fallback WebView',
          );
          if (!context.mounted) return null;
          return _selectAccountWebView(context);
        } catch (e) {
          debugPrint(
            '[GoogleOAuthService] Native iOS Google Sign-In error: $e -> fallback WebView',
          );
          if (!context.mounted) return null;
          return _selectAccountWebView(context);
        }
      } else {
        debugPrint(
          '[GoogleOAuthService] Google iOS non configuré (CLIENT_ID / REVERSED_CLIENT_ID manquant) -> fallback WebView',
        );
        if (!context.mounted) return null;
        return _selectAccountWebView(context);
      }
    }

    if (!context.mounted) return null;
    return _selectAccountWebView(context);
  }

  /// Opens the native iOS Sign in with Apple sheet (or WebView fallback on Android/unsupported platforms).
  static Future<GoogleOAuthResult?> selectAppleAccount(
    BuildContext context,
  ) async {
    if (!kIsWeb && Platform.isIOS) {
      try {
        final available = await SignInWithApple.isAvailable();
        if (!available) {
          return const GoogleOAuthResult(
            email: '',
            fullName: '',
            errorMessage:
                "Connexion avec Apple indisponible sur cet appareil. Vérifiez qu'un compte iCloud est connecté dans les Réglages.",
          );
        }

        final credential = await SignInWithApple.getAppleIDCredential(
          scopes: [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
        );

        final idToken = credential.identityToken;
        final claims = _decodeJwtPayload(idToken);
        final userId =
            (credential.userIdentifier ?? claims?['sub'] ?? '').toString().trim();

        String email = (credential.email ?? '').trim();
        if (email.isEmpty && claims != null) {
          email = (claims['email'] ?? '').toString().trim();
        }

        final given = (credential.givenName ?? '').trim();
        final family = (credential.familyName ?? '').trim();
        String fullName =
            [given, family].where((s) => s.isNotEmpty).join(' ');

        if (userId.isNotEmpty) {
          final cached = await StorageService.getAppleProfile(userId);
          if (email.isEmpty && (cached?['email']?.isNotEmpty ?? false)) {
            email = cached!['email']!;
          }
          if (fullName.isEmpty &&
              (cached?['fullName']?.isNotEmpty ?? false)) {
            fullName = cached!['fullName']!;
          }
          if (email.isNotEmpty || fullName.isNotEmpty) {
            await StorageService.saveAppleProfile(
              userIdentifier: userId,
              email: email,
              fullName: fullName,
            );
          }
        }

        if ((idToken != null && idToken.isNotEmpty) ||
            email.isNotEmpty ||
            fullName.isNotEmpty) {
          return GoogleOAuthResult(
            email: email,
            fullName: fullName,
            idToken: idToken,
            accessToken: credential.authorizationCode,
            userIdentifier: userId.isNotEmpty ? userId : null,
          );
        }

        return const GoogleOAuthResult(
          email: '',
          fullName: '',
          errorMessage:
              "Impossible de récupérer les informations du compte iCloud.",
        );
      } on SignInWithAppleAuthorizationException catch (e) {
        if (e.code == AuthorizationErrorCode.canceled) {
          return null;
        }
        debugPrint(
          '[GoogleOAuthService] Native Apple Sign-In error (${e.code}): ${e.message}',
        );
        return GoogleOAuthResult(
          email: '',
          fullName: '',
          errorMessage:
              "Échec de la connexion iCloud (${e.code.name}). Vérifiez votre connexion iCloud dans les Réglages iPhone et réessayez.",
        );
      } catch (e) {
        debugPrint('[GoogleOAuthService] Native Apple Sign-In error: $e');
        return const GoogleOAuthResult(
          email: '',
          fullName: '',
          errorMessage:
              "Erreur lors de la connexion avec iCloud. Veuillez réessayer.",
        );
      }
    }

    if (!context.mounted) return null;
    return _selectAppleAccountWebView(context);
  }
}

class _GoogleOAuthWebViewSheet extends StatefulWidget {
  final bool isApple;

  const _GoogleOAuthWebViewSheet({this.isApple = false});

  @override
  State<_GoogleOAuthWebViewSheet> createState() => _GoogleOAuthWebViewSheetState();
}

class _GoogleOAuthWebViewSheetState extends State<_GoogleOAuthWebViewSheet> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _hasCompleted = false;

  @override
  void initState() {
    super.initState();
    final userAgent = Platform.isIOS
        ? 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1'
        : 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(userAgent)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_checkAndHandleRedirectUrl(request.url)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onUrlChange: (change) {
            if (change.url != null) {
              _checkAndHandleRedirectUrl(change.url!);
            }
          },
          onPageStarted: (url) {
            if (_checkAndHandleRedirectUrl(url)) return;
            if (mounted) {
              setState(() => _isLoading = true);
            }
          },
          onPageFinished: (url) async {
            if (_checkAndHandleRedirectUrl(url)) return;
            if (url.contains('e-pharmacie-47ea8.firebaseapp.com/__/auth/handler')) {
              try {
                final fullHref = await _controller.runJavaScriptReturningResult('window.location.href');
                final cleanHref = fullHref.toString().replaceAll('"', '');
                if (_checkAndHandleRedirectUrl(cleanHref)) return;
              } catch (_) {}
            }
            if (mounted) {
              setState(() => _isLoading = false);
            }
          },
        ),
      )
      ..loadRequest(
        widget.isApple
            ? GoogleOAuthService.buildAppleAuthorizeUri()
            : GoogleOAuthService.buildGoogleAuthorizeUri(),
      );
  }

  bool _checkAndHandleRedirectUrl(String url) {
    if (_hasCompleted) return true;
    if (!url.contains('e-pharmacie-47ea8.firebaseapp.com/__/auth/handler')) {
      return false;
    }

    final params = GoogleOAuthService._parseUrlParams(url);
    if (params.containsKey('error')) {
      _hasCompleted = true;
      if (mounted) {
        Navigator.of(context).pop(null);
      }
      return true;
    }

    final accessToken = params['access_token'];
    final idToken = params['id_token'];
    if ((accessToken != null && accessToken.isNotEmpty) ||
        (idToken != null && idToken.isNotEmpty)) {
      _hasCompleted = true;
      if (mounted) {
        Navigator.of(context).pop({
          if (accessToken != null) 'access_token': accessToken,
          if (idToken != null) 'id_token': idToken,
        });
      }
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFE5E7EB), width: 1),
              ),
            ),
            child: Row(
              children: [
                if (widget.isApple)
                  const AppleLogoIcon(size: 20)
                else
                  const GoogleLogoIcon(size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.isApple
                        ? 'Compte iCloud — ApothiCare'
                        : 'Compte Google — ApothiCare',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.forestGreen,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  icon: const Icon(LucideIcons.x, size: 20, color: Color(0xFF6B7280)),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          if (_isLoading)
            const LinearProgressIndicator(
              minHeight: 2.5,
              color: Color(0xFF4285F4),
              backgroundColor: Color(0xFFE5E7EB),
            ),
          Expanded(
            child: WebViewWidget(controller: _controller),
          ),
        ],
      ),
    );
  }
}
