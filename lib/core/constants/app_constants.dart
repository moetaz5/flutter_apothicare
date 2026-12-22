class AppConstants {
  // Base URLs - Configuration serveur hébergé (Active)
  static const String frontBaseUrl = 'https://www.apothicare.tn/';
  static const String backBaseUrl = 'https://www.apothicare.tn/';

  // Base URLs - Configuration serveur local (commentée)
  // static const String frontBaseUrl = 'http://192.168.100.44:4008/';
  // static const String backBaseUrl = 'http://192.168.100.44:4008/';

  // API Keys
  static const String apiKey = 'AIzaSyCouk0OQNVCbuxgDSQAC2C5xi7jF93Zus8';
  static const String recaptchaSiteKey = '6LcVUSgsAAAAANgUbw1VGvoq-ZxUBKf5LFBLFiSb';
  static const String secureKey = 'ApothicareSecureKey2026';
  static const String gardeApiToken =
      '76656eb7a728dc5272e048f828f6a74a4f4e913b3b075d49bdf922a6a3203a76';
  static const String googleClientId =
      '548867478787-tmfmjjjuu0g6r74dce3i5r3313gb9ksp.apps.googleusercontent.com';
  static const String googleRedirectUri =
      'https://e-pharmacie-47ea8.firebaseapp.com/__/auth/handler';
  static const String appleClientId = 'tn.apothicare.web';
  static const String appleRedirectUri =
      'https://e-pharmacie-47ea8.firebaseapp.com/__/auth/handler';

  // Role IDs
  static const int roleAdmin = 1;
  static const int rolePharmacien = 2;
  static const int rolePatient = 3;
  static const int roleIndustrie = 6;
  static const int roleJeunePharmacie = 7;
  static const int roleEmploye = 8;

  // Storage Keys
  static const String tokenKey = 'x-access-token';
  static const String userKey = 'connectedUser';
  static const String rememberMeKey = 'remember_me';
}
