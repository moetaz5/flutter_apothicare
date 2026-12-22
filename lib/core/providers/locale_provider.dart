import 'package:flutter/material.dart';
import '../services/treatment_alarm_service.dart';
import '../storage/storage_service.dart';
import '../utils/app_toast.dart';

class LocaleProvider extends ChangeNotifier {
  static bool isArabicGlobal = false;

  Locale _locale = const Locale('fr', 'FR');

  LocaleProvider() {
    final savedCode = StorageService.getLanguageCode();
    if (savedCode == 'ar') {
      _locale = const Locale('ar');
      isArabicGlobal = true;
    } else {
      _locale = const Locale('fr', 'FR');
      isArabicGlobal = false;
    }
  }

  Locale get locale => _locale;
  bool get isArabic => _locale.languageCode == 'ar';
  String get languageCode => _locale.languageCode;

  Future<void> toggleLocale() async {
    if (isArabic) {
      await setLanguageCode('fr');
    } else {
      await setLanguageCode('ar');
    }
  }

  Future<void> setLanguageCode(String code) async {
    final bool nextIsAr = code == 'ar';
    isArabicGlobal = nextIsAr;
    _locale = nextIsAr ? const Locale('ar') : const Locale('fr', 'FR');
    await StorageService.saveLanguageCode(nextIsAr ? 'ar' : 'fr');
    notifyListeners();
    _rebuildAllMountedElements();
    // Reprogrammer les alarmes de traitement dans la nouvelle langue
    TreatmentAlarmService.rescheduleForCurrentLanguage();
  }

  static void _rebuildAllMountedElements() {
    try {
      final ctx = AppToast.navigatorKey.currentContext;
      if (ctx is Element) {
        void visit(Element el) {
          el.markNeedsBuild();
          el.visitChildren(visit);
        }
        ctx.visitChildren(visit);
      }
    } catch (_) {}
  }
}

