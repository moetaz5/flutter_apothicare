import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/providers/actualite_provider.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/conge_provider.dart';
import 'core/providers/garde_provider.dart';
import 'core/providers/medicament_provider.dart';
import 'core/providers/messagerie_provider.dart';
import 'core/providers/patient_provider.dart';
import 'core/providers/procedure_provider.dart';
import 'core/providers/traitement_provider.dart';
import 'core/routes/app_routes.dart';
import 'core/storage/storage_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_toast.dart';
import 'core/utils/keyboard_utils.dart';
import 'features/auth/presentation/sign_in_screen.dart';
import 'features/home_patient/presentation/home_patient_screen.dart';
import 'features/home_pharmacien/presentation/home_pharmacien_screen.dart';

import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/services/app_update_service.dart';
import 'core/providers/admin_provider.dart';
import 'core/providers/locale_provider.dart';
import 'features/admin/presentation/home_admin_screen.dart';
import 'core/network/api_client.dart';
import 'core/services/call_service.dart';
import 'features/calls/models/call_model.dart';
import 'features/calls/providers/call_provider.dart';
import 'core/services/notification_service.dart';
import 'features/splash/presentation/splash_screen.dart';
import 'features/home_jeune/presentation/home_jeune_screen.dart';

Future<void> _initNotificationsAsync() async {
  try {
    await Future.wait([
      NotificationService.initialize(navKey: AppToast.navigatorKey)
          .timeout(const Duration(seconds: 6)),
      CallService.instance.initialize(),
    ]);
    if (StorageService.getToken() != null) {
      await NotificationService.syncFcmToken(ApiClient())
          .timeout(const Duration(seconds: 6));
    }
  } catch (e) {
    debugPrint('[Main] Async notification init skipped: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Prevent unhandled framework or async errors from crashing the isolate
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[FlutterError] ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('[PlatformDispatcher] Unhandled error: $error');
    return true;
  };

  // Initialize Storage Service with a fast bound so cold start / post-update never stalls on white screen
  try {
    await StorageService.init().timeout(const Duration(seconds: 3));
  } catch (_) {}

  // Set system UI style (transparent status bar with dark icons & clean navigation bar)
  try {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );
  } catch (_) {}

  runApp(const ApothicareApp());

  // Démarrage immédiat du module d'appels (critique pour réponse rapide app fermée)
  unawaited(CallService.instance.initialize());

  // Initialize Android platform renderers, Firebase & notifications after first frame
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        WebViewPlatform.instance ??= AndroidWebViewPlatform();
      } catch (_) {}

      try {
        final GoogleMapsFlutterPlatform mapsImplementation = GoogleMapsFlutterPlatform.instance;
        if (mapsImplementation is GoogleMapsFlutterAndroid) {
          mapsImplementation.useAndroidViewSurface = true;
          mapsImplementation
              .initializeWithRenderer(AndroidMapRenderer.latest)
              .catchError((_) => AndroidMapRenderer.latest);
        }
      } catch (_) {}
    }
    unawaited(_initNotificationsAsync());
  });
}

class ApothicareApp extends StatefulWidget {
  const ApothicareApp({super.key});

  @override
  State<ApothicareApp> createState() => _ApothicareAppState();
}

class _ApothicareAppState extends State<ApothicareApp> with WidgetsBindingObserver {
  final KeyboardDismissNavigatorObserver _keyboardDismissObserver =
      KeyboardDismissNavigatorObserver();
  bool _assetsPrecached = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_assetsPrecached) {
      _assetsPrecached = true;
      try {
        precacheImage(const AssetImage('assets/images/logo1.png'), context);
        precacheImage(const AssetImage('assets/images/back-mobile.png'), context);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Check session validity and store updates immediately upon resuming app (crucial on iOS)
      final ctx = AppToast.navigatorKey.currentContext;
      if (ctx != null) {
        try {
          AppUpdateService.checkForUpdate(ctx, forceCheck: true, fromLifecycle: true);
          final auth = ctx.read<AuthProvider>();
          if (auth.isAuthenticated) {
            auth.fetchUnreadNotifications();
          }
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => AdminProvider()),
        ChangeNotifierProvider(create: (_) => GardeProvider()),
        ChangeNotifierProvider(create: (_) => ActualiteProvider()),
        ChangeNotifierProvider(create: (_) => PatientProvider()),
        ChangeNotifierProvider(create: (_) => TraitementProvider()),
        ChangeNotifierProvider(create: (_) => MessagerieProvider()),
        ChangeNotifierProvider(create: (_) => ProcedureProvider()),
        ChangeNotifierProvider(create: (_) => CongeProvider()),
        ChangeNotifierProvider(create: (_) => MedicamentProvider()),
        ChangeNotifierProvider.value(value: CallService.instance),
        ChangeNotifierProvider.value(value: CallProvider.instance),
      ],
      child: Selector<LocaleProvider, Locale>(
        selector: (_, lp) => lp.locale,
        builder: (context, locale, _) => MaterialApp(
          navigatorKey: AppToast.navigatorKey,
          navigatorObservers: [
            routeObserver,
            AppRoutes.stackObserver,
            _keyboardDismissObserver,
          ],
          title: 'Apothicare',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('fr', 'FR'),
            Locale('fr'),
            Locale('en', 'US'),
            Locale('en'),
            Locale('ar'),
          ],
          locale: locale,
          onGenerateRoute: AppRoutes.onGenerateRoute,
          home: const SplashScreen(),
          builder: (context, child) {
            return NotificationListener<ScrollStartNotification>(
              onNotification: (notification) {
                if (notification.dragDetails != null &&
                    notification.metrics.axis == Axis.vertical) {
                  final isInsideEditable = notification.context
                          ?.findAncestorWidgetOfExactType<EditableText>() !=
                      null;
                  if (!isInsideEditable) {
                    dismissAppKeyboardIfVisible();
                  }
                }
                return false;
              },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: dismissAppKeyboardIfVisible,
                child: Stack(
                  children: [
                    child ?? const SizedBox.shrink(),
                    Consumer2<CallService, CallProvider>(
                      builder: (ctx, legacyCall, lkCall, _) {
                        final useLk = CallFeatureConfig.useLiveKit;
                        final isInCall = useLk ? lkCall.isInCall : legacyCall.isInCall;
                        final isMinimized =
                            useLk ? lkCall.isMinimized : legacyCall.isMinimized;
                        if (!isInCall || !isMinimized) {
                          return const SizedBox.shrink();
                        }
                        final peerName = useLk ? lkCall.peerName : legacyCall.peerName;
                        final statusLabel =
                            useLk ? lkCall.statusLabel : legacyCall.statusLabel;
                        final topPad = MediaQuery.of(ctx).padding.top;
                        return Positioned(
                          top: topPad + 8,
                          left: 16,
                          right: 16,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () => useLk
                                  ? lkCall.setMinimized(false)
                                  : legacyCall.setMinimized(false),
                              borderRadius: BorderRadius.circular(24),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF15803D), Color(0xFF16A34A)],
                                  ),
                                  borderRadius: BorderRadius.circular(24),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.25),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.call, color: Colors.white, size: 18),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        '$peerName • $statusLabel',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'Reprendre',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      precacheImage(const AssetImage('assets/images/back-mobile.png'), context);
      precacheImage(const AssetImage('assets/images/logo1.png'), context);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (!auth.isAuthenticated) {
      return const SignInScreen();
    }

    final user = auth.currentUser;
    final int roleId = user?.idRole ?? 0;
    if (user?.isAdmin == true || roleId == 1) {
      return const HomeAdminScreen();
    } else if (user?.isPatient == true || roleId == 3) {
      return const HomePatientScreen();
    } else if (user?.isJeunePharmacie == true || roleId == 7 || roleId == 8) {
      return const HomeJeuneScreen();
    } else if (user?.isPharmacien == true || roleId == 2 || roleId == 4) {
      return const HomePharmacienScreen();
    } else {
      return const SignInScreen();
    }
  }
}
