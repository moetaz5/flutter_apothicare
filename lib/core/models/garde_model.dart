import '../providers/locale_provider.dart';
import '../utils/crypto_helper.dart';

class GardeModel {
  final int? id;
  final String? _nomPharmacie;
  final String? nomPharmacieAr;
  final String? _adresse;
  final String? adresseAr;
  final String? tel;
  final double? lat;
  final double? lng;
  final String? typeGarde; // 'Jour' / 'Nuit'
  final String? heureDebut;
  final String? heureFin;
  final String? dateGarde;
  final double? distanceInKm;
  final bool? isOpen;

  final String? tva;
  final String? rawCode;
  final String? gouvernorat;
  final List<String> services;
  final bool hasInjection;
  final bool hasVeterinaire;
  final bool detailsLoaded;

  GardeModel({
    this.id,
    String? nomPharmacie,
    this.nomPharmacieAr,
    String? adresse,
    this.adresseAr,
    this.tel,
    this.lat,
    this.lng,
    this.typeGarde,
    this.heureDebut,
    this.heureFin,
    this.dateGarde,
    this.distanceInKm,
    this.isOpen,
    this.tva,
    this.rawCode,
    this.gouvernorat,
    this.services = const [],
    this.hasInjection = false,
    this.hasVeterinaire = false,
    this.detailsLoaded = false,
  })  : _nomPharmacie = nomPharmacie,
        _adresse = adresse;

  /// Raw French pharmacy name (used for crypto code generation & fallback)
  String? get nomPharmacieFr => _nomPharmacie;

  /// Raw French address (used for gouvernorat detection & fallback)
  String? get adresseFr => _adresse;

  /// Automatically returns `nom_ar` when Arabic locale is active (if non-empty), else French `nom`
  String? get nomPharmacie {
    if (LocaleProvider.isArabicGlobal &&
        nomPharmacieAr != null &&
        nomPharmacieAr!.trim().isNotEmpty) {
      return nomPharmacieAr!.trim();
    }
    return _nomPharmacie;
  }

  /// Automatically returns `adresse_ar` when Arabic locale is active (if non-empty), else French `adresse`
  String? get adresse {
    if (LocaleProvider.isArabicGlobal &&
        adresseAr != null &&
        adresseAr!.trim().isNotEmpty) {
      return adresseAr!.trim();
    }
    return _adresse;
  }

  factory GardeModel.fromJson(Map<String, dynamic> json) {
    int? resolvedId = json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '');
    String? resolvedTva = json['tva']?.toString();
    String? resolvedName = (json['name'] ?? json['nom'] ?? json['nom_pharmacie'] ?? json['pharmacie'] ?? json['user_nom'])?.toString();
    String? resolvedNameAr = (json['nom_ar'] ?? json['nomAr'] ?? json['pharmacie_ar'] ?? json['user_nom_ar'])?.toString();
    String? resolvedAdresseAr = (json['adresse_ar'] ?? json['adresseAr'])?.toString();

    if (json['user'] is Map) {
      final uMap = json['user'] as Map;
      resolvedName ??= uMap['nom']?.toString();
      resolvedNameAr ??= (uMap['nom_ar'] ?? uMap['nomAr'])?.toString();
      resolvedAdresseAr ??= (uMap['adresse_ar'] ?? uMap['adresseAr'])?.toString();
    }

    // Check if encrypted 'code' is provided (e.g. from getGardesForPatient)
    final codeStr = json['code']?.toString();
    if (codeStr != null && codeStr.isNotEmpty) {
      final decrypted = CryptoHelper.decryptCryptoJS(codeStr);
      if (decrypted != null && decrypted.isNotEmpty) {
        final parts = decrypted.split('-');
        if (parts.isNotEmpty && parts[0].isNotEmpty) {
          resolvedId ??= int.tryParse(parts[0]);
        }
        if (parts.length > 1 && parts[1].isNotEmpty) {
          resolvedTva ??= parts[1];
        }
        if (parts.length >= 3) {
          final extractedName = parts.sublist(2).join('-').trim();
          if (extractedName.isNotEmpty) {
            resolvedName = extractedName;
          }
        }
      }
    }

    final parsedSvc = parseServicesFromData(json);

    String? gouvNom;
    if (json['top_gouvernorat'] is Map) {
      gouvNom = json['top_gouvernorat']['nom']?.toString();
    } else if (json['gouvernorat'] is Map) {
      gouvNom = json['gouvernorat']['nom']?.toString();
    } else {
      gouvNom = json['gouvernorat_nom']?.toString() ??
          json['nom_gouvernorat']?.toString() ??
          json['gouvernorat']?.toString();
    }

    return GardeModel(
      id: resolvedId,
      nomPharmacie: (resolvedName != null && resolvedName.trim().isNotEmpty) ? resolvedName.trim() : 'Pharmacie',
      nomPharmacieAr: (resolvedNameAr != null && resolvedNameAr.trim().isNotEmpty) ? resolvedNameAr.trim() : null,
      adresse: (json['adresse'] ?? json['address'] ?? json['rue'])?.toString() ?? '',
      adresseAr: (resolvedAdresseAr != null && resolvedAdresseAr.trim().isNotEmpty) ? resolvedAdresseAr.trim() : null,
      tel: (json['tel1'] ?? json['tel'] ?? json['telephone'] ?? json['phone'])?.toString() ?? '',
      lat: json['lat'] != null ? double.tryParse(json['lat'].toString()) : null,
      lng: json['lng'] != null ? double.tryParse(json['lng'].toString()) : null,
      typeGarde: (json['type_garde'] ?? (json['is_nuit'] == true || json['id_type'] == 2 ? 'Nuit' : 'Jour'))?.toString() ?? 'Jour',
      heureDebut: json['heure_debut']?.toString() ?? '',
      heureFin: json['heure_fin']?.toString() ?? '',
      dateGarde: json['date']?.toString() ?? '',
      isOpen: json['is_open'] == true || json['status'] == 1 || json['ouvert'] == true || true,
      tva: resolvedTva ?? '',
      rawCode: codeStr,
      gouvernorat: gouvNom,
      services: parsedSvc.services,
      hasInjection: parsedSvc.hasInjection,
      hasVeterinaire: parsedSvc.hasVeterinaire,
      detailsLoaded: parsedSvc.hasRawServices,
    );
  }

  static bool _matchesInjection(String text, [String? id]) {
    if (id == '1') return true;
    final lower = text.toLowerCase();
    return lower.contains('injection') || lower.contains('حقن');
  }

  static bool _matchesVeterinaire(String text, [String? id]) {
    if (id == '4') return true;
    final lower = text.toLowerCase();
    return lower.contains('vétérinaire') ||
        lower.contains('veterinaire') ||
        lower.contains('vét') ||
        lower.contains('vet') ||
        lower.contains('بيطر');
  }

  static ({
    List<String> services,
    bool hasInjection,
    bool hasVeterinaire,
    bool hasRawServices,
  }) parseServicesFromData(Map<dynamic, dynamic> json) {
    final List<String> parsedServices = [];
    final Set<String> seenLower = {};
    bool resolvedHasInjection = false;
    bool resolvedHasVet = false;

    void addServiceName(String name) {
      final clean = name.trim();
      if (clean.isEmpty || clean.toLowerCase() == 'null') return;
      if (seenLower.add(clean.toLowerCase())) {
        parsedServices.add(clean);
      }
    }

    final nestedUser = json['user'] is Map ? json['user'] as Map : null;
    final rawServices = json['services'] ??
        json['user_services'] ??
        json['services_list'] ??
        json['service'] ??
        nestedUser?['services'] ??
        nestedUser?['user_services'];
    final bool hasRawServices = rawServices != null;

    if (rawServices is List) {
      for (final s in rawServices) {
        if (s is Map) {
          final nestedSrv = s['services'] is Map
              ? s['services'] as Map
              : (s['service'] is Map ? s['service'] as Map : null);
          final sNom = (s['nom'] ??
                  s['designation'] ??
                  s['name'] ??
                  s['libelle'] ??
                  nestedSrv?['nom'] ??
                  nestedSrv?['designation'] ??
                  nestedSrv?['name'])
              ?.toString()
              .trim() ??
              '';
          final sId = (s['id_service'] ?? s['id'] ?? nestedSrv?['id'])?.toString().trim() ?? '';
          addServiceName(sNom);
          if (_matchesInjection(sNom, sId)) resolvedHasInjection = true;
          if (_matchesVeterinaire(sNom, sId)) resolvedHasVet = true;
        } else if (s is int || s is String) {
          final str = s.toString().trim();
          addServiceName(str);
          if (_matchesInjection(str, str)) resolvedHasInjection = true;
          if (_matchesVeterinaire(str, str)) resolvedHasVet = true;
        }
      }
    } else if (rawServices is String && rawServices.trim().isNotEmpty) {
      final parts = rawServices.split(RegExp(r'[,;|]'));
      for (final p in parts) {
        final str = p.trim();
        addServiceName(str);
        if (_matchesInjection(str, str)) resolvedHasInjection = true;
        if (_matchesVeterinaire(str, str)) resolvedHasVet = true;
      }
    }

    if (json['has_injection'] == 1 ||
        json['has_injection'] == true ||
        json['injection'] == 1 ||
        json['injection'] == true) {
      resolvedHasInjection = true;
    }
    if (json['has_veterinaire'] == 1 ||
        json['has_veterinaire'] == true ||
        json['veterinaire'] == 1 ||
        json['veterinaire'] == true ||
        json['produit_vet'] == 1 ||
        json['produit_vet'] == true) {
      resolvedHasVet = true;
    }

    return (
      services: parsedServices,
      hasInjection: resolvedHasInjection,
      hasVeterinaire: resolvedHasVet,
      hasRawServices: hasRawServices,
    );
  }

  GardeModel copyWithDistance(double distance) {
    return GardeModel(
      id: id,
      nomPharmacie: _nomPharmacie,
      nomPharmacieAr: nomPharmacieAr,
      adresse: _adresse,
      adresseAr: adresseAr,
      tel: tel,
      lat: lat,
      lng: lng,
      typeGarde: typeGarde,
      heureDebut: heureDebut,
      heureFin: heureFin,
      dateGarde: dateGarde,
      distanceInKm: distance,
      isOpen: isOpen,
      tva: tva,
      rawCode: rawCode,
      gouvernorat: gouvernorat,
      services: services,
      hasInjection: hasInjection,
      hasVeterinaire: hasVeterinaire,
      detailsLoaded: detailsLoaded,
    );
  }

  GardeModel copyWithArabicDetails({
    String? nomAr,
    String? adresseAr,
    String? gouvernorat,
    String? tel,
    List<String>? services,
    bool? hasInjection,
    bool? hasVeterinaire,
    bool? detailsLoaded,
  }) {
    return GardeModel(
      id: id,
      nomPharmacie: _nomPharmacie,
      nomPharmacieAr: (nomAr != null && nomAr.trim().isNotEmpty) ? nomAr.trim() : nomPharmacieAr,
      adresse: _adresse,
      adresseAr: (adresseAr != null && adresseAr.trim().isNotEmpty) ? adresseAr.trim() : this.adresseAr,
      tel: (tel != null && tel.trim().isNotEmpty) ? tel.trim() : this.tel,
      lat: lat,
      lng: lng,
      typeGarde: typeGarde,
      heureDebut: heureDebut,
      heureFin: heureFin,
      dateGarde: dateGarde,
      distanceInKm: distanceInKm,
      isOpen: isOpen,
      tva: tva,
      rawCode: rawCode,
      gouvernorat: (gouvernorat != null && gouvernorat.trim().isNotEmpty) ? gouvernorat.trim() : this.gouvernorat,
      services: services ?? this.services,
      hasInjection: hasInjection ?? this.hasInjection,
      hasVeterinaire: hasVeterinaire ?? this.hasVeterinaire,
      detailsLoaded: detailsLoaded ?? this.detailsLoaded,
    );
  }
}
