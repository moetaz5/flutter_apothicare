import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/locale_provider.dart';

String tr(String text) => AppTranslations.tr(text);

extension AppLocalizationContext on BuildContext {
  bool get isArabic {
    try {
      return watch<LocaleProvider>().isArabic;
    } catch (_) {
      return LocaleProvider.isArabicGlobal;
    }
  }

  String tr(String text) {
    return AppTranslations.tr(text, forceArabic: isArabic);
  }
}

class AppTranslations {
  static Map<String, String>? _lowerMapCache;

  static Map<String, String> get _lowerMap {
    if (_lowerMapCache != null) return _lowerMapCache!;
    final map = <String, String>{};
    for (final entry in _frToAr.entries) {
      map[entry.key.trim().toLowerCase()] = entry.value;
    }
    _lowerMapCache = map;
    return map;
  }

  static String tr(String text, {bool? forceArabic}) {
    final bool isAr = forceArabic ?? LocaleProvider.isArabicGlobal;
    if (!isAr) return text;
    if (text.isEmpty) return text;

    // Preserve leading/trailing whitespace
    final trimmed = text.trim().replaceAll('…', '...');
    if (trimmed.isEmpty) return text;

    // 1. Exact match
    final exact = _frToAr[trimmed] ?? _frToAr[text.trim()];
    if (exact != null) {
      return exact;
    }

    // 2. Handle trailing ' *' (required field marker)
    if (trimmed.endsWith(' *')) {
      final base = trimmed.substring(0, trimmed.length - 2).trim();
      final baseTr = _frToAr[base] ?? _lowerMap[base.toLowerCase()];
      if (baseTr != null) {
        return '$baseTr *';
      }
    }
    if (trimmed.endsWith('*') && trimmed.length > 1) {
      final base = trimmed.substring(0, trimmed.length - 1).trim();
      final baseTr = _frToAr[base] ?? _lowerMap[base.toLowerCase()];
      if (baseTr != null) {
        return '$baseTr *';
      }
    }

    // 3. Handle trailing ' :'
    if (trimmed.endsWith(' :') || trimmed.endsWith(':')) {
      final base = trimmed.replaceAll(RegExp(r'\s*:$'), '').trim();
      final baseTr = _frToAr[base] ?? _lowerMap[base.toLowerCase()];
      if (baseTr != null) {
        return '$baseTr :';
      }
    }

    // 4. Case-insensitive match
    final lowerMatch = _lowerMap[trimmed.toLowerCase()];
    if (lowerMatch != null) {
      return lowerMatch;
    }

    // 5. Dynamic pattern translations (counts, dates, greetings, etc.)
    final dynamicMatch = _translateDynamicPatterns(trimmed);
    if (dynamicMatch != null) {
      return dynamicMatch;
    }

    return text;
  }

  static String? _translateDynamicPatterns(String s) {
    // Greetings with emoji
    if (s.startsWith('Bonjour')) {
      return s.replaceFirst('Bonjour', 'صباح الخير');
    }
    if (s.startsWith('Bon après-midi')) {
      return s.replaceFirst('Bon après-midi', 'مساء الخير');
    }
    if (s.startsWith('Bonne soirée')) {
      return s.replaceFirst('Bonne soirée', 'مساء النور');
    }
    if (s.startsWith('Bonsoir')) {
      return s.replaceFirst('Bonsoir', 'مساء الخير');
    }

    // Filter tabs with counts: "Tous (14)", "En attente (0)", "Validés (14)", "Refusés (0)", "Annulés (2)"
    final tabMatch = RegExp(
      r'^(Tous|En attente|Validés|Refusés|Annulés|Jours fériés|Pharmacies de garde|Lignes prêtes|Lignes à enregistrer|Enregistrer les pharmacies|Médicaments ajoutés|Périodes de garde|CONVERSATIONS)\s*\(([^)]+)\)$',
      caseSensitive: false,
    ).firstMatch(s);
    if (tabMatch != null) {
      final label = tabMatch.group(1)!;
      final count = tabMatch.group(2)!;
      final arLabel = _frToAr[label] ?? _lowerMap[label.toLowerCase()] ?? label;
      return '$arLabel ($count)';
    }

    // "Année : 2026" or "Année active : 2026" or "Année active modifiée : 2026"
    if (s.startsWith('Année : ')) {
      final rest = s.substring('Année : '.length).replaceAll('pharmacie(s)', 'صيدلية');
      return 'السنة : $rest';
    }
    if (s.startsWith('Année active : ')) {
      return 'السنة النشطة : ${s.substring('Année active : '.length)}';
    }
    if (s.startsWith('Année active modifiée : ')) {
      return 'تم تغيير السنة النشطة : ${s.substring('Année active modifiée : '.length)}';
    }
    if (s.startsWith('Total TB de garde : ')) {
      return 'إجمالي جداول المناوبة : ${s.substring('Total TB de garde : '.length)}';
    }
    if (s.startsWith('Ramadan : ')) {
      return 'توقيت رمضان : ${s.substring('Ramadan : '.length)}';
    }
    if (s.startsWith('Horaire Ramadan : ')) {
      final val = s.substring('Horaire Ramadan : '.length).replaceAll('Non renseigné', 'غير محدد');
      return 'توقيت رمضان : $val';
    }
    if (s.startsWith('Pharmacien : ')) {
      final val = s.substring('Pharmacien : '.length).replaceAll('Inconnu', 'غير معروف');
      return 'الصيدلي : $val';
    }
    if (s.startsWith('Pharmacie : ')) {
      return 'الصيدلية : ${s.substring('Pharmacie : '.length)}';
    }
    if (s.startsWith('Téléphone : ')) {
      return 'الهاتف : ${s.substring('Téléphone : '.length)}';
    }
    if (s.startsWith('Adresse : ')) {
      return 'العنوان : ${s.substring('Adresse : '.length)}';
    }
    if (s.startsWith('Numéro CNOPT : ')) {
      return 'رقم CNOPT : ${s.substring('Numéro CNOPT : '.length)}';
    }
    if (s.startsWith('Date de création : ')) {
      return 'تاريخ الإنشاء : ${s.substring('Date de création : '.length)}';
    }
    if (s.startsWith('Date de péremption : ')) {
      final val = s.substring('Date de péremption : '.length).replaceAll('Non renseignée', 'غير محدد');
      return 'تاريخ انتهاء الصلاحية : $val';
    }
    if (s.startsWith('Début: ') || s.startsWith('Début : ')) {
      return s.replaceFirst(RegExp(r'^Début\s*:'), 'البداية :');
    }
    if (s.startsWith('Fin: ') || s.startsWith('Fin : ')) {
      return s.replaceFirst(RegExp(r'^Fin\s*:'), 'النهاية :');
    }
    if (s.startsWith('Posologie: ') || s.startsWith('Posologie : ')) {
      return s.replaceFirst(RegExp(r'^Posologie\s*:'), 'الجرعة :');
    }
    if (s.startsWith('Alarme : ')) {
      return s.replaceFirst('Alarme : ', 'المنبه : ');
    }
    if (s.startsWith('Mode hors-ligne • Données du ')) {
      return s
          .replaceFirst('Mode hors-ligne • Données du ', 'الوضع غير المتصل • بيانات بتاريخ ')
          .replaceFirst(' à ', ' الساعة ');
    }
    if (s.startsWith('Période : ')) {
      return s
          .replaceFirst('Période : ', 'الفترة : ')
          .replaceAll(' au ', ' إلى ');
    }
    if (s.startsWith('Du ') && s.contains(' au ')) {
      final parts = s.substring(3).split(' au ');
      if (parts.length == 2) {
        return 'من ${parts[0]} إلى ${parts[1]}';
      }
    }
    if (s.startsWith('Détails Garde - ')) {
      return 'تفاصيل المناوبة - ${s.substring('Détails Garde - '.length)}';
    }
    if (s.startsWith('Tableau de service ')) {
      return 'جدول المناوبة ${s.substring('Tableau de service '.length)}';
    }
    if (s.startsWith('Dupliquer pour ')) {
      return 'تكرار لسنة ${s.substring('Dupliquer pour '.length)}';
    }
    if (s.startsWith('Zone de garde : ')) {
      return 'منطقة المناوبة : ${s.substring('Zone de garde : '.length)}';
    }
    if (s.startsWith('Zone : ')) {
      return 'المنطقة : ${s.substring('Zone : '.length)}';
    }
    if (s.startsWith('Question ')) {
      return s.replaceFirst('Question ', 'السؤال ');
    }
    if (s.startsWith('Consultez les informations de ')) {
      return 'اطلع على معلومات ${s.substring('Consultez les informations de '.length)}';
    }
    if (s.startsWith('Démarrez la conversation avec ')) {
      return 'ابدأ المحادثة مع ${s.substring('Démarrez la conversation avec '.length)}';
    }
    if (s.startsWith('Aucune garde pour ')) {
      return 'لا توجد مناوبة لـ ${s.substring('Aucune garde pour '.length)}';
    }
    if (s.startsWith('Aucune donnée pour l\'année ')) {
      return 'لا توجد بيانات لسنة ${s.substring('Aucune donnée pour l\'année '.length)}';
    }
    if (s.startsWith('Aucune garde trouvée pour l\'année ')) {
      return 'لم يتم العثور على مناوبات لسنة ${s.substring('Aucune garde trouvée pour l\'année '.length)}';
    }
    if (s.startsWith('Aucun résultat pour ')) {
      return 'لا توجد نتائج لـ ${s.substring('Aucun résultat pour '.length)}';
    }
    if (s.startsWith('Aucune pharmacie trouvée pour ')) {
      return 'لم يتم العثور على صيدلية لـ ${s.substring('Aucune pharmacie trouvée pour '.length)}';
    }
    if (s.startsWith('Vidéo actuelle: ')) {
      return 'الفيديو الحالي: ${s.substring('Vidéo actuelle: '.length)}';
    }
    if (s.startsWith('Fichier : ')) {
      return 'الملف : ${s.substring('Fichier : '.length)}';
    }

    // "X pharmacie(s)", "X entrée(s)", "X non lus", "X message(s) non lu(s)", "X à proximité"
    final countPharmMatch = RegExp(r'^(\d+)\s+pharmacie\(s\)$').firstMatch(s);
    if (countPharmMatch != null) {
      return '${countPharmMatch.group(1)} صيدلية';
    }
    final countEntryMatch = RegExp(r'^(\d+)\s+entrée\(s\)$').firstMatch(s);
    if (countEntryMatch != null) {
      return '${countEntryMatch.group(1)} عنصر';
    }
    final countUnreadMatch = RegExp(r'^(\d+)\s+non lus$').firstMatch(s);
    if (countUnreadMatch != null) {
      return '${countUnreadMatch.group(1)} غير مقروءة';
    }
    final countMsgUnread = RegExp(r'^(\d+)\s+message\(s\)\s+non lu\(s\)$').firstMatch(s);
    if (countMsgUnread != null) {
      return '${countMsgUnread.group(1)} رسالة غير مقروءة';
    }
    final proxMatch = RegExp(r'^(\d+)\s+à proximité$').firstMatch(s);
    if (proxMatch != null) {
      return '${proxMatch.group(1)} بالقرب منك';
    }
    final zoneCountMatch = RegExp(r'^(\d+)\s+dans cette zone$').firstMatch(s);
    if (zoneCountMatch != null) {
      return '${zoneCountMatch.group(1)} في هذه المنطقة';
    }
    final srvCountMatch = RegExp(r'^(\d+)\s+avec ce service$').firstMatch(s);
    if (srvCountMatch != null) {
      return '${srvCountMatch.group(1)} بهذه الخدمة';
    }
    final daysMatch = RegExp(r'^(\d+)\s*jours?$').firstMatch(s);
    if (daysMatch != null) {
      return '${daysMatch.group(1)} يوم';
    }
    final remDaysMatch = RegExp(r'^(\d+)\s*j\s*restants$').firstMatch(s);
    if (remDaysMatch != null) {
      return 'متبقي ${remDaysMatch.group(1)} يوم';
    }

    // Relative time: "Il y a X min/h/j/jour(s)/mois/an(s)"
    final relMin = RegExp(r'^il y a\s+(\d+)\s*min$', caseSensitive: false).firstMatch(s);
    if (relMin != null) return 'منذ ${relMin.group(1)} د';
    final relHour = RegExp(r'^il y a\s+(\d+)\s*h$', caseSensitive: false).firstMatch(s);
    if (relHour != null) return 'منذ ${relHour.group(1)} س';
    final relDay = RegExp(r'^il y a\s+(\d+)\s*(?:j|jours?)$', caseSensitive: false).firstMatch(s);
    if (relDay != null) return 'منذ ${relDay.group(1)} يوم';
    final relMonth = RegExp(r'^il y a\s+(\d+)\s*mois$', caseSensitive: false).firstMatch(s);
    if (relMonth != null) return 'منذ ${relMonth.group(1)} شهر';
    final relYear = RegExp(r'^il y a\s+(\d+)\s*ans?$', caseSensitive: false).firstMatch(s);
    if (relYear != null) return 'منذ ${relYear.group(1)} سنة';

    // Total / Actifs / Inactifs summary line
    if (s.startsWith('Total:') && (s.contains('Actives:') || s.contains('Actifs:'))) {
      return s
          .replaceAll('Total:', 'الإجمالي:')
          .replaceAll('Actives:', 'نشطة:')
          .replaceAll('Actifs:', 'نشطة:')
          .replaceAll('Inactives:', 'غير نشطة:')
          .replaceAll('Inactifs:', 'غير نشطة:');
    }

    // Section
    if (s.contains('traitement') && s.contains('enregistré')) {
      return s
          .replaceAll('traitements', 'علاجات')
          .replaceAll('traitement', 'علاج')
          .replaceAll('enregistrés', 'مسجلة')
          .replaceAll('enregistré', 'مسجل');
    }
    if (s.contains('période') && RegExp(r'^\d+\s+période').hasMatch(s)) {
      return s.replaceAll('périodes', 'فترات').replaceAll('période', 'فترة');
    }

    // French Month + Year (e.g. "Janvier 2026", "NOVEMBRE 2026")
    for (final entry in _frenchMonths.entries) {
      final regex = RegExp('^${entry.key}\\s+(\\d{4})\$', caseSensitive: false);
      final match = regex.firstMatch(s);
      if (match != null) {
        return '${entry.value} ${match.group(1)}';
      }
    }

    // Update dialog version string: "Version X (actuelle: Y)"
    final verUpdateMatch = RegExp(r'^Version\s+([^\s]+)\s+\(actuelle:\s*([^\)]+)\)$', caseSensitive: false).firstMatch(s);
    if (verUpdateMatch != null) {
      return 'الإصدار ${verUpdateMatch.group(1)} (الحالي: ${verUpdateMatch.group(2)})';
    }

    // "COMMUNE SFAX", "COMMUNE TUNIS", etc.
    final communeMatch = RegExp(r'^COMMUNE\s+(?:DE\s+)?(.+)$', caseSensitive: false).firstMatch(s);
    if (communeMatch != null) {
      final place = communeMatch.group(1)!.trim();
      final trPlace = _frToAr[place] ?? _frToAr[place.toUpperCase()] ?? place;
      return 'بلدية $trPlace';
    }

    // Marker snippet: "Jour • <adresse>" / "Nuit • <adresse>" / "Garde • <adresse>"
    final snippetMatch = RegExp(r'^(Jour|Nuit|Garde)\s*•\s*(.+)$', caseSensitive: false).firstMatch(s);
    if (snippetMatch != null) {
      final t = snippetMatch.group(1)!.toLowerCase();
      final prefix = t == 'nuit' ? 'ليل' : (t == 'jour' ? 'نهار' : 'مناوبة');
      final addr = snippetMatch.group(2)!.trim();
      final trAddr = _frToAr[addr] ?? addr;
      return '$prefix • $trAddr';
    }

    return null;
  }

  static const Map<String, String> _frenchMonths = {
    'janvier': 'جانفي',
    'février': 'فيفري',
    'mars': 'مارس',
    'avril': 'أفريل',
    'mai': 'ماي',
    'juin': 'جوان',
    'juillet': 'جويلية',
    'août': 'أوت',
    'septembre': 'سبتمبر',
    'octobre': 'أكتوبر',
    'novembre': 'نوفمبر',
    'décembre': 'ديسمبر',
  };

  static final Map<String, String> _frToAr = {
    // ─── NAVIGATION & ROLES ───
    'Accueil': 'الرئيسية',
    'Gardes': 'المناوبات',
    'Recherche garde': 'بحث المناوبات',
    'Actualités': 'المستجدات',
    'Mon profil': 'ملفي الشخصي',
    'Mon Profil': 'ملفي الشخصي',
    'Déconnexion': 'تسجيل الخروج',
    'Retour': 'رجوع',
    'Fermer': 'إغلاق',
    'Annuler': 'إلغاء',
    'Confirmer': 'تأكيد',
    'Valider': 'تأكيد',
    'Refuser': 'رفض',
    'Accepter': 'قبول',
    'Enregistrer': 'حفظ',
    'Modifier': 'تعديل',
    'Supprimer': 'حذف',
    'Ajouter': 'إضافة',
    '+ Ajouter': '+ إضافة',
    'Dupliquer': 'تكرار',
    'Exporter': 'تصدير',
    'Exporter Excel': 'تصدير ملف Excel',
    'Import Excel': 'استيراد ملف Excel',
    'Actualiser': 'تحديث',
    'Réessayer': 'إعادة المحاولة',
    'Rechercher': 'بحث',
    'Rechercher...': 'بحث...',
    'Rechercher.': 'بحث...',
    'Sélectionner': 'اختيار',
    'Sélectionner...': 'اختر...',
    'Voir détails': 'عرض التفاصيل',
    'Voir l\'actualité': 'عرض المستجد',
    'Détails': 'التفاصيل',
    'Visualiser': 'معاينة',
    'Télécharger': 'تحميل',
    'Plein écran': 'ملء الشاشة',
    'Quitter le plein écran': 'الخروج من ملء الشاشة',
    'Agrandir': 'تكبير',
    'Agrandir la photo': 'تكبير الصورة',
    'Agrandir la vidéo en plein écran': 'تكبير الفيديو في وضع ملء الشاشة',
    'Pincez pour zoomer': 'اسحب بإصبعيك للتكبير',
    'Oui': 'نعم',
    'Non': 'لا',
    'ou': 'أو',
    'Tous': 'الكل',
    'Tout effacer': 'مسح الكل',
    'Plus tard': 'لاحقاً',
    'Mettre à jour': 'تحديث',
    'Changer': 'تغيير',
    'Remplacer': 'استبدال',
    'Terminer': 'إنهاء',
    'Terminé': 'مكتمل',
    'Terminés': 'مكتملة',
    'Actif': 'نشط',
    'Inactif': 'غير نشط',
    'Désactivé': 'معطل',
    'Désactiver': 'تعطيل',
    'En attente': 'قيد الانتظار',
    'Validé': 'مصادق عليه',
    'Validés': 'مصادق عليها',
    'Refusé': 'مرفوض',
    'Refusés': 'مرفوضة',
    'Annulé': 'ملغى',
    'Annulés': 'ملغاة',
    'En ligne': 'متصل',
    'À l\'instant': 'الآن',
    'Récemment': 'مؤخراً',
    'Aujourd\'hui': 'اليوم',
    'Scan': 'مسح',
    'QR Code': 'رمز QR',
    'Paramètres': 'الإعدادات',
    'Sécurité': 'الأمان',
    'SÉCURITÉ': 'الأمان',

    // ─── GREETINGS & ROLES ───
    'Bonjour': 'صباح الخير',
    'Bonjour 👋': 'صباح الخير 👋',
    'Bon après-midi': 'مساء الخير',
    'Bon après-midi 👋': 'مساء الخير 👋',
    'Bonne soirée': 'مساء النور',
    'Bonne soirée 👋': 'مساء النور 👋',
    'Bonsoir': 'مساء الخير',
    'Bonsoir 👋': 'مساء الخير 👋',
    'Patient': 'مريض',
    'PATIENT APOTHICARE': 'مريض Apothicare',
    'Espace Patient': 'فضاء المريض',
    'Espace Santé': 'الفضاء الصحي',
    'Espace Pharmacien': 'فضاء الصيدلي',
    'Pharmacien': 'صيدلي',
    'PHARMACIEN': 'الصيدلي',
    'Pharmacien (Titulaire)': 'صيدلي (صاحب صيدلية)',
    'Pharmacien d\'officine': 'صيدلي',
    'Jeune Pharmacien': 'صيدلي شاب',
    'Jeune Pharmacie (Remplaçant)': 'صيدلي شاب (معوض)',
    'Pharmacien Assistant': 'صيدلي مساعد',
    'Employé': 'موظف',
    'Conseil Régional': 'المجلس الجهوي',
    'Régionaux': 'المجالس الجهوية',
    'Administrateur': 'المشرف العام',
    'Espace Administration CNOPT': 'فضاء إدارة المجلس الوطني للصيادلة',
    'CONSEIL NATIONAL DE L\'ORDRE DES PHARMACIENS':
        'المجلس الوطني لهيئة الصيادلة بتونس',
    'ORDRE DES PHARMACIENS': 'هيئة الصيادلة',
    'ORDRE   HONNEUR   UNION': 'نظام   شرف   اتحاد',

    // ─── AUTH SCREEN (SIGN IN / SIGN UP) ───
    'Bienvenue sur Apothicare !': 'مرحباً بكم في Apothicare !',
    'Développée par le ': 'تم تطويره من طرف ',
    ' au service des citoyens': ' في خدمة المواطنين',
    'Trouvez la pharmacie ouverte': 'ابحث عن الصيدلية المفتوحة',
    'Trouver la pharmacie ouverte': 'البحث عن الصيدلية المفتوحة',
    'Trouver la pharmacie ouverte & tour de garde':
        'البحث عن الصيدلية المفتوحة وجدول المناوبة',
    'Connexion': 'تسجيل الدخول',
    'Connectez-vous à votre espace personnel':
        'قم بتسجيل الدخول إلى فضائك الشخصي',
    'LOGIN': 'معرف الدخول',
    'LOGIN *': 'معرف الدخول *',
    'LOGIN*': 'معرف الدخول*',
    'Login *': 'معرف الدخول *',
    'IDENTIFIANT': 'المعرف',
    'IDENTIFIANT (LOGIN) *': 'معرف الدخول *',
    'Identifiant / Login': 'معرف الدخول',
    'Votre login ou e-mail': 'معرف الدخول أو البريد الإلكتروني',
    'MOT DE PASSE': 'كلمة المرور',
    'MOT DE PASSE *': 'كلمة المرور *',
    'Mot de passe': 'كلمة المرور',
    'Mot de passe *': 'كلمة المرور *',
    'MOT DE PASSE* (12 CARACTÈRES MINIMUM)':
        'كلمة المرور* (12 حرفاً على الأقل)',
    'Votre mot de passe': 'كلمة المرور الخاصة بك',
    'Mot de passe oublié ?': 'هل نسيت كلمة المرور ؟',
    'Se connecter': 'تسجيل الدخول',
    'Créer un compte patient': 'إنشاء حساب',
    'Créer un compte': 'إنشاء حساب',
    'S\'inscrire': 'التسجيل',
    'Inscription Patient': 'تسجيل حساب',
    'Veuillez entrer vos informations personnelles':
        'يرجى إدخال معلوماتك الشخصية',
    'Entrez votre e-mail pour recevoir un lien de réinitialisation':
        'أدخل بريدك الإلكتروني لتلقي رابط إعادة تعيين كلمة المرور',
    'ADRESSE E-MAIL': 'البريد الإلكتروني',
    'ADRESSE EMAIL': 'البريد الإلكتروني',
    'ADRESSE EMAIL *': 'البريد الإلكتروني *',
    'E-mail': 'البريد الإلكتروني',
    'E-MAIL': 'البريد الإلكتروني',
    'E-mail *': 'البريد الإلكتروني *',
    'E-mail / Login *': 'البريد الإلكتروني / المعرف *',
    'EMAIL (LOGIN) *': 'البريد الإلكتروني (المعرف) *',
    'Votre adresse e-mail': 'عنوان بريدك الإلكتروني',
    'Envoyer le lien': 'إرسال الرابط',
    'NOM ET PRÉNOM': 'الاسم واللقب',
    'NOM ET PRÉNOM *': 'الاسم واللقب *',
    'Nom et prénom': 'الاسم واللقب',
    'Nom et prénom *': 'الاسم واللقب *',
    'NOM COMPLET': 'الاسم الكامل',
    'NOM COMPLET *': 'الاسم الكامل *',
    'Nom complet': 'الاسم الكامل',
    'NOM COMPLET (AR)': 'الاسم الكامل (بالعربية)',
    'Nom complet (Arabe)': 'الاسم الكامل (بالعربية)',
    'Nom en arabe': 'الاسم بالعربية',
    'NOM *': 'الاسم *',
    'NOM*': 'الاسم*',
    'DATE DE NAISSANCE': 'تاريخ الميلاد',
    'DATE DE NAISSANCE *': 'تاريخ الميلاد *',
    'CIN (3 DERNIERS)': 'بطاقة التعريف (آخر 3 أرقام)',
    'CIN (3 DERNIERS) *': 'بطاقة التعريف (آخر 3 أرقام) *',
    'CIN / IDENTIFIANT': 'بطاقة التعريف / المعرف',
    'IDENTIFIANT PATIENT': 'معرف المريض',
    'IDENTIFIANT': 'المعرف',
    'ALLERGIE': 'الحساسية',
    'Allergie': 'الحساسية',
    'Ex: Pénicilline, Aucune...': 'مثال: البنسلين، لا يوجد...',
    'GOUVERNORAT': 'الولاية',
    'GOUVERNORAT *': 'الولاية *',
    'Gouvernorat *': 'الولاية *',
    'Gouvernorats': 'الولايات',
    'Gouvernorats assignés *': 'الولايات المسندة *',
    'DÉLÉGATION': 'المعتمدية',
    'Délégation': 'المعتمدية',
    'CONFIRMER *': 'تأكيد كلمة المرور *',
    'Je ne suis pas un robot': 'أنا لست برنامج روبوت',
    'J\'accepte les ': 'أوافق على ',
    'Conditions d\'utilisation': 'شروط الاستخدام',
    'Conditions d\'utilisation - Apothicare': 'شروط الاستخدام - Apothicare',
    'Conditions d\'utilisation — Apothicare': 'شروط الاستخدام — Apothicare',
    'En utilisant l\'application Apothicare, vous acceptez les présentes conditions d\'utilisation et consentez au traitement de vos données personnelles conformément au Règlement Général sur la Protection des Données (RGPD).':
        'باستخدامك لتطبيق Apothicare، فإنك توافق على شروط الاستخدام الحالية وتوافق على معالجة بياناتك الشخصية وفقاً للنظام العام لحماية البيانات (RGPD).',
    '1. Collecte et utilisation des données personnelles':
        '1. جمع واستخدام البيانات الشخصية',
    'L\'application peut collecter des informations vous concernant, incluant votre nom, prénom, identifiant, gouvernorat.':
        'قد يجمع التطبيق معلومات خاصة بك، بما في ذلك الاسم واللقب والمعرف والولاية.',
    'Ces données sont utilisées pour vous fournir les fonctionnalités de l\'application, notamment : consultation des pharmacies de garde, notifications et statistiques.':
        'تُستخدم هذه البيانات لتزويدك بميزات التطبيق، ولا سيما: الاطلاع على صيدليات المناوبة والإشعارات والإحصائيات.',
    '2. Confidentialité des données': '2. سرية البيانات',
    'Les informations de votre profil sont traitées uniquement lorsqu\'elles sont nécessaires au bon fonctionnement des services proposés.':
        'تتم معالجة معلومات ملفك الشخصي فقط عندما تكون ضرورية لحسن سير الخدمات المقترحة.',
    'Ces données sont strictement protégées et ne sont accessibles qu\'aux personnes autorisées.':
        'هذه البيانات محمية بشكل صارم ولا يمكن الوصول إليها إلا من قبل الأشخاص المرخص لهم.',
    '3. Localisation': '3. الموقع الجغرافي',
    'L\'application peut accéder à votre position géographique lorsque celle-ci est active afin de vous fournir des informations sur les pharmacies de garde à proximité.':
        'يمكن للتطبيق الوصول إلى موقعك الجغرافي عندما يكون مفعّلاً لتزويدك بمعلومات حول صيدليات المناوبة القريبة منك.',
    'La localisation n\'est jamais utilisée à d\'autres fins commerciales ou publicitaires.':
        'لا يُستخدم الموقع الجغرافي أبداً لأي أغراض تجارية أو إعلانية أخرى.',
    '4. Conservation et sécurité des données': '4. حفظ وأمن البيانات',
    'Vos données sont conservées uniquement pour la durée nécessaire à l\'utilisation des services.':
        'يتم الاحتفاظ ببياناتك فقط للمدة اللازمة لاستخدام الخدمات.',
    'Des mesures techniques et organisationnelles sont mises en place pour protéger vos données.':
        'يتم اتخاذ تدابير تقنية وتنظيمية لحماية بياناتك.',
    '5. Vos droits': '5. حقوقك',
    'Conformément au RGPD, vous disposez d\'un droit d\'accès, de rectification, de suppression et de limitation du traitement de vos données.':
        'وفقاً للنظام العام لحماية البيانات (RGPD)، يحق لك الوصول إلى بياناتك وتصحيحها وحذفها وتقييد معالجتها.',
    'En cochant la case, vous consentez explicitement à la collecte et au traitement de vos données personnelles.':
        'بتحديد الخانة، فإنك توافق صراحةً على جمع ومعالجة بياناتك الشخصية.',
    'Confidentialité - Conditions': 'الخصوصية والشروط',
    ' d\'Apothicare, incluant le traitement des données personnelles, ainsi que l\'utilisation de la localisation lorsque l\'application est active.':
        ' الخاصة بـ Apothicare، بما في ذلك معالجة البيانات الشخصية، وكذلك استخدام الموقع الجغرافي عندما يكون التطبيق نشطاً.',
    'Vous avez déjà un compte ? ': 'لديك حساب بالفعل ؟ ',
    'Au moins 12 caractères': '12 حرفاً على الأقل',
    'Au moins une lettre majuscule': 'حرف كبير واحد على الأقل',
    'Au moins une lettre minuscule': 'حرف صغير واحد على الأقل',
    'Au moins un chiffre': 'رقم واحد على الأقل',
    'Au moins un caractère spécial': 'رمز خاص واحد على الأقل',
    'Tous les champs marqués * sont obligatoires':
        'جميع الحقول التي تحمل علامة * إجبارية',
    'Toutes les données marquées d\'une étoile sont obligatoires':
        'جميع الحقول التي تحمل علامة نجمة إجبارية',

    // ─── HOME PATIENT SCREEN ───
    'Pharmacies': 'الصيدليات',
    'PHARMACIES': 'الصيدليات',
    'Profil santé': 'الملف ',
    'Carte de soin': 'بطاقة العلاج',
    'Mes traitements': 'علاجاتي',
    'Mes Traitements Actifs': 'علاجاتي الحالية',
    'Historique médicamenteuse': 'السجل الدوائي',
    'Historique complet de vos médicaments': 'السجل الكامل لأدويتك',
    'Historiques': 'السجلات',
    'Suivre votre historique complet': 'متابعة سجلك الكامل',
    'Éducation thérapeutique': 'التربية العلاجية',
    'Scanner un produit': 'مسح منتج دوائي',
    'Scanner le produit': 'مسح المنتج',
    'Scanner un médicament': 'مسح دواء',
    'Scannez votre boîte': 'امسح علبة الدواء الخاصة بك',
    'Scannez ce code pour connaître votre identifiant':
        'امسح هذا الرمز لمعرفة معرفك الصحي',
    'Identifiez vos médicaments instantanément': 'تعرف على منتجاتك فوراً',
    'Identifiez vos produits instantanément': 'تعرف على منتجاتك فوراً',
    'Identification du médicament': 'التعرف على الدواء',
    'Médicament détecté': 'تم التعرف على الدواء',
    'Informations du médicament': 'معلومات الدواء',

    // ─── HOME PHARMACIEN & JEUNE PHARMACIEN ───
    'Pharmacies & Gardes': 'الصيدليات المفتوحة',
    'Calendrier de gardes': 'روزنامة المناوبات',
    'Calendrier des gardes': 'روزنامة المناوبات',
    'Notifications messagerie': 'الرسائل',
    'Messagerie': 'المراسلة',
    'Messagerie directe': 'المراسلة المباشرة',
    'Messages & Alertes Apothicare': 'رسائل وتنبيهات Apothicare',
    'Canal instantané des messages et alertes Apothicare':
        'القناة الفورية لرسائل وتنبيهات Apothicare',
    'Recherche de médicaments': 'البحث عن الأدوية',
    'Recherche de médicament': 'البحث عن دواء',
    'Échanges & Disponibilités entre pharmaciens':
        'التبادل والتوفر بين الصيادلة',
    'Observance': 'متابعة العلاج',
    'Observance Patient': 'متابعة علاج المريض',
    'Consultez et gérez l\'observance de vos patients':
        'اطلع على متابعة علاج مرضاك وقم بإدارتها',
    'Procédure CNOPT': 'إجراءات المجلس الوطني',
    'Procédure Officielle CNOPT': 'الإجراءات الرسمية للمجلس الوطني',
    'Procédures': 'الإجراءات',
    'Procédure': 'إجراء',
    'Consultez les procédures de la pharmacie': 'اطلع على الإجراءات الصيدلانية',
    'Demande congés': 'طلبات الإجازة',
    'Demande de Congé': 'طلب إجازة',
    'Demande De Congé': 'طلب إجازة',
    'Congés': 'الإجازات',
    'LISTE DES CONGÉS': 'قائمة الإجازات',
    'LISTE DES DEMANDES CONGÉS': 'قائمة طلبات الإجازة',
    'Consultez et gérez vos demandes de congés':
        'اطلع على طلبات الإجازة وقم بإدارتها',
    'Ibn Jezzar': 'ابن الجزار',
    'IBN JAZZAR': 'ابن الجزار',
    'Ibn Jezzar - Assistant IA': 'ابن الجزار - المساعد الذكي',
    'Chatbot Ibn Jazzar': 'المساعد الذكي ابن الجزار',
    'Assistant Intelligent CNOPT': 'المساعد الذكي للمجلس الوطني',
    'Votre assistant intelligent CNOPT': 'مساعدك الذكي للمجلس الوطني للصيادلة',
    'Assistant de l\'Ordre': 'مساعد هيئة الصيادلة',
    'Posez vos questions sur la législation & pratiques':
        'اطرح أسئلتك حول التشريعات والممارسات المهنية',
    'Offres & Annonces': 'العروض والإعلانات',
    'Annonces': 'الإعلانات',
    'Annonces & alertes': 'الإعلانات والتنبيهات',
    'Emploi / Remplacement': 'عمل / تعويض',
    'Offre de remplacement': 'عرض تعويض',

    // ─── HOME REGIONAL & ADMIN SCREENS ───
    'Gestion & Paramètres': 'الإدارة والإعدادات',
    'Années': 'السنوات',
    'Gestion & sélection': 'الإدارة والاختيار',
    'Gestion des Années': 'إدارة السنوات',
    'Sélectionner l\'année active': 'اختر السنة النشطة',
    'Sélectionner comme année active': 'تعيين كسنة نشطة',
    'Rendre cette année active par défaut': 'جعل هذه السنة نشطة افتراضياً',
    'Gérer toutes les années': 'إدارة جميع السنوات',
    'Aucune année configurée': 'لا توجد سنة مبرمجة',
    'Utilisateurs': 'المستخدمون',
    'Liste des utilisateurs': 'قائمة المستخدمين',
    'Pharmaciens de la région': 'صيادلة الجهة',
    'Comptes & rôles': 'الحسابات والأدوار',
    'Pharmacies de Garde': 'صيدليات المناوبة',
    'Pharmacies De Garde': 'صيدليات المناوبة',
    'Liste & Import Excel': 'القائمة واستيراد إكسل',
    'Liste des gardes': 'قائمة المناوبات',
    'Liste des pharmacies de gardes': 'قائمة صيدليات المناوبة',
    'Jours Fériés': 'الأعياد والعطل',
    'Jours Fériés de Garde': 'مناوبات الأعياد والعطل',
    'Gardes jours fériés': 'مناوبات أيام الأعياد',
    'Liste des jours fériés': 'قائمة أيام الأعياد',
    'Liste Jours Fériés': 'قائمة أيام الأعياد',
    'Calendrier officiel': 'الروزنامة الرسمية',
    'Recherche Pharmacies': 'البحث عن الصيدليات',
    'Carte par TB de garde': 'الخريطة حسب جدول المناوبة',
    'Pharmacies de Nuit': 'الصيدليات الليلية',
    'Recherche Pharmacies De Nuit': 'البحث عن الصيدليات الليلية',
    'Carte par gouvernorat': 'الخريطة حسب الولاية',
    'Validation Horaire': 'المصادقة على التوقيت',
    'Horaires Ramadan': 'توقيت رمضان',
    'Validation des horaires Ramadan des pharmacies':
        'المصادقة على توقيت رمضان للصيدليات',
    'Validation & suivi': 'المصادقة والمتابعة',
    'Services': 'الخدمات',
    'Services officines': 'خدمات الصيدليات',
    'Gestion des Services': 'إدارة الخدمات',
    'Documents CNOPT': 'وثائق المجلس الوطني',
    'TB Gardes': 'جداول المناوبة',
    'Tb Gardes': 'جداول المناوبة',
    'TB Garde': 'جدول المناوبة',
    'Tb Garde': 'جدول المناوبة',
    'TB GARDE': 'جدول المناوبة',
    'TB de garde': 'جدول المناوبة',
    'Tb de garde': 'جدول المناوبة',
    'TB DE GARDE': 'جدول المناوبة',
    'Tableau de gardes': 'جدول المناوبات',
    'Tableau de Garde': 'جدول المناوبة',
    'Tableau de garde': 'جدول المناوبة',
    'TABLEAU DE GARDE': 'جدول المناوبة',
    'Tableau de Garde (Zone)': 'جدول المناوبة (المنطقة)',
    'Tableau annuel': 'الجدول السنوي',
    'Gestion des TB de Garde': 'إدارة جداول المناوبة',
    'Catégories': 'الفئات',
    'Catégorie': 'الفئة',
    'Spécialités & types': 'التخصصات والأنواع',
    'Communiqués & flux': 'البلاغات والمستجدات',
    'Actualités & Communiqués': 'المستجدات والبلاغات',
    'Gestion des Actualités': 'إدارة المستجدات',
    'Thèmes': 'المواضيع',
    'Thème': 'الموضوع',
    'Liste des Thèmes': 'قائمة المواضيع',
    'Thématiques de santé': 'المواضيع الصحية',
    'Gestion des Thèmes': 'إدارة المواضيع',
    'Gestion des Annonces': 'إدارة الإعلانات',
    'Carte Officines': 'خريطة الصيدليات',
    'Recherche jour/nuit': 'بحث نهاري / ليلي',
    'Discussions & alertes': 'المحادثات والتنبيهات',
    'Semaine de garde': 'أسبوع المناوبة',
    'Semaine De Garde': 'أسبوع المناوبة',
    'Détails Semaine de Garde': 'تفاصيل أسبوع المناوبة',

    // ─── GARDES, MAPS & PHARMACY DETAILS ───
    'Jour': 'نهار',
    'Nuit': 'ليل',
    'Garde Jour': 'مناوبة نهارية',
    'Garde Nuit': 'مناوبة ليلية',
    'Garde active': 'مناوبة نشطة',
    'Service de garde': 'خدمة المناوبة',
    'Planning officiel CNOPT': 'التخطيط الرسمي للمجلس الوطني',
    'Consultez les tableaux et pharmacies de garde par zone':
        'اطلع على جداول وصيدليات المناوبة حسب المنطقة',
    'Sélectionner un gouvernorat': 'اختر الولاية',
    'Sélectionner un Gouvernorat': 'اختر الولاية',
    'Sélectionner un gouvernorat...': 'اختر الولاية...',
    'Sélectionnez un gouvernorat': 'اختر الولاية',
    'Choisir le gouvernorat': 'اختر الولاية',
    'Rechercher un gouvernorat...': 'ابحث عن ولاية...',
    'Sélectionner une délégation': 'اختر المعتمدية',
    'Sélectionnez une délégation': 'اختر المعتمدية',
    'Choisir la délégation': 'اختر المعتمدية',
    'Sélectionner TB Garde': 'اختر جدول المناوبة',
    'Sélectionner un TB Garde': 'اختر جدول المناوبة',
    'Sélectionner un TB de garde': 'اختر جدول المناوبة',
    'Sélectionner un TB de garde...': 'اختر جدول المناوبة...',
    'Sélectionner un tableau de garde': 'اختر جدول المناوبة',
    'SÉLECTIONNER UN TABLEAU DE GARDE': 'اختر جدول المناوبة',
    'Sélectionnez un tableau de garde': 'اختر جدول المناوبة',
    'Choisir le tableau de garde': 'اختر جدول المناوبة',
    'Choisir une zone / TB Garde': 'اختر منطقة / جدول مناوبة',
    'Zone TB Garde *': 'منطقة جدول المناوبة *',
    'Rechercher un TB de garde...': 'ابحث عن جدول مناوبة...',
    'Rechercher par TB Garde...': 'ابحث حسب جدول المناوبة...',
    'Rechercher par TB GARDE ou date...':
        'ابحث حسب جدول المناوبة أو التاريخ...',
    'Rechercher un TB ou gouvernorat...': 'ابحث عن جدول مناوبة أو ولاية...',
    'RECHERCHER PAR TB DE GARDE': 'البحث حسب جدول المناوبة',
    'RECHERCHER PAR GOUVERNORAT': 'البحث حسب الولاية',
    'RECHERCHER DANS CETTE ZONE': 'البحث في هذه المنطقة',
    'Rechercher dans cette zone': 'البحث في هذه المنطقة',
    'RECHERCHE PAR NOM DE PHARMACIE / NUM CNOPT':
        'البحث باسم الصيدلية / رقم CNOPT',
    'Rechercher par nom ou CNOPT...': 'ابحث بالاسم أو رقم CNOPT...',
    'Entrer un nom / Num CNOPT ...': 'أدخل الاسم / رقم CNOPT ...',
    'Rechercher par pharmacie, zone, date...':
        'ابحث حسب الصيدلية، المنطقة، التاريخ...',
    'Rechercher par pharmacien, CNOPT, date...':
        'ابحث حسب الصيدلي، رقم CNOPT، التاريخ...',
    'Rechercher une pharmacie ou un horaire...': 'ابحث عن صيدلية أو توقيت...',
    'Rechercher une zone (ex: La Marsa, Manar.)':
        'ابحث عن منطقة (مثال: المرسى، المنار...)',
    'Sélectionnez un tableau de garde ci-dessus pour afficher les pharmacies.':
        'اختر جدول مناوبة أعلاه لعرض الصيدليات.',
    'Recherche des 20 pharmacies les plus proches': 'البحث عن أقرب 20 صيدلية',
    'Recherche des pharmacies de garde...': 'جاري البحث عن صيدليات المناوبة...',
    'Chargement des pharmacies de garde...': 'جاري تحميل صيدليات المناوبة...',
    'Chargement des pharmacies...': 'جاري تحميل الصيدليات...',
    'Aucune pharmacie trouvée': 'لم يتم العثور على أي صيدلية',
    'Aucune pharmacie trouvée dans cette zone.':
        'لم يتم العثور على أي صيدلية في هذه المنطقة.',
    'Aucune pharmacie trouvée pour cette zone.':
        'لم يتم العثور على أي صيدلية لهذه المنطقة.',
    'Aucune pharmacie trouvée pour cette recherche.':
        'لم يتم العثور على أي صيدلية لهذا البحث.',
    'Aucune garde trouvée': 'لم يتم العثور على أي مناوبة',
    'Aucune donnée': 'لا توجد بيانات',
    'Aucune garde pour ce mois': 'لا توجد مناوبة لهذا الشهر',
    'Aucune garde programmée pour ce mois': 'لا توجد مناوبة مبرمجة لهذا الشهر',
    'Aucune garde correspondant à votre recherche': 'لا توجد مناوبة تطابق بحثك',
    'Itinéraire': 'المسار',
    'Appeler': 'اتصال',
    'Fiche': 'البطاقة',
    'Consulter la fiche': 'بطاقة الصيدلية',
    'Ma position': 'موقعي',
    'Votre position': 'موقعك الحالي',
    'Positions': 'المواقع',
    'Google Maps': 'خرائط Google',
    'Ouvrir dans Google Maps': 'فتح في خرائط Google',
    'Localisation en cours.': 'جاري تحديد الموقع...',
    'Localisation indisponible': 'الموقع غير متاح',
    'Coordonnées et identification': 'الإحداثيات والتعريف',
    'Mes coordonnées': 'معلوماتي الشخصية',
    'Informations du compte': 'معلومات الحساب',
    'SERVICES DISPONIBLES': 'الخدمات المتوفرة',
    'Services disponibles': 'الخدمات المتوفرة',
    'SERVICES PROPOSÉS': 'الخدمات المقترحة',
    'Aucun service disponible': 'لا توجد خدمات متوفرة',
    'Aucun service disponible pour cet utilisateur.':
        'لا توجد خدمات متوفرة لهذا المستخدم.',
    'IMAGE DE LA FAÇADE': 'صورة الواجهة',
    'Image de la façade': 'صورة الواجهة',
    'IMAGE COIN PARA': 'صورة ركن شبه الصيدلية',
    'Coin para': 'ركن شبه الصيدلية',
    'Coin Parapharmacie': 'ركن شبه الصيدلية',
    'IMAGE SALLE D\'INJECTION': 'صورة قاعة الحقن',
    'Salle d\'injection': 'قاعة الحقن',
    'Injection': 'حقن',
    'INJECTION': 'حقن',
    'Suivi pondéral': 'متابعة الوزن',
    'Produits vétérinaires': 'أدوية بيطرية',
    'Produit vét.': ' أدوية بيطرية',
    'DOCUMENT PDF OFFICIEL': 'وثيقة PDF الرسمية',
    'Télécharger / Ouvrir le PDF': 'تحميل / فتح ملف PDF',
    'Aucun document PDF n\'est associé à cette procédure.':
        'لا يوجد ملف PDF مرتبط بهذا الإجراء.',

    // ─── ADMIN JOURS FÉRIÉS & GARDES LIST ───
    'Liste des pharmacies (Jours fériés)': 'قائمة الصيدليات (الأعياد والعطل)',
    'Ajouter des pharmacies (Jours fériés)': 'إضافة صيدليات (الأعياد والعطل)',
    'Modifier les pharmacies (Jours fériés)':
        'تعديل الصيدليات (الأعياد والعطل)',
    'Import Excel (Jours fériés)': 'استيراد إكسل (الأعياد والعطل)',
    'Ajouter des pharmacies': 'إضافة صيدليات',
    'Ajouter un jour férié': 'إضافة يوم عيد / عطلة',
    'Modifier le jour férié': 'تعديل يوم العيد / العطلة',
    'Jour Férié': 'يوم عيد / عطلة',
    'Jour férié': 'يوم عيد / عطلة',
    'Jour férié *': 'يوم العيد / العطلة *',
    'Sélectionner un jour férié': 'اختر يوم العيد / العطلة',
    'Rechercher un jour férié...': 'ابحث عن يوم عيد / عطلة...',
    'Type de jour férié *': 'نوع يوم العيد / العطلة *',
    'National': 'وطني',
    'Religieux': 'ديني',
    'Fériés nationaux': 'الأعياد الوطنية',
    'Fêtes religieuses': 'الأعياد الدينية',
    'Pharmacie': 'الصيدلية',
    'PHARMACIE': 'الصيدلية',
    'Pharmacie *': 'الصيدلية *',
    'Sélectionner une pharmacie': 'اختر صيدلية',
    'Sélectionner la pharmacie': 'اختر الصيدلية',
    'Ajouter au tableau': 'إضافة إلى الجدول',
    'Ajouter la ligne': 'إضافة السطر',
    'Ajouter une ligne de pharmacie': 'إضافة سطر صيدلية',
    'Enregistrer toutes les pharmacies': 'حفظ جميع الصيدليات',
    'Importer un fichier Excel': 'استيراد ملف إكسل',
    'Importer maintenant': 'استيراد الآن',
    'Lancer l\'importation': 'بدء الاستيراد',
    'Fichier Excel (.xlsx) *': 'ملف إكسل (.xlsx) *',
    'Fichier Excel (.xlsx, .xls) *': 'ملف إكسل (.xlsx, .xls) *',
    'Choisir un fichier Excel (.xlsx)': 'اختر ملف إكسل (.xlsx)',
    'Cliquez pour choisir le fichier Excel...': 'اضغط لاختيار ملف إكسل...',
    'Aucun fichier sélectionné': 'لم يتم اختيار أي ملف',
    'Format attendu : num_cnopt, date, id_jour':
        'الصيغة المطلوبة : num_cnopt, date, id_jour',
    'Utilisez "Import Excel" ou "Ajouter des pharmacies" pour configurer les jours fériés':
        'استخدم "استيراد إكسل" أو "إضافة صيدليات" لإعداد أيام الأعياد',
    'Dupliquer la garde': 'تكرار المناوبة',
    'Modifier la garde': 'تعديل المناوبة',
    'Détails de garde': 'تفاصيل المناوبة',
    'Aucune ligne trouvée pour cette garde':
        'لم يتم العثور على أي سطر لهذه المناوبة',
    'Liste des pharmacies': 'قائمة الصيدليات',
    'Groupe des pharmacies': 'مجموعة الصيدليات',
    'ID GARDE': 'معرف المناوبة',
    'Type (Jour / Nuit) *': 'النوع (نهار / ليل) *',

    // ─── CONGÉS & DEMANDES ───
    'Nouvelle demande de congé': 'طلب إجازة جديد',
    'Modifier la demande': 'تعديل الطلب',
    'Détails de la demande': 'تفاصيل الطلب',
    'Valider la demande': 'المصادقة على الطلب',
    'Refuser la demande': 'رفض الطلب',
    'Annuler la demande': 'إلغاء الطلب',
    'Envoyer la demande': 'إرسال الطلب',
    'Remplacement': 'تعويض',
    'Fermeture': 'إغلاق',
    'TYPE DE CONGÉ *': 'نوع الإجازة *',
    'TYPE *': 'النوع *',
    'DATE DÉBUT': 'تاريخ البداية',
    'DATE DÉBUT *': 'تاريخ البداية *',
    'Date début *': 'تاريخ البداية *',
    'Date de début': 'تاريخ البداية',
    'DATE FIN': 'تاريخ النهاية',
    'DATE FIN *': 'تاريخ النهاية *',
    'Date fin *': 'تاريخ النهاية *',
    'Date de fin': 'تاريخ النهاية',
    'DURÉE (JOURS)': 'المدة (بالأيام)',
    'NUMÉRO CNOPT REMPLAÇANT': 'رقم CNOPT للصيدلي المعوض',
    'NUMÉRO CNOPT DU REMPLAÇANT': 'رقم CNOPT للصيدلي المعوض',
    'Saisir le numéro CNOPT (ex: 12345)': 'أدخل رقم CNOPT (مثال: 12345)',
    'DESCRIPTION / MOTIF': 'الوصف / السبب',
    'MOTIF / DESCRIPTION (OPTIONNEL)': 'السبب / الوصف (اختياري)',
    'Précisez le motif de votre demande...': 'حدد سبب طلبك...',
    'DOCUMENT JOINT': 'الوثيقة المرفقة',
    'Pièce jointe': 'مرفق',
    'PIÈCE JOINTE / JUSTIFICATIF (OPTIONNEL)': 'المرفق / المؤيد (اختياري)',
    'Joindre un justificatif ou photo': 'إرفاق مؤيد أو صورة',
    'Joindre un fichier ou photo': 'إرفاق ملف أو صورة',
    'Joindre une pièce': 'إرفاق وثيقة',
    'Supprimer la pièce jointe': 'حذف المرفق',
    'Visualisation du document': 'معاينة الوثيقة',
    'Appuyer pour ouvrir le document': 'اضغط لفتح الوثيقة',
    'Appuyer pour ouvrir': 'اضغط للفتح',
    'Ouvrir le fichier original': 'فتح الملف الأصلي',
    'Ouvrir dans le navigateur': 'فتح في المتصفح',
    'Ouvrir sur le web': 'فتح على الويب',
    'Ouvrir en externe / Télécharger': 'فتح خارجي / تحميل',
    'Aucun congé trouvé': 'لم يتم العثور على أي إجازة',
    'Aucune demande disponible.': 'لا يوجد أي طلب متاح.',
    'Aucune demande ne correspond aux critères sélectionnés.':
        'لا يوجد أي طلب يطابق المعايير المحددة.',
    'Appuyez sur "+ Ajouter" pour créer une nouvelle demande.':
        'اضغط على "+ إضافة" لإنشاء طلب جديد.',
    'Décision prise': 'تم اتخاذ القرار',

    // ─── VALIDATION HORAIRE RAMADAN ───
    'Statut de validation': 'حالة المصادقة',
    'Aucun horaire à afficher': 'لا يوجد أي توقيت للعرض',
    'Valider cet horaire ?': 'المصادقة على هذا التوقيت ؟',
    'Annuler cet horaire ?': 'إلغاء هذا التوقيت ؟',
    'Un email sera envoyé au pharmacien pour l\'informer de la décision.':
        'سيتم إرسال بريد إلكتروني إلى الصيدلي لإعلامه بالقرار.',
    'L\'horaire restera enregistré.': 'سيبقى التوقيت مسجلاً.',
    'L\'horaire sera supprimé.': 'سيتم حذف التوقيت.',
    'Horaire validé': 'تمت المصادقة على التوقيت',
    'Horaire annulé': 'تم إلغاء التوقيت',
    'Oui, valider': 'نعم، مصادقة',

    // Section
    'Mes Points': 'نقاطي',
    'POINTS': 'نقاط',
    'NOMBRE DE POINTS': 'عدد النقاط',
    '+1 POINT GAGNÉ !': '+1 نقطة مكتسبة !',
    'Félicitations ! Point crédité': 'تهانينا ! تمت إضافة النقطة',
    'Bravo !': 'أحسنت !',
    'Bien joué !': 'عمل رائع !',
    'Comment gagner ?': 'كيف تربح النقاط ؟',
    'Collectez des points pour récompenser votre observance de vos traitements prescrits !':
        'اجمع النقاط لمكافأة التزامك بعلاجاتك الموصوفة !',
    'Accédez à la rubrique Éducation thérapeutique, puis sélectionnez un quiz et répondez aux questions proposées.':
        'انتقل إلى قسم التربية العلاجية، ثم اختر اختباراً وأجب عن الأسئلة المقترحة.',
    'Faites un sans-faute pour remporter 1 point sur votre Carte Soin.':
        'أجب عن جميع الأسئلة بشكل صحيح لربح نقطة واحدة في بطاقة العلاج الخاصة بك.',
    'Vous avez gagné 1 point ajoutée sur votre Carte Soin pour votre bonne réponse !':
        'لقد ربحت نقطة واحدة أضيفت إلى بطاقة العلاج الخاصة بك لإجابتك الصحيحة !',
    '0 point (Score parfait requis)': '0 نقطة (مطلوب العلامة الكاملة)',
    'Passer des quiz': 'إجراء الاختبارات',
    'Passez des Quiz': 'أجرِ الاختبارات',
    'Passer le Quiz': 'إجراء الاختبار',
    'Passer le Quiz de ce traitement': 'إجراء اختبار هذا العلاج',
    'Quiz': 'اختبار',
    'Quiz terminé': 'انتهى الاختبار',
    'Vous avez terminé le quiz': 'لقد أنهيت الاختبار',
    'Félicitations, vous avez réussi le quiz !':
        'تهانينا، لقد نجحت في الاختبار !',
    'BONNES RÉPONSES': 'الإجابات الصحيحة',
    'PROGRESSION': 'التقدم',
    'Rejouer le quiz': 'إعادة الاختبار',
    'Retour aux traitements': 'العودة إلى العلاجات',
    'Quitter le quiz ?': 'مغادرة الاختبار ؟',
    'Vos réponses actuelles seront soumises et vous ne pourrez plus revenir à cette question.':
        'سيتم إرسال إجاباتك الحالية ولن تتمكن من العودة إلى هذا السؤال.',
    'Oui, soumettre et quitter': 'نعم، إرسال ومغادرة',
    'Non, continuer le quiz': 'لا، متابعة الاختبار',
    'Pas de quiz disponible': 'لا يوجد اختبار متاح',
    'Il n\'y a aucune question pour ce traitement.':
        'لا يوجد أي سؤال لهذا العلاج.',
    'Connaître Mes Traitements': 'التعرف على علاجاتي',
    'Suivez vos traitements et votre observance quotidienne':
        'تابع علاجاتك والتزامك اليومي بها',
    'Consultez et suivez vos traitements': 'اطلع على علاجاتك وتابعها',
    'Éducation': 'التربية العلاجية',
    'Education': 'التثقيف',
    'Visualiser des vidéos éducatives': ' ',
    'Tous les traitements': 'جميع العلاجات',
    'Tous les thèmes': 'جميع المواضيع',
    'Aucun traitement trouvé': 'لم يتم العثور على أي علاج',
    'Aucun traitement actif en cours.': 'لا يوجد أي علاج نشط حالياً.',
    'Rechercher un traitement.': 'ابحث عن علاج...',
    'Détails du traitement': 'تفاصيل العلاج',
    'DESCRIPTION & RECOMMANDATIONS': 'الوصف والتوصيات',
    'VIDÉO ÉDUCATIVE': 'فيديو تثقيفي',
    'Vidéo éducative': 'فيديو تثقيفي',
    'Aucune vidéo disponible': 'لا يوجد فيديو متاح',
    'Aucune vidéo associée à ce traitement': 'لا يوجد فيديو مرتبط بهذا العلاج',
    'Dossier Patient (DP)': 'ملف المريض (DP)',
    'Dossier vide': 'الملف فارغ',
    'INSÉRER L\'IDENTIFIANT POUR AFFICHER LE DP': 'أدخل المعرف لعرض ملف المريض',
    'Médicaments du patient': 'أدوية المريض',
    'Aucun médicament enregistré pour le moment.':
        'لا يوجد أي دواء مسجل حالياً.',
    'Cliquez sur "Nouvelle dispensation" pour en ajouter.':
        'اضغط على "صرف دواء جديد" للإضافة.',
    'Nouvelle dispensation': 'صرف دواء جديد',
    'Ajouter une dispensation': 'إضافة صرف دواء',
    'Enregistrer la dispensation': 'حفظ صرف الدواء',
    'Nouveau traitement': 'علاج جديد',
    'MÉDECIN': 'الطبيب',
    'MÉDICAMENT': 'الدواء',
    'MÉDICAMENT *': 'الدواء *',
    'Médicament': 'الدواء',
    'Sélectionner un médicament': 'اختر دواءً',
    'Sélectionner ce médicament': 'اختر هذا الدواء',
    'POSOLOGIE (X * X)': 'الجرعة (X * X)',
    'POSOLOGIE (FOIS / JOUR)': 'الجرعة (عدد المرات في اليوم)',
    'POSOLOGIE (NOMBRE FOIS / JOUR)': 'الجرعة (عدد المرات في اليوم)',
    'POSOLOGIE ( NOMBRE FOIS / JOUR)': 'الجرعة (عدد المرات في اليوم)',
    'DATE D\'EXPIRATION': 'تاريخ انتهاء الصلاحية',
    'CODE À BARRE': 'الباركود',
    'Sélectionner un code à barre': 'اختر الباركود',
    'Composant (DCI)': 'المكون العلمي (DCI)',
    'COMPOSANT (DCI)': 'المكون العلمي (DCI)',
    'Posologie recommandée': 'الجرعة الموصى بها',
    'Mode & voie d\'administration': 'طريقة ومسلك الاستعمال',
    'Prise par rapport au repas': 'الاستعمال مقارنة بالوجبات',
    'Contre-indication': 'موانع الاستعمال',
    'Association précaution (DCI)': 'تداخل يستدعي الحذر (DCI)',
    'Association dangereuse (DCI)': 'تداخل خطير (DCI)',
    'ASSOCIATION PRÉCAUTION (PAR DCI)': 'تداخل يستدعي الحذر (حسب DCI)',
    'ASSOCIATION DANGEREUSE (PAR DCI)': 'تداخل خطير (حسب DCI)',
    'Aucune interaction détectée': 'لم يتم رصد أي تداخل دوائي',
    'Aucune interaction détectée.': 'لم يتم رصد أي تداخل دوائي.',
    'Aucun traitement en cours enregistré dans votre dossier.': 'لا يوجد أي علاج جاري مسجل في ملفك.',
    'Précaution : demander à votre pharmacien': 'تحذير: استشر الصيدلي الخاص بك',
    'Interaction dangereuse avec votre prise médicamenteuse': 'تداخل دوائي خطير مع علاجك الحالي',
    'Associations DCI mises à jour !': 'تم تحديث تداخلات المكون العلمي (DCI) بنجاح!',
    'Ces associations sont enregistrées par composant (DCI) et s\'appliquent à tous les médicaments contenant ce DCI.':
        'يتم حفظ هذه التداخلات حسب المكون العلمي (DCI) وتنطبق على جميع الأدوية التي تحتوي على نفس المكون.',

    // Section
    'DEMANDES À PROXIMITÉ': 'الطلبات القريبة',
    'Échange': 'تبادل',
    'Rupture': 'انقطاع',
    'Grossiste': 'موزع أدوية بالجملة',
    'GROSSISTES *': 'موزعو الأدوية بالجملة *',
    'Sélectionner des grossistes': 'اختر موزعي الأدوية بالجملة',
    'Choisir un grossiste': 'اختر موزع أدوية بالجملة',
    'Ajouter un médicament disponible': 'إضافة دواء متوفر',
    'Ajouter un médicament recherché': 'إضافة دواء مطلوب',
    'Diffuser la disponibilité': 'نشر التوفر',
    'Diffuser la demande': 'نشر الطلب',
    'Votre disponibilité sera visible pendant 24h.':
        'سيكون توفرك مرئياً لمدة 24 ساعة.',
    'Votre demande sera visible pendant 24h.':
        'سيكون طلبك مرئيًا لمدة 24 ساعة.',
    'Oui, disponible !': 'نعم، متوفر !',
    'Oui, accepter': 'نعم، قبول',
    'Oui, refuser': 'نعم، رفض',
    'Oui, supprimer': 'نعم، حذف',
    'Ajouter à la liste': 'إضافة إلى القائمة',
    'Aucun médicament trouvé.': 'لم يتم العثور على أي دواء.',
    'Aucun médicament disponible.': 'لا يوجد أي دواء متوفر.',
    'Aucun médicament enregistré': 'لا يوجد أي دواء مسجل',
    'Aucun produit trouvé': 'لم يتم العثور على أي منتج',
    'Rechercher un médicament.': 'ابحث عن دواء...',
    'Rechercher un médicament…': 'ابحث عن دواء...',
    'Sélectionner un gouvernorat': 'اختر ولاية',
    'Rechercher un gouvernorat…': 'ابحث عن ولاية...',
    'Aucun gouvernorat disponible.': 'لا توجد ولايات متاحة.',
    'Sélectionner un TB de garde': 'اختر جدول مناوبة',
    'Rechercher un TB de garde…': 'ابحث عن جدول مناوبة...',
    'Aucun TB de garde disponible.': 'لا يوجد جدول مناوبة متاح.',
    'Sélectionner un type': 'اختر النوع',

    // ─── MESSAGERIE & CHATBOT ───
    'Discussions actives': 'المحادثات النشطة',
    'Nouvelle conversation': 'محادثة جديدة',
    'Démarrer une discussion': 'بدء محادثة',
    'Sélectionnez un contact pour échanger': 'اختر جهة اتصال للمحادثة',
    'Filtrer mes conversations...': 'تصفية محادثاتي...',
    'Rechercher un confrère, labo, CNOPT...':
        'ابحث عن زميل، مخبر، رقم CNOPT...',
    'Aucune conversation récente': 'لا توجد محادثات حديثة',
    'Aucune discussion avec un pharmacien': 'لا توجد محادثة مع صيدلي',
    'Aucune discussion avec l\'industrie': 'لا توجد محادثة مع قطاع الصناعة',
    'Appuyez sur le bouton "+" pour démarrer un échange avec un confrère ou partenaire.':
        'اضغط على زر "+" لبدء محادثة مع زميل أو شريك.',
    'Appuyez ci-dessous pour démarrer un nouvel échange.':
        'اضغط أدناه لبدء محادثة جديدة.',
    'Appuyez pour ouvrir la discussion': 'اضغط لفتح المحادثة',
    'Écrire un message...': 'اكتب رسالة...',
    'Aucun contact correspondant': 'لا توجد جهة اتصال مطابقة',
    'Industrie': 'الصناعة الدوائية',
    'INDUSTRIE': 'الصناعة الدوائية',
    'INDUS': 'صناعة',
    'Laboratoire / Industrie pharmaceutique': 'مخبر / صناعة دوائية',
    'Chargement d\'Ibn Jazzar...': 'جاري تحميل المساعد الذكي ابن الجزار...',
    'Connexion au Chatbot impossible': 'تعذر الاتصال بالمساعد الذكي',

    // ─── PROFILE & EDIT PROFILE ───
    'MES INFORMATIONS': 'معلوماتي الشخصية',
    'Informations personnelles': 'المعلومات الشخصية',
    'Informations personnelles - Administrateur':
        'المعلومات الشخصية - المشرف العام',
    'Informations personnelles - Conseil Régional':
        'المعلومات الشخصية - المجلس الجهوي',
    'Informations du compte': 'معلومات الحساب',
    'Modifier mes informations': 'تعديل معلوماتي',
    'Modifiez les informations ci-dessous': 'قم بتعديل المعلومات أدناه',
    'Remplissez les informations ci-dessous': 'يرجى ملء المعلومات أدناه',
    'Mettez à jour vos informations et de votre pharmacie':
        'قم بتحديث معلوماتك ومعلومات صيدليتك',
    'Enregistrer les modifications': 'حفظ التعديلات',
    'Enregistrer les informations': 'حفظ المعلومات',
    'Enregistrer et Appliquer': 'حفظ وتطبيق',
    'Enregistrer les services': 'حفظ الخدمات',
    'Sélectionnez les services proposés par votre officine':
        'اختر الخدمات التي تقدمها صيدليتك',
    'NOM DE LA PHARMACIE': 'اسم الصيدلية',
    'Nom de la pharmacie': 'اسم الصيدلية',
    'PHARMACIE / ADRESSE': 'الصيدلية / العنوان',
    'Adresse complète': 'العنوان الكامل',
    'ADRESSE (AR)': 'العنوان (بالعربية)',
    'Adresse en Arabe': 'العنوان بالعربية',
    'Adresse en arabe': 'العنوان بالعربية',
    'NUM CNOPT': 'رقم CNOPT',
    'Numéro CNOPT': 'رقم CNOPT',
    'Numéro CNOPT *': 'رقم CNOPT *',
    'NUM ORDRE': 'رقم التسجيل بالهيئة',
    'TÉLÉPHONE': 'الهاتف',
    'Téléphone': 'الهاتف',
    'Téléphone *': 'الهاتف *',
    'TÉLÉPHONE PERSONNEL': 'الهاتف الشخصي',
    'Téléphone personnel': 'الهاتف الشخصي',
    'TÉLÉPHONE PHARMACIE': 'هاتف الصيدلية',
    'Téléphone pharmacie': 'هاتف الصيدلية',
    'LIEN LINKEDIN': 'رابط لينكد إن (LinkedIn)',
    'UPLOADER CV': 'تحميل السيرة الذاتية (CV)',
    'Télécharger le CV': 'تحميل السيرة الذاتية',
    'Mon CV - Apothicare': 'سيرتي الذاتية - Apothicare',
    'CV enregistré': 'تم حفظ السيرة الذاتية',
    'Aucun CV enregistré pour le moment.': 'لا توجد سيرة ذاتية مسجلة حالياً.',
    'Choisir un fichier (.pdf, .doc)': 'اختر ملفاً (.pdf, .doc)',
    'Nouveau mot de passe': 'كلمة المرور الجديدة',
    'Nouveau mot de passe (optionnel)': 'كلمة المرور الجديدة (اختياري)',
    'NOUVEAU MOT DE PASSE (OPTIONNEL)': 'كلمة المرور الجديدة (اختياري)',
    'NOUVEAU MOT DE PASSE (LAISSER VIDE SI INCHANGÉ)':
        'كلمة المرور الجديدة (اتركه فارغاً إن لم يتغير)',
    'Laisser vide pour ne pas modifier': 'اتركه فارغاً لعدم التغيير',
    'Photo de profil': 'صورة الملف الشخصي',
    'Prenez une photo ou choisissez-en une dans votre galerie':
        'التقط صورة أو اختر واحدة من معرض الصور',
    'Prendre une photo': 'التقاط صورة',
    'Appareil photo': 'الكاميرا',
    'Galerie': 'المعرض',
    'Galerie photo': 'معرض الصور',
    'Galerie photos': 'معرض الصور',
    'Choisir depuis la galerie': 'اختيار من المعرض',
    'Ajouter une image depuis la galerie': 'إضافة صورة من المعرض',
    'Modifier ou ajouter une photo': 'تعديل أو إضافة صورة',
    'Modifier la localisation': 'تعديل الموقع الجغرافي',
    'Modifier GPS': 'تعديل GPS',
    'Bloquer GPS': 'قفل GPS',
    'Ajustez l\'emplacement de votre officine': 'اضبط الموقع الجغرافي لصيدليتك',
    'Touchez la carte ou glissez le repère pour ajuster la position exacte de votre pharmacie.':
        'المس الخريطة أو اسحب العلامة لضبط الموقع الدقيق لصيدليتك.',
    'Touchez la carte ou faites glisser le marqueur pour définir l\'emplacement exact.':
        'المس الخريطة أو اسحب العلامة لتحديد الموقع الدقيق.',
    'Enregistrer cette position': 'حفظ هذا الموقع',
    'Latitude *': 'خط العرض (Latitude) *',
    'Longitude *': 'خط الطول (Longitude) *',
    'Supprimer mon compte': 'حذف حسابي',
    'Supprimer le compte': 'حذف الحساب',
    'Suppression de compte': 'حذف الحساب',
    'SUPPRESSION DE COMPTE': 'حذف الحساب',
    'Êtes-vous sûr de vouloir supprimer votre compte ?':
        'هل أنت متأكد من رغبتك في حذف حسابك ؟',
    'Êtes-vous sûr de vouloir supprimer votre compte ? Cette action est irréversible.':
        'هل أنت متأكد من رغبتك في حذف حسابك ؟ هذا الإجراء لا يمكن التراجع عنه.',
    'Êtes-vous sûr de vouloir vous déconnecter ?':
        'هل أنت متأكد من رغبتك في تسجيل الخروج ؟',
    'Êtes-vous sûr ?': 'هل أنت متأكد ؟',
    'Confirmation': 'تأكيد',

    // ─── ADMIN CRUD SCREENS (ACTUALITÉS, ANNONCES, CATÉGORIES, THÈMES, SERVICES, TB GARDES, USERS) ───
    'Nouvelle actualité': 'مستجد جديد',
    'Ajouter une actualité': 'إضافة مستجد',
    'Modifier l\'actualité': 'تعديل المستجد',
    'Détails de l\'actualité': 'تفاصيل المستجد',
    'Publier l\'actualité': 'نشر المستجد',
    'Activer l\'actualité': 'تفعيل المستجد',
    'Désactiver l\'actualité': 'تعطيل المستجد',
    'Titre de l\'actualité *': 'عنوان المستجد *',
    'Détails et contenu de l\'actualité...': 'تفاصيل ومحتوى المستجد...',
    'Rechercher une actualité...': 'ابحث عن مستجد...',
    'Rechercher une actualité.': 'ابحث عن مستجد...',
    'Aucune actualité trouvée': 'لم يتم العثور على أي مستجد',
    'Restez informé des dernières nouvelles': 'ابقَ على اطلاع بآخر المستجدات',
    'Continuez à vous informer': 'واصل الاطلاع على المستجدات',
    'Lire la suite': 'اقرأ المزيد',
    'Cliquez sur le bouton pour publier une nouvelle actualité.':
        'اضغط على الزر لنشر مستجد جديد.',
    'Ajouter une annonce': 'إضافة إعلان',
    'Ajouter l\'annonce': 'إضافة الإعلان',
    'Modifier l\'annonce': 'تعديل الإعلان',
    'Postuler': 'تقديم ترشح',
    'Postuler à l\'annonce': 'التقدم للإعلان',
    'Titre de l\'annonce...': 'عنوان الإعلان...',
    'Détails et contenu de l\'annonce...': 'تفاصيل ومحتوى الإعلان...',
    'Email de contact *': 'البريد الإلكتروني للتواصل *',
    'Image de l\'annonce': 'صورة الإعلان',
    'Image de couverture': 'صورة الغلاف',
    'Ajouter une image': 'إضافة صورة',
    'Changer l\'image': 'تغيير الصورة',
    'Changer l\'image jointe': 'تغيير الصورة المرفقة',
    'CHOISIR UNE NOUVELLE IMAGE': 'اختيار صورة جديدة',
    'NOUVELLE IMAGE SÉLECTIONNÉE': 'تم اختيار صورة جديدة',
    'IMAGE(S) ACTUELLE(S)': 'الصور الحالية',
    'Enregistrer cette image': 'حفظ هذه الصورة',
    'Uploader une vidéo (Optionnel)': 'تحميل فيديو (اختياري)',
    'Sélectionner une vidéo depuis la galerie': 'اختيار فيديو من المعرض',
    'Vidéo': 'فيديو',
    'Pas de média': 'لا توجد وسائط',
    'Aucune annonce disponible': 'لا يوجد أي إعلان متاح',
    'Aucune annonce enregistrée': 'لا يوجد أي إعلان مسجل',
    'Rechercher une annonce par titre, email...':
        'ابحث عن إعلان بالعنوان أو البريد الإلكتروني...',
    'Rechercher une annonce, un lieu...': 'ابحث عن إعلان أو مكان...',
    'Revenez bientôt pour découvrir les nouvelles offres de remplacement et d\'emploi.':
        'عد قريباً لاكتشاف عروض التعويض والعمل الجديدة.',
    'Ajouter une catégorie': 'إضافة فئة',
    'Modifier une catégorie': 'تعديل الفئة',
    'Enregistrer la catégorie': 'حفظ الفئة',
    'Activer la catégorie': 'تفعيل الفئة',
    'Désactiver la catégorie': 'تعطيل الفئة',
    'Nom de la catégorie *': 'اسم الفئة *',
    'Rechercher une catégorie...': 'ابحث عن فئة...',
    'Aucune catégorie trouvée': 'لم يتم العثور على أي فئة',
    'Ajouter un thème': 'إضافة موضوع',
    'Ajouter le thème': 'إضافة الموضوع',
    'Modifier le thème': 'تعديل الموضوع',
    'Activer le thème': 'تفعيل الموضوع',
    'Désactiver le thème': 'تعطيل الموضوع',
    'Nom du thème *': 'اسم الموضوع *',
    'Sélectionner un thème': 'اختر موضوعاً',
    'Sélectionner un thème (Optionnel)': 'اختر موضوعاً (اختياري)',
    'Rechercher un thème...': 'ابحث عن موضوع...',
    'Aucun thème': 'لا يوجد موضوع',
    'Aucun thème trouvé': 'لم يتم العثور على أي موضوع',
    'Cliquez sur le bouton pour ajouter un nouveau thème.':
        'اضغط على الزر لإضافة موضوع جديد.',
    'Ajouter un service': 'إضافة خدمة',
    'Modifier un service': 'تعديل الخدمة',
    'Enregistrer le service': 'حفظ الخدمة',
    'Activer le service': 'تفعيل الخدمة',
    'Désactiver le service': 'تعطيل الخدمة',
    'Nom du service *': 'اسم الخدمة *',
    'Rechercher un service...': 'ابحث عن خدمة...',
    'Aucun service trouvé': 'لم يتم العثور على أي خدمة',
    'Aucun service enregistré': 'لا توجد أي خدمة مسجلة',
    'Ajouter un TB de garde': 'إضافة جدول مناوبة',
    'Modifier le TB de garde': 'تعديل جدول المناوبة',
    'Enregistrer le TB de garde': 'حفظ جدول المناوبة',
    'Activer le TB de garde': 'تفعيل جدول المناوبة',
    'Désactiver le TB de garde': 'تعطيل جدول المناوبة',
    'Nom du TB de garde *': 'اسم جدول المناوبة *',
    'Aucun TB de garde trouvé': 'لم يتم العثور على أي جدول مناوبة',
    'Aucun TB de garde enregistré': 'لا يوجد أي جدول مناوبة مسجل',
    'Ajouter une année': 'إضافة سنة',
    'Modifier l\'année': 'تعديل السنة',
    'Enregistrer l\'année': 'حفظ السنة',
    'Supprimer l\'année': 'حذف السنة',
    'Année (ex: 2026) *': 'السنة (مثال: 2026) *',
    'Année *': 'السنة *',
    'Année active en cours : ': 'السنة النشطة حالياً : ',
    'Active (Sélectionnée)': 'نشطة (محددة)',
    'Définir comme active': 'تعيين كنشطة',
    'Rechercher une année...': 'ابحث عن سنة...',
    'Aucune année trouvée': 'لم يتم العثور على أي سنة',
    'Aucune année enregistrée': 'لا توجد أي سنة مسجلة',
    'Ajouter un utilisateur': 'إضافة مستخدم',
    'Modifier l\'utilisateur': 'تعديل المستخدم',
    'Enregistrer l\'utilisateur': 'حفظ المستخدم',
    'Détails de l\'utilisateur': 'تفاصيل المستخدم',
    'Modifier la pharmacie': 'تعديل الصيدلية',
    'Rôle *': 'الدور *',
    'Rechercher (nom, email, CNOPT, tél...)':
        'ابحث (الاسم، البريد، رقم CNOPT، الهاتف...)',
    'Aucun utilisateur trouvé': 'لم يتم العثور على أي مستخدم',
    'Nom / Titre *': 'الاسم / العنوان *',
    'Nom du jour *': 'اسم اليوم *',
    'Date *': 'التاريخ *',
    'Date': 'التاريخ',
    'DATE': 'التاريخ',
    'Description': 'الوصف',
    'Description *': 'الوصف *',
    'DÉSIGNATION': 'التسمية',
    'État': 'الحالة',
    'Consulter la procédure': 'عرض الإجراء',
    'Détails de la procédure': 'تفاصيل الإجراء',
    'Aucune procédure disponible pour le moment.':
        'لا يوجد أي إجراء متاح حالياً.',

    // ─── LOADING, EMPTY & TOAST MESSAGES ───
    'Chargement...': 'جاري التحميل...',
    'Veuillez patienter...': 'يرجى الانتظار...',
    'Actualisation...': 'جاري التحديث...',
    'Enregistrement...': 'جاري الحفظ...',
    'Enregistrement.': 'جاري الحفظ...',
    'Enregistrement en cours...': 'جاري الحفظ...',
    'Importation en cours...': 'جاري الاستيراد...',
    'Téléversement en cours.': 'جاري الرفع...',
    'Analyse en cours.': 'جاري التحليل...',
    'Initialisation de la caméra...': 'جاري تشغيل الكاميرا...',
    'Chargement de la vidéo...': 'جاري تحميل الفيديو...',
    'Chargement de la vidéo.': 'جاري تحميل الفيديو...',
    'Chargement du document PDF...': 'جاري تحميل ملف PDF...',
    'Chargement du formulaire...': 'جاري تحميل الاستمارة...',
    'Chargement des données...': 'جاري تحميل البيانات...',
    'Chargement des actualités.': 'جاري تحميل المستجدات...',
    'Chargement des années...': 'جاري تحميل السنوات...',
    'Chargement des catégories...': 'جاري تحميل الفئات...',
    'Chargement des congés...': 'جاري تحميل الإجازات...',
    'Chargement des demandes.': 'جاري تحميل الطلبات...',
    'Chargement des détails de garde...': 'جاري تحميل تفاصيل المناوبة...',
    'Chargement de la semaine de garde...': 'جاري تحميل أسبوع المناوبة...',
    'Chargement des discussions...': 'جاري تحميل المحادثات...',
    'Chargement des messages...': 'جاري تحميل الرسائل...',
    'Chargement des horaires...': 'جاري تحميل التوقيت...',
    'Chargement des jours fériés...': 'جاري تحميل أيام الأعياد...',
    'Chargement des médicaments.': 'جاري تحميل الأدوية...',
    'Chargement des options...': 'جاري تحميل الخيارات...',
    'Chargement des procédures...': 'جاري تحميل الإجراءات...',
    'Chargement des services...': 'جاري تحميل الخدمات...',
    'Chargement des services.': 'جاري تحميل الخدمات...',
    'Chargement des TB de garde...': 'جاري تحميل جداول المناوبة...',
    'Chargement des utilisateurs...': 'جاري تحميل المستخدمين...',
    'Chargement des zones.': 'جاري تحميل المناطق...',
    'Aucune donnée disponible': 'لا توجد بيانات متاحة',
    'Aucune donnée disponible.': 'لا توجد بيانات متاحة.',
    'Aucune donnée à exporter': 'لا توجد بيانات للتصدير',
    'Aucun élément disponible': 'لا يوجد أي عنصر متاح',
    'Aucun résultat trouvé': 'لم يتم العثور على أي نتيجة',
    'Aucun résultat correspondant': 'لا توجد نتائج مطابقة',
    'Aucun gouvernorat trouvé': 'لم يتم العثور على أي ولاية',
    'Aucun jour férié trouvé': 'لم يتم العثور على أي يوم عيد',
    'Aucune zone disponible.': 'لا توجد أي منطقة متاحة.',
    'Aucune image disponible.': 'لا توجد صورة متاحة.',
    'Aucune description fournie.': 'لم يتم تقديم أي وصف.',
    'Essayez de modifier votre recherche': 'جرب تعديل بحثك',
    'Essayez de modifier votre recherche ou vos filtres.':
        'جرب تعديل بحثك أو عوامل التصفية.',
    'Essayez de modifier vos filtres de recherche.': 'جرب تعديل عوامل التصفية.',
    'Non renseigné': 'غير محدد',
    'Non renseignée': 'غير محددة',
    'Non défini': 'غير محدد',
    'Sans titre': 'بدون عنوان',
    'Adresse non spécifiée': 'العنوان غير محدد',
    'Date non spécifiée': 'التاريخ غير محددة',
    'Zone non spécifiée': 'المنطقة غير محددة',
    'Pharmacie non renseignée': 'الصيدلية غير محددة',
    'Pharmacien non disponible': 'الصيدلي غير متوفر',
    'Profil actualisé avec succès': 'تم تحديث الملف الشخصي بنجاح',
    'Informations mises à jour avec succès !': 'تم تحديث المعلومات بنجاح !',
    'Photo de profil mise à jour avec succès !':
        'تم تحديث صورة الملف الشخصي بنجاح !',
    'Photo de profil mise à jour': 'تم تحديث صورة الملف الشخصي',
    'Photo de profil supprimée avec succès.': 'تم حذف صورة الملف الشخصي بنجاح.',
    'Services mis à jour avec succès !': 'تم تحديث الخدمات بنجاح !',
    'Coordonnées GPS mises à jour avec succès !':
        'تم تحديث إحداثيات GPS بنجاح !',
    'Demande de congé transmise avec succès !': 'تم إرسال طلب الإجازة بنجاح !',
    'Demande de congé modifiée avec succès !': 'تم تعديل طلب الإجازة بنجاح !',
    'Demande mise à jour avec succès !': 'تم تحديث الطلب بنجاح !',
    'Congé validé avec succès': 'تمت المصادقة على الإجازة بنجاح',
    'Congé refusé avec succès': 'تم رفض الإجازة بنجاح',
    'Dispensation enregistrée avec succès !': 'تم تسجيل صرف الدواء بنجاح !',
    'Disponibilité diffusée avec succès !': 'تم نشر التوفر بنجاح !',
    'Demande diffusée avec succès !': 'تم نشر الطلب بنجاح !',
    'Médicament ajouté à la liste !': 'تمت إضافة الدواء إلى القائمة !',
    'Insertion avec succès': 'تمت الإضافة بنجاح',
    'Modification avec succès': 'تم التعديل بنجاح',
    'Modification réussie': 'تم التعديل بنجاح',
    'Modifié avec succès': 'تم التعديل بنجاح',
    'Activation avec succès': 'تم التفعيل بنجاح',
    'Désactivation avec succès': 'تم التعطيل بنجاح',
    'Données actualisées avec succès': 'تم تحديث البيانات بنجاح',
    'Données supprimées avec succès': 'تم حذف البيانات بنجاح',
    'Liste actualisée avec succès': 'تم تحديث القائمة بنجاح',
    'Lignes de garde enregistrées avec succès': 'تم حفظ أسطر المناوبة بنجاح',
    'Lignes de garde (jours fériés) enregistrées avec succès':
        'تم حفظ أسطر المناوبة (الأعياد) بنجاح',
    'Importation du fichier Excel avec succès': 'تم استيراد ملف إكسل بنجاح',
    'Exportation Excel préparée avec succès !': 'تم تحضير تصدير إكسل بنجاح !',
    'Ligne ajoutée': 'تمت إضافة السطر',
    'Ligne ajoutée au tableau': 'تمت إضافة السطر إلى الجدول',
    'Une erreur est survenue': 'حدث خطأ ما',
    'Erreur lors de la mise à jour': 'حدث خطأ أثناء التحديث',
    'Erreur lors de l\'enregistrement': 'حدث خطأ أثناء الحفظ',
    'Erreur lors de la suppression': 'حدث خطأ أثناء الحذف',
    'Erreur lors de l\'ouverture du PDF': 'حدث خطأ أثناء فتح ملف PDF',
    'Impossible de charger les discussions': 'تعذر تحميل المحادثات',
    'Erreur réseau': 'خطأ في الشبكة',
    'Problème de connexion': 'مشكلة في الاتصال',
    'Veuillez vérifier votre connexion Internet et réessayer.':
        'يرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى.',
    'Veuillez renseigner votre login et mot de passe.':
        'يرجى إدخال معرف الدخول وكلمة المرور.',
    'Login ou mot de passe incorrect.': 'معرف الدخول أو كلمة المرور غير صحيحة.',
    'Vérifier votre Login et Mot de passe !':
        'تثبت من معرف الدخول وكلمة المرور !',
    'Inscription réussie ! Vous pouvez maintenant vous connecter.':
        'تم التسجيل بنجاح ! يمكنك الآن تسجيل الدخول.',
    'Lien de réinitialisation envoyé avec succès !':
        'تم إرسال رابط إعادة التعيين بنجاح !',
    'Mise à jour disponible !': 'تحديث جديد متاح !',
    'Autorisation caméra requise': 'مطلوب إذن الكاميرا',
    'Autoriser la caméra': 'السماح للكاميرا',
    'Ouvrir les paramètres': 'فتح الإعدادات',
    'Couper le son': 'كتم الصوت',
    'Activer le son': 'تفعيل الصوت',
    'Sélectionner la date': 'اختر التاريخ',
    'Réinitialiser la sélection': 'إعادة تعيين الاختيار',
    'Activer': 'تفعيل',
    'Actifs': 'نشطة',
    'Admins': 'المشرفون',
    'Patients': 'المرضى',
    'Pharmaciens': 'الصيادلة',
    'Adresse': 'العنوان',
    'ADRESSE': 'العنوان',
    'Nom': 'الاسم',
    'Nom :': 'الاسم :',
    'Nouveau': 'جديد',
    'Total': 'الإجمالي',
    'Imprimer': 'طباعة',
    'Informations': 'المعلومات',
    'Localisation': 'الموقع الجغرافي',
    'LOCALISATION': 'الموقع الجغرافي',
    'Localisation en cours...': 'جاري تحديد الموقع...',
    'Document': 'الوثيقة',
    'Document :': 'الوثيقة :',
    'Document associé :': 'الوثيقة المرتبطة :',
    'Document sélectionné': 'تم اختيار الوثيقة',
    'Documents professionnels': 'الوثائق المهنية',
    'Photo sélectionnée': 'تم اختيار الصورة',
    'Identifiant Enregistrement': 'معرف التسجيل',
    'Date de rectification :': 'تاريخ التعديل :',
    'Année active en cours :': 'السنة النشطة حالياً :',
    'Développée par le': 'تم تطويره من طرف',
    'au service des citoyens': 'في خدمة المواطنين',
    'Vous avez déjà un compte ?': 'لديك حساب بالفعل ؟',
    'ORDRE • HONNEUR • UNION': 'نظام • شرف • اتحاد',
    'Ibn Jezzar — Assistant IA': 'ابن الجزار — المساعد الذكي',
    'Aucun patient trouvé avec ce numéro.':
        'لم يتم العثور على أي مريض بهذا الرقم.',
    'Chargement des actualités...': 'جاري تحميل المستجدات...',
    'Analyse en cours...': 'جاري التحليل...',
    'Impossible de charger la vidéo': 'تعذر تحميل الفيديو',
    'Rechercher pharmacie...': 'ابحث عن صيدلية...',
    'Rechercher un médicament...': 'ابحث عن دواء...',
    'Rechercher un traitement...': 'ابحث عن علاج...',
    'Rechercher une zone (ex: La Marsa, Manar...)':
        'ابحث عن منطقة (مثال: المرسى، المنار...)',
    'Réessayez avec une autre photo ou un meilleur éclairage.':
        'حاول مرة أخرى بصورة أخرى أو إضاءة أفضل.',
    '⚠️ Limite de scans atteinte (3 max / jour)':
        '⚠️ تم بلوغ الحد الأقصى للمسح (3 كحد أقصى / يوم)',
    'Limite de scans atteinte (3 max / jour)':
        'تم بلوغ الحد الأقصى للمسح (3 كحد أقصى / يوم)',
    'Vous avez atteint votre quota maximal de 3 scans pour aujourd\'hui.':
        'لقد بلغت الحد الأقصى المسموح به وهو 3 عمليات مسح لهذا اليوم.',
    'Cette limite de 3 scans par jour et par utilisateur permet d\'optimiser le service.':
        'يسمح هذا الحد (3 عمليات مسح يومياً لكل مستخدم) بتحسين جودة الخدمة.',
    'Quota journalier atteint (3/3)': 'تم استنفاد الحصة اليومية (3/3)',
    'Veuillez réessayer demain.': 'يرجى المحاولة مرة أخرى غداً.',
    'Vous avez atteint votre limite de 3 scans par jour. Réessayez demain.':
        'لقد بلغت الحد الأقصى وهو 3 عمليات مسح في اليوم. حاول مرة أخرى غداً.',
    'Êtes-vous sûr de vouloir supprimer cette demande de congé ?':
        'هل أنت متأكد من رغبتك في حذف طلب الإجازة هذا ؟',
    'Êtes-vous sûr de vouloir supprimer cette garde (jours fériés) ?':
        'هل أنت متأكد من رغبتك في حذف هذه المناوبة (أيام الأعياد) ؟',
    'Scannez la boîte pour notices et posologie': 'امسح العلبة لمعرفة الإرشادات والجرعات',
    'Dossier médical & carte': 'الملف الطبي وبطاقة العلاج',
    'Suivi & prises du jour': 'متابعة الأدوية والجرعات',
    'Ordonnances & consultations': 'الوصفات والسجل الطبي',
    'Conseils & fiches santé': 'نصائح وإرشادات صحية',
    'Ex: 1er jour Aïd El Fitr, Fête du travail...':
        'مثال: أول أيام عيد الفطر، عيد الشغل...',
    'Ex: Campagne de vaccination...': 'مثال: حملة تلقيح...',
    'Ex: CARDIOLOGIE, PÉDIATRIE...': 'مثال: أمراض القلب، طب الأطفال...',
    'Ex: CITÉ EL KHADRA, LA MARSA...': 'مثال: حي الخضراء، المرسى...',
    'Ex: INDUSTRIE, OFFICINE, ORDRE...': 'مثال: صناعة، صيدلية، هيئة...',
    'Menu': 'القائمة',
    'ORDRE': 'الهيئة',
    'Ordre': 'الهيئة',
    'L\'ORDRE': 'الهيئة',
    'L\'Ordre': 'الهيئة',
    'OFFICINE': 'الصيدلية',
    'Officine': 'الصيدلية',
    'L\'OFFICINE': 'الصيدلية',
    'L\'Officine': 'الصيدلية',
    'Login': 'تسجيل الدخول',
    'Une nouvelle version d\'Apothicare est disponible sur le store avec des améliorations de sécurité, de navigation et de nouvelles fonctionnalités.':
        'يتوفر إصدار جديد من Apothicare على المتجر يتضمن تحسينات في الأمان والتصفح وميزات جديدة.',
    'Vous pouvez modifier le nombre de fois par jour et le nombre de jours selon votre prescription.':
        'يمكنك تعديل عدد المرات في اليوم وعدد الأيام حسب وصفتك الطبية.',
    'Vous êtes déjà sous ce traitement dans cette période !':
        'أنت بالفعل تتناول هذا العلاج خلال هذه الفترة !',
    'Alerte : plusieurs spécialités avec la même DCI':
        'تنبيه : عدة أدوية تحتوي على نفس المادة الفعالة (DCI)',
    'Plusieurs spécialités avec la même DCI':
        'عدة أدوية تحتوي على نفس المادة الفعالة (DCI)',
    'Demandez conseil à votre pharmacien avant de cumuler plusieurs spécialités ayant le même principe actif.':
        'استشر الصيدلي قبل الجمع بين عدة أدوية تحتوي على نفس المادة الفعالة.',
    'Continuer quand même': 'المتابعة على أي حال',
    'Le produit scanné ne correspond pas à un médicament':
        'المنتج الممسوح لا يطابق أي دواء',
    'Mode hors-ligne • Données en cache': 'الوضع غير المتصل • بيانات محفوظة',
    'Mode hors-ligne : données en cache affichées':
        'الوضع غير المتصل : تم عرض البيانات المحفوظة',
    'Alarme Apothicare': 'منبه أبوتيكير',
    'Heures de rappel personnalisées': 'أوقات التذكير المخصصة',
    'Ajouter une heure': 'إضافة وقت',
    'Tester l\'alarme': 'تجربة المنبه',
    'Alarme Apothicare enregistrée !': 'تم حفظ منبه أبوتيكير !',
    'Alarme désactivée pour ce traitement': 'تم إيقاف المنبه لهذا العلاج',
    'Alarme désactivée': 'المنبه متوقف',
    'Personnaliser': 'تخصيص',
    'Choisir l\'heure': 'اختيار الوقت',
    'Comment le prendre': 'كيفية تناوله',
    'Aucune image disponible pour ce médicament':
        'لا توجد صورة متاحة لهذا الدواء',
    'Aucune vidéo associée à ce médicament pour le moment':
        'لا يوجد فيديو مرتبط بهذا الدواء حالياً',
    'Aucun fichier RCP disponible pour ce médicament pour le moment':
        'لا يوجد ملف RCP متاح لهذا الدواء حالياً',
    'Impossible d\'ouvrir le fichier RCP PDF':
        'تعذر فتح ملف RCP PDF',
    'Il faut toujours vérifier avec votre médecin et votre pharmacien.':
        'يجب دائماً التحقق مع طبيبك والصيدلي.',

    // ─── GOUVERNORATS DE TUNISIE (24 GOUVERNORATS) ───
    'TUNIS': 'تونس',
    'Tunis': 'تونس',
    'ARIANA': 'أريانة',
    'Ariana': 'أريانة',
    'BEN AROUS': 'بن عروس',
    'Ben Arous': 'بن عروس',
    'MANOUBA': 'منوبة',
    'LA MANOUBA': 'منوبة',
    'Manouba': 'منوبة',
    'La Manouba': 'منوبة',
    'NABEUL': 'نابل',
    'Nabeul': 'نابل',
    'ZAGHOUAN': 'زغوان',
    'Zaghouan': 'زغوان',
    'BIZERTE': 'بنزرت',
    'Bizerte': 'بنزرت',
    'BEJA': 'باجة',
    'BÉJA': 'باجة',
    'Beja': 'باجة',
    'Béja': 'باجة',
    'JENDOUBA': 'جندوبة',
    'Jendouba': 'جندوبة',
    'KEF': 'الكاف',
    'LE KEF': 'الكاف',
    'EL KEF': 'الكاف',
    'Kef': 'الكاف',
    'Le Kef': 'الكاف',
    'El Kef': 'الكاف',
    'SILIANA': 'سليانة',
    'Siliana': 'سليانة',
    'SOUSSE': 'سوسة',
    'Sousse': 'سوسة',
    'MONASTIR': 'المنستير',
    'Monastir': 'المنستير',
    'MAHDIA': 'المهدية',
    'Mahdia': 'المهدية',
    'SFAX': 'صفاقس',
    'Sfax': 'صفاقس',
    'KAIROUAN': 'القيروان',
    'Kairouan': 'القيروان',
    'KASSERINE': 'القصرين',
    'Kasserine': 'القصرين',
    'SIDI BOUZID': 'سيدي بوزيد',
    'Sidi Bouzid': 'سيدي بوزيد',
    'GABES': 'قابس',
    'GABÈS': 'قابس',
    'Gabes': 'قابس',
    'Gabès': 'قابس',
    'MEDENINE': 'مدنين',
    'MÉDENINE': 'مدنين',
    'Medenine': 'مدنين',
    'Médenine': 'مدنين',
    'TATAOUINE': 'تطاوين',
    'Tataouine': 'تطاوين',
    'GAFSA': 'قفصة',
    'Gafsa': 'قفصة',
    'TOZEUR': 'توزر',
    'Tozeur': 'توزر',
    'KEBILI': 'قبلي',
    'KÉBILI': 'قبلي',
    'Kebili': 'قبلي',
    'Kébili': 'قبلي',
  };
}
