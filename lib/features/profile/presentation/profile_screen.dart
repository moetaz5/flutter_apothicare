import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/models/user_model.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_logout_dialog.dart';
import '../../../shared/widgets/rotating_glowing_avatar.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../../shared/widgets/wave_clipper.dart';
import '../../admin/presentation/admin_profile_screen.dart';
import 'pharmacien_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final TextEditingController _nomController = TextEditingController();
  final TextEditingController _telController = TextEditingController();
  final TextEditingController _loginController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _fonctionController = TextEditingController();
  final TextEditingController _cinController = TextEditingController();
  final TextEditingController _identifiantController = TextEditingController();

  DateTime? _selectedDateNaissance;
  int? _selectedGouvernoratId;
  String? _selectedGouvernoratNom;
  List<Map<String, dynamic>> _gouvernorats = [
    {'id': 1, 'nom': 'Tunis'},
    {'id': 2, 'nom': 'Ariana'},
    {'id': 3, 'nom': 'Ben Arous'},
    {'id': 4, 'nom': 'Manouba'},
    {'id': 5, 'nom': 'Nabeul'},
    {'id': 6, 'nom': 'Zaghouan'},
    {'id': 7, 'nom': 'Bizerte'},
    {'id': 8, 'nom': 'Béja'},
    {'id': 9, 'nom': 'Jendouba'},
    {'id': 10, 'nom': 'Le Kef'},
    {'id': 11, 'nom': 'Siliana'},
    {'id': 12, 'nom': 'Kairouan'},
    {'id': 13, 'nom': 'Kasserine'},
    {'id': 14, 'nom': 'Sidi Bouzid'},
    {'id': 15, 'nom': 'Sousse'},
    {'id': 16, 'nom': 'Monastir'},
    {'id': 17, 'nom': 'Mahdia'},
    {'id': 18, 'nom': 'Sfax'},
    {'id': 19, 'nom': 'Gafsa'},
    {'id': 20, 'nom': 'Tozeur'},
    {'id': 21, 'nom': 'Kebili'},
    {'id': 22, 'nom': 'Gabès'},
    {'id': 23, 'nom': 'Médenine'},
    {'id': 24, 'nom': 'Tataouine'},
  ];

  String? _cvBase64;
  String? _cvFileName;

  bool _showPassword = false;
  bool _isLoading = false;
  bool _isEditing = false;
  bool _isEditingSecurity = false;
  bool _isEditingDocs = false;
  int _currentTabIndex = 2; // Profile is tab index 2

  @override
  void initState() {
    super.initState();
    _initUserData();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final auth = context.read<AuthProvider>();
      final results = await Future.wait([
        auth.fetchCurrentUserProfile(),
        auth.fetchGouvernorats(),
      ]);
      if (mounted) {
        final fetchedGouvs = results[1] as List<Map<String, dynamic>>;
        if (fetchedGouvs.isNotEmpty) {
          _gouvernorats = fetchedGouvs;
        }
        final u = auth.currentUser;
        if (u != null) {
          setState(() {
            _populateFromUser(u, overwriteEmptyOnly: false);
          });
        }
      }
    });
  }

  void _initUserData() {
    final user = context.read<AuthProvider>().currentUser;
    if (user != null) {
      _populateFromUser(user, overwriteEmptyOnly: false);
    }
  }

  void _populateFromUser(UserModel u, {bool overwriteEmptyOnly = false}) {
    if (!overwriteEmptyOnly || _nomController.text.isEmpty) {
      if (u.nom != null && u.nom!.isNotEmpty) _nomController.text = u.nom!;
    }
    if (!overwriteEmptyOnly || _telController.text.isEmpty) {
      if (u.tel != null && !u.tel!.contains('@')) _telController.text = u.tel!;
    }
    if (!overwriteEmptyOnly || _loginController.text.isEmpty) {
      _loginController.text = u.login ?? u.email ?? '';
    }
    if (!overwriteEmptyOnly || _fonctionController.text.isEmpty) {
      if (u.fonction != null) _fonctionController.text = u.fonction!;
    }
    if ((_cvBase64 == null || _cvBase64!.isEmpty) && u.cvJeune != null && u.cvJeune!.isNotEmpty) {
      _cvBase64 = u.cvJeune;
      _cvFileName = 'CV enregistré';
    }
    if (!overwriteEmptyOnly || _identifiantController.text.isEmpty) {
      if (u.identifiant != null && u.identifiant!.isNotEmpty) {
        _identifiantController.text = u.identifiant!;
      }
    }

    // CIN (fallback to last 3 digits of 11-digit identifiant if cin is empty)
    if (!overwriteEmptyOnly || _cinController.text.isEmpty) {
      if (u.cin != null && u.cin!.trim().isNotEmpty) {
        _cinController.text = u.cin!.trim();
      } else if (u.identifiant != null && RegExp(r'^\d{11}$').hasMatch(u.identifiant!.trim())) {
        _cinController.text = u.identifiant!.trim().substring(8);
      }
    }

    // Date de naissance (fallback to DDMMYYYY of 11-digit identifiant if dateNaissance is empty)
    if (_selectedDateNaissance == null || !overwriteEmptyOnly) {
      if (u.dateNaissance != null && u.dateNaissance!.trim().isNotEmpty) {
        final parsed = DateTime.tryParse(u.dateNaissance!.trim());
        if (parsed != null) {
          _selectedDateNaissance = parsed;
        }
      } else if (u.identifiant != null && RegExp(r'^\d{11}$').hasMatch(u.identifiant!.trim())) {
        final idStr = u.identifiant!.trim();
        final day = int.tryParse(idStr.substring(0, 2));
        final month = int.tryParse(idStr.substring(2, 4));
        final year = int.tryParse(idStr.substring(4, 8));
        if (day != null && month != null && year != null && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
          _selectedDateNaissance = DateTime(year, month, day);
        }
      }
    }

    // Gouvernorat
    if (u.idGouvernorat != null && u.idGouvernorat! > 0) {
      _selectedGouvernoratId = u.idGouvernorat;
      if (u.gouvernoratNom != null && u.gouvernoratNom!.trim().isNotEmpty) {
        _selectedGouvernoratNom = u.gouvernoratNom!.trim();
      } else {
        final match = _gouvernorats.firstWhere(
          (g) => g['id'] == u.idGouvernorat || g['id']?.toString() == u.idGouvernorat.toString(),
          orElse: () => {},
        );
        if (match.isNotEmpty) {
          _selectedGouvernoratNom = match['nom']?.toString();
        }
      }
    } else if (u.gouvernoratNom != null && u.gouvernoratNom!.trim().isNotEmpty) {
      _selectedGouvernoratNom = u.gouvernoratNom!.trim();
    }
  }

  void _recalculateIdentifiant() {
    final cin = _cinController.text.trim();
    if (_selectedDateNaissance != null && cin.length >= 3) {
      final d = _selectedDateNaissance!;
      final dayStr = d.day.toString().padLeft(2, '0');
      final monthStr = d.month.toString().padLeft(2, '0');
      final yearStr = d.year.toString();
      final last3 = cin.length > 3 ? cin.substring(cin.length - 3) : cin;
      _identifiantController.text = '$dayStr$monthStr$yearStr$last3';
    }
  }

  Future<void> _selectDateOfBirth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDateNaissance ?? DateTime(1995, 1, 1),
      firstDate: DateTime(1920),
      lastDate: now,
      locale: const Locale('fr', 'FR'),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primaryGreen,
              onPrimary: Colors.white,
              onSurface: Color(0xFF163820),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _selectedDateNaissance = picked;
        _recalculateIdentifiant();
      });
    }
  }

  void _openGouvernoratSelector() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        String query = '';
        final searchController = TextEditingController();
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;
            final isKeyboardVisible = bottomInset > 0;
            final filtered = _gouvernorats.where((g) {
              final name = (g['nom'] ?? g['gouvernorat'] ?? '').toString().toLowerCase();
              return name.contains(query.toLowerCase());
            }).toList();

            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: Container(
                height: MediaQuery.of(context).size.height * (isKeyboardVisible ? 0.82 : 0.65),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: AppColors.borderGray,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(LucideIcons.mapPin, color: AppColors.primaryGreen, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'Sélectionner un gouvernorat',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF163820),
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.x, size: 20, color: AppColors.textMuted),
                          onPressed: () => Navigator.pop(ctx),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: searchController,
                      onChanged: (val) => setModalState(() => query = val),
                      decoration: InputDecoration(
                        hintText: 'Rechercher un gouvernorat…',
                        prefixIcon: const Icon(LucideIcons.search, size: 18, color: AppColors.textMuted),
                        filled: true,
                        fillColor: AppColors.inputBackground,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.borderGray),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.borderGray),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.borderGray),
                        itemBuilder: (_, index) {
                          final g = filtered[index];
                          final gId = g['id'] is int ? g['id'] as int : int.tryParse(g['id']?.toString() ?? '');
                          final name = (g['nom'] ?? g['gouvernorat'] ?? '').toString();
                          final isSelected = _selectedGouvernoratId == gId || _selectedGouvernoratNom == name;

                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            title: Text(
                              name,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                                color: isSelected ? AppColors.primaryGreen : AppColors.textPrimary,
                              ),
                            ),
                            trailing: isSelected
                                ? const Icon(LucideIcons.checkCircle2, color: AppColors.primaryGreen, size: 20)
                                : null,
                            onTap: () {
                              setState(() {
                                _selectedGouvernoratId = gId;
                                _selectedGouvernoratNom = name;
                              });
                              Navigator.pop(ctx);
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
        );
      },
    );
  }

  @override
  void dispose() {
    _nomController.dispose();
    _telController.dispose();
    _loginController.dispose();
    _passwordController.dispose();
    _fonctionController.dispose();
    _cinController.dispose();
    _identifiantController.dispose();
    super.dispose();
  }

  void _onBottomNavTapped(int index, UserModel? user) {
    if (index == 2) return;
    setState(() => _currentTabIndex = index);

    if (index == 0) {
      Navigator.pushReplacementNamed(context, user?.homeRoute ?? AppRoutes.homePatient);
    } else if (index == 1) {
      Navigator.pushReplacementNamed(context, AppRoutes.actualites);
    } else if (index == 3) {
      _showLogoutDialog();
    }
  }

  void _showLogoutDialog() {
    showAppLogoutDialog(context);
  }

  bool _isStrongPassword(String pwd) {
    if (pwd.isEmpty) return true; // Optional if not changing password
    return pwd.length >= 12 &&
        RegExp(r'[A-Z]').hasMatch(pwd) &&
        RegExp(r'[a-z]').hasMatch(pwd) &&
        RegExp(r'[0-9]').hasMatch(pwd) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(pwd);
  }

  void _handleSaveProfile() async {
    final nom = _nomController.text.trim();
    final login = _loginController.text.trim();
    final tel = _telController.text.trim();
    final password = _passwordController.text.trim();

    if (nom.isEmpty || login.isEmpty) {
      AppToast.showError('Toutes les données marquées d\'une étoile sont obligatoires');
      return;
    }

    if (password.isNotEmpty && !_isStrongPassword(password)) {
      AppToast.showError('Le mot de passe doit respecter les règles de sécurité (12 caractères, Maj, Min, Chiffre, Symbole).');
      return;
    }

    setState(() => _isLoading = true);
    final auth = context.read<AuthProvider>();
    _recalculateIdentifiant();

    final dateNaissanceStr = _selectedDateNaissance != null
        ? DateFormat('yyyy-MM-dd').format(_selectedDateNaissance!)
        : null;

    final success = await auth.updateProfile(
      nom: nom,
      login: login,
      tel: tel,
      password: password.isNotEmpty ? password : null,
      fonction: _fonctionController.text.trim().isNotEmpty ? _fonctionController.text.trim() : null,
      cvJeune: _cvBase64,
      idGouvernorat: _selectedGouvernoratId,
      gouvernoratNom: _selectedGouvernoratNom,
      dateNaissance: dateNaissanceStr,
      cin: _cinController.text.trim().isNotEmpty ? _cinController.text.trim() : null,
      identifiant: _identifiantController.text.trim().isNotEmpty ? _identifiantController.text.trim() : null,
    );

    if (mounted) {
      setState(() {
        _isLoading = false;
        if (success) {
          _isEditing = false;
          _isEditingSecurity = false;
          _isEditingDocs = false;
        }
      });
      if (success) {
        AppToast.showSuccess('Modification réussie');
        _passwordController.clear();
      } else {
        AppToast.showError(auth.errorMessage ?? 'Erreur lors de la mise à jour');
      }
    }
  }

  Future<void> _handlePickCv() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx'],
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        final name = file.name;
        List<int>? bytes = file.bytes;
        if (bytes == null && file.path != null) {
          bytes = await File(file.path!).readAsBytes();
        }
        if (bytes != null) {
          final ext = file.extension?.toLowerCase() ?? 'pdf';
          String mime = 'application/pdf';
          if (ext == 'doc') mime = 'application/msword';
          if (ext == 'docx') mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
          final base64String = 'data:$mime;base64,${base64Encode(bytes)}';
          setState(() {
            _cvFileName = name;
            _cvBase64 = base64String;
          });
          AppToast.showSuccess('CV "$name" sélectionné');
        }
      }
    } catch (e) {
      AppToast.showError('Erreur lors de la sélection du fichier');
    }
  }

  Future<void> _handleDownloadCv() async {
    final auth = context.read<AuthProvider>();
    final userNom = auth.currentUser?.nom?.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_') ?? 'Apothicare';
    final raw = (_cvBase64?.trim().isNotEmpty == true ? _cvBase64 : auth.currentUser?.cvJeune)?.trim();
    if (raw == null || raw.isEmpty) {
      AppToast.showError('Aucun CV enregistré pour le moment.');
      return;
    }

    try {
      // 1. Direct Web URL (http:// or https://)
      if (raw.startsWith('http://') || raw.startsWith('https://')) {
        final uri = Uri.parse(raw);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return;
        }
      }

      // 2. Determine file extension and extract Base64 data
      String base64Content = raw;
      String ext = 'pdf';

      if (raw.contains(',')) {
        final commaIdx = raw.indexOf(',');
        final meta = raw.substring(0, commaIdx).toLowerCase();
        if (meta.contains('msword') || meta.contains('doc')) {
          ext = 'doc';
        } else if (meta.contains('wordprocessingml') || meta.contains('docx')) {
          ext = 'docx';
        } else if (meta.contains('png')) {
          ext = 'png';
        } else if (meta.contains('jpeg') || meta.contains('jpg')) {
          ext = 'jpg';
        } else if (meta.contains('pdf')) {
          ext = 'pdf';
        }
        base64Content = raw.substring(commaIdx + 1);
      }

      // Clean whitespaces and newlines
      base64Content = base64Content.replaceAll(RegExp(r'\s+'), '');

      // Decode bytes
      Uint8List bytes;
      try {
        bytes = base64Decode(base64Content);
      } catch (err) {
        debugPrint('Base64 decode error: $err');
        AppToast.showError('Le format du fichier CV est invalide.');
        return;
      }

      // Check magic numbers for accurate file extension
      if (bytes.length >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46) {
        ext = 'pdf';
      } else if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04) {
        ext = 'docx';
      } else if (bytes.length >= 8 && bytes[0] == 0xD0 && bytes[1] == 0xCF && bytes[2] == 0x11 && bytes[3] == 0xE0) {
        ext = 'doc';
      }

      // 3. Select storage directory (Downloads / App Documents)
      Directory saveDir;
      try {
        if (Platform.isAndroid) {
          final publicDownload = Directory('/storage/emulated/0/Download');
          if (await publicDownload.exists()) {
            saveDir = publicDownload;
          } else {
            saveDir = (await getExternalStorageDirectory()) ?? (await getApplicationDocumentsDirectory());
          }
        } else {
          saveDir = await getApplicationDocumentsDirectory();
        }
      } catch (_) {
        saveDir = await getTemporaryDirectory();
      }

      // userNom
      final fileName = 'CV_${userNom}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final savedFile = File('${saveDir.path}/$fileName');
      await savedFile.writeAsBytes(bytes, flush: true);

      // 4. Try opening the file directly with default PDF/doc viewer
      final openRes = await OpenFilex.open(savedFile.path);
      if (openRes.type == ResultType.done) {
        AppToast.showSuccess('CV ouvert avec succès');
      } else {
        // Fallback: Open Native Share Sheet (Save to files / Drive / WhatsApp)
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(savedFile.path, name: fileName)],
            text: 'Mon CV - Apothicare',
          ),
        );
        AppToast.showSuccess('CV enregistré : $fileName');
      }
    } catch (e, stack) {
      debugPrint('Error downloading/opening CV: $e\n$stack');
      AppToast.showError('Impossible de télécharger le CV');
    }
  }

  void _handleDeleteAccount() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.alertTriangle, color: AppColors.error, size: 22),
            SizedBox(width: 8),
            Text('Supprimer le compte', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.error, fontSize: 17)),
          ],
        ),
        content: const Text(
          'Êtes-vous sûr de vouloir supprimer votre compte ? Cette action est irréversible.',
          style: TextStyle(fontSize: 13.5, color: Color(0xFF374151)),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = context.read<AuthProvider>();
              final success = await auth.deleteAccount();
              if (mounted) {
                if (success) {
                  AppToast.showSuccess('Votre compte a été supprimé avec succès.');
                  Navigator.pushNamedAndRemoveUntil(context, AppRoutes.signIn, (route) => false);
                } else {
                  AppToast.showError(auth.errorMessage ?? 'Impossible de supprimer votre compte.');
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Oui, supprimer', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final topPadding = MediaQuery.of(context).padding.top;

    // 1. If Admin: Show dedicated Admin Profile
    if (user?.isAdmin == true || user?.idRole == 1) {
      return const AdminProfileScreen();
    }

    // 2. If Jeune Pharmacien (idRole 7 or 8): ALWAYS show this profile screen (with CV, LinkedIn, etc.)
    if (user?.isJeunePharmacie == true || user?.idRole == 7 || user?.idRole == 8) {
      // Continue to render standard profile below
    } else if (user?.isPharmacien == true || user?.idRole == 2 || user?.idRole == 4) {
      // 3. If Pharmacien Titulaire: Show dedicated Pharmacien Profile (Identique React UserDetails.jsx)
      return const PharmacienProfileScreen();
    }

    final loginEmail = user?.login ?? user?.email ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4F8),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            // ─── HERO HEADER (Identique React .pf-hero) ───
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                image: DecorationImage(
                  image: AssetImage('assets/images/back-mobile.png'),
                  repeat: ImageRepeat.repeat,
                  opacity: 0.18,
                  scale: 1.5,
                ),
              ),
              child: Stack(
                children: [
                  // Gradient overlay
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xD9FFFFFF),
                            Color(0xC4F0F8EB),
                            Color(0x2871A246),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),

                  // Decorative blurred circle
                  Positioned(
                    bottom: -40,
                    right: -30,
                    child: Container(
                      width: 160,
                      height: 160,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.primaryGreen.withValues(alpha: 0.12),
                      ),
                    ),
                  ),

                  PositionedDirectional(
                    top: topPadding + 10,
                    end: 14,
                    child: const LanguageSwitcherButton(compact: true),
                  ),

                  // Pinned "Retour" button at top-start
                  PositionedDirectional(
                    top: topPadding + 10,
                    start: 14,
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.85),
                          border: Border.all(color: AppColors.primaryGreen, width: 1.5),
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.undo2, size: 14, color: AppColors.primaryGreen),
                            SizedBox(width: 6),
                            Text(
                              'Retour',
                              style: TextStyle(
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Center Avatar + Titles (Centered across full width with entrance animation)
                  Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: EdgeInsets.only(top: topPadding + 44, bottom: 24, left: 20, right: 20),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) {
                            return Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(0, 18 * (1 - value)),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Patient Avatar
                              RotatingGlowingAvatar(
                                user: user,
                                size: 90,
                                showCameraBadge: false,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Mon profil',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF163820),
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                loginEmail,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF4B6A3A),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Wave Transition
            CustomPaint(
              size: const Size(double.infinity, 24),
              painter: WavePainter(),
            ),

            // ─── BODY CONTENT ───
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                children: [
                  // 1. SECTION: INFORMATIONS PERSONNELLES
                  _buildSectionCard(
                    title: 'Informations personnelles',
                    icon: LucideIcons.user,
                    iconGradient: const [Color(0xFF71A246), Color(0xFF5D8A38)],
                    trailing: InkWell(
                      onTap: () {
                        setState(() {
                          if (_isEditing) {
                            _isEditing = false;
                            _passwordController.clear();
                            if (user != null) {
                              _populateFromUser(user, overwriteEmptyOnly: false);
                            }
                          } else {
                            _isEditing = true;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isEditing
                              ? const Color(0xFFFEF2F2)
                              : AppColors.primaryGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _isEditing
                                ? const Color(0xFFFECACA)
                                : AppColors.primaryGreen.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isEditing ? LucideIcons.x : LucideIcons.pencil,
                              size: 13,
                              color: _isEditing ? AppColors.error : AppColors.primaryGreen,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _isEditing ? 'Annuler' : 'Modifier',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _isEditing ? AppColors.error : AppColors.primaryGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        _buildInputField(
                          label: 'NOM*',
                          hint: 'Nom',
                          controller: _nomController,
                          icon: LucideIcons.user,
                          readOnly: !_isEditing,
                        ),
                        const SizedBox(height: 14),
                        _buildInputField(
                          label: 'TÉLÉPHONE',
                          hint: 'Téléphone',
                          controller: _telController,
                          icon: LucideIcons.phone,
                          keyboardType: TextInputType.phone,
                          readOnly: !_isEditing,
                        ),
                        const SizedBox(height: 14),
                        _buildInputField(
                          label: 'LOGIN*',
                          hint: 'Login',
                          controller: _loginController,
                          icon: LucideIcons.mail,
                          keyboardType: TextInputType.emailAddress,
                          readOnly: !_isEditing,
                        ),
                        if (user?.isPatient == true || user?.idRole == 3) ...[
                          const SizedBox(height: 14),
                          _buildSelectorField(
                            label: 'GOUVERNORAT',
                            hint: 'Sélectionner un gouvernorat',
                            value: _selectedGouvernoratNom,
                            icon: LucideIcons.mapPin,
                            enabled: _isEditing,
                            onTap: _openGouvernoratSelector,
                          ),
                          const SizedBox(height: 14),
                          _buildSelectorField(
                            label: 'DATE DE NAISSANCE',
                            hint: 'JJ / MM / AAAA',
                            value: _selectedDateNaissance != null
                                ? DateFormat('dd/MM/yyyy').format(_selectedDateNaissance!)
                                : null,
                            icon: LucideIcons.calendar,
                            enabled: _isEditing,
                            onTap: _selectDateOfBirth,
                          ),
                          const SizedBox(height: 14),
                          _buildInputField(
                            label: 'CIN (3 DERNIERS)',
                            hint: 'Ex: 123',
                            controller: _cinController,
                            icon: LucideIcons.creditCard,
                            keyboardType: TextInputType.number,
                            maxLength: 3,
                            readOnly: !_isEditing,
                            onChanged: (_) => setState(() => _recalculateIdentifiant()),
                          ),
                          const SizedBox(height: 14),
                          _buildInputField(
                            label: 'IDENTIFIANT PATIENT',
                            hint: 'Identifiant',
                            controller: _identifiantController,
                            icon: LucideIcons.idCard,
                            readOnly: true,
                          ),
                        ],
                        if (_isEditing) ...[
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: _isLoading ? null : _handleSaveProfile,
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(LucideIcons.save, size: 17),
                              label: Text(
                                _isLoading ? 'Enregistrement…' : 'Enregistrer',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                shadowColor: AppColors.primaryGreen.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. SECTION: SÉCURITÉ
                  _buildSectionCard(
                    title: 'Sécurité',
                    icon: LucideIcons.lock,
                    iconGradient: const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
                    trailing: InkWell(
                      onTap: () {
                        setState(() {
                          if (_isEditingSecurity) {
                            _isEditingSecurity = false;
                            _passwordController.clear();
                          } else {
                            _isEditingSecurity = true;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isEditingSecurity
                              ? const Color(0xFFFEF2F2)
                              : AppColors.primaryGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _isEditingSecurity
                                ? const Color(0xFFFECACA)
                                : AppColors.primaryGreen.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isEditingSecurity ? LucideIcons.x : LucideIcons.pencil,
                              size: 13,
                              color: _isEditingSecurity ? AppColors.error : AppColors.primaryGreen,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _isEditingSecurity ? 'Annuler' : 'Modifier',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _isEditingSecurity ? AppColors.error : AppColors.primaryGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInputField(
                          label: 'MOT DE PASSE* (12 CARACTÈRES MINIMUM)',
                          hint: 'Mot de passe',
                          controller: _passwordController,
                          icon: LucideIcons.lock,
                          isPassword: true,
                          obscureText: !_showPassword,
                          readOnly: !_isEditingSecurity,
                          onTogglePassword: () => setState(() => _showPassword = !_showPassword),
                        ),
                        const SizedBox(height: 10),
                        // Password rules checklist
                        const Column(
                          children: [
                            _PasswordChecklistRule(rule: 'Au moins 12 caractères'),
                            _PasswordChecklistRule(rule: 'Au moins une lettre majuscule'),
                            _PasswordChecklistRule(rule: 'Au moins une lettre minuscule'),
                            _PasswordChecklistRule(rule: 'Au moins un chiffre'),
                            _PasswordChecklistRule(rule: 'Au moins un caractère spécial'),
                          ],
                        ),
                        if (_isEditingSecurity) ...[
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: _isLoading
                                  ? null
                                  : () {
                                      if (_passwordController.text.trim().isEmpty) {
                                        AppToast.showError('Veuillez saisir un nouveau mot de passe.');
                                        return;
                                      }
                                      _handleSaveProfile();
                                    },
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(LucideIcons.save, size: 17),
                              label: Text(
                                _isLoading ? 'Enregistrement…' : 'Enregistrer',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                shadowColor: AppColors.primaryGreen.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2b. SECTION: DOCUMENTS PROFESSIONNELS (Jeune Pharmacien)
                  if (user?.isJeunePharmacie == true) ...[
                    _buildSectionCard(
                      title: 'Documents professionnels',
                      icon: LucideIcons.briefcase,
                      iconGradient: const [Color(0xFF0891B2), Color(0xFF0E6F8F)],
                      trailing: InkWell(
                        onTap: () {
                          setState(() {
                            if (_isEditingDocs) {
                              _isEditingDocs = false;
                              if (user != null) {
                                _populateFromUser(user, overwriteEmptyOnly: false);
                              }
                            } else {
                              _isEditingDocs = true;
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: _isEditingDocs
                                ? const Color(0xFFFEF2F2)
                                : AppColors.primaryGreen.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isEditingDocs
                                  ? const Color(0xFFFECACA)
                                  : AppColors.primaryGreen.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isEditingDocs ? LucideIcons.x : LucideIcons.pencil,
                                size: 13,
                                color: _isEditingDocs ? AppColors.error : AppColors.primaryGreen,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _isEditingDocs ? 'Annuler' : 'Modifier',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _isEditingDocs ? AppColors.error : AppColors.primaryGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildInputField(
                            label: 'LIEN LINKEDIN',
                            hint: 'https://www.linkedin.com/in/...',
                            controller: _fonctionController,
                            icon: LucideIcons.globe,
                            keyboardType: TextInputType.url,
                            readOnly: !_isEditingDocs,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'UPLOADER CV',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF9CA3AF),
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 7),
                          InkWell(
                            onTap: _isEditingDocs ? _handlePickCv : null,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAFBFF),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _cvBase64 != null ? AppColors.primaryGreen : const Color(0xFFE4EAF3),
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _cvBase64 != null ? LucideIcons.fileCheck : LucideIcons.download,
                                    size: 18,
                                    color: _cvBase64 != null ? AppColors.primaryGreen : const Color(0xFF6B7A99),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _cvFileName ?? 'Choisir un fichier (.pdf, .doc)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: _cvBase64 != null ? AppColors.primaryGreen : const Color(0xFF6B7A99),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_cvBase64 != null && _cvBase64!.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 40,
                              child: ElevatedButton.icon(
                                onPressed: _handleDownloadCv,
                                icon: const Icon(LucideIcons.download, size: 15),
                                label: const Text(
                                  'Télécharger le CV',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0891B2),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                                  padding: const EdgeInsets.symmetric(horizontal: 18),
                                ),
                              ),
                            ),
                          ],
                          if (_isEditingDocs) ...[
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: ElevatedButton.icon(
                                onPressed: _isLoading ? null : _handleSaveProfile,
                                icon: _isLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : const Icon(LucideIcons.save, size: 17),
                                label: Text(
                                  _isLoading ? 'Enregistrement…' : 'Enregistrer',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryGreen,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  shadowColor: AppColors.primaryGreen.withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. SECTION: SUPPRESSION DE COMPTE
                  _buildSectionCard(
                    title: 'Suppression de compte',
                    icon: LucideIcons.trash2,
                    iconGradient: const [Color(0xFFEF4444), Color(0xFFDC2626)],
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _handleDeleteAccount,
                        icon: const Icon(LucideIcons.trash2, size: 16),
                        label: const Text('Supprimer mon compte', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          shadowColor: const Color(0xFFEF4444).withValues(alpha: 0.25),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: _currentTabIndex,
        notifCount: auth.unreadNotifications,
        onTap: (index) => _onBottomNavTapped(index, user),
      ),
    );
  }

  // ─── HELPER WIDGETS ───

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required List<Color> iconGradient,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF244082).withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: iconGradient),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF163820),
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF3F4F6)),

          // Content
          Padding(
            padding: const EdgeInsets.all(18),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _buildSelectorField({
    required String label,
    required String hint,
    required String? value,
    required IconData icon,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    final hasValue = value != null && value.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF9CA3AF),
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 7),
        InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              color: enabled ? Colors.white : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 14, right: 10),
                  child: Icon(icon, size: 16, color: const Color(0xFF9CA3AF)),
                ),
                Expanded(
                  child: Text(
                    hasValue ? value : hint,
                    style: TextStyle(
                      fontSize: 14,
                      color: hasValue
                          ? (enabled ? const Color(0xFF374151) : const Color(0xFF6B7280))
                          : const Color(0xFF9CA3AF),
                      fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (enabled)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(LucideIcons.chevronDown, size: 16, color: Color(0xFF9CA3AF)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    bool isPassword = false,
    bool obscureText = false,
    VoidCallback? onTogglePassword,
    bool readOnly = false,
    int? maxLength,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF9CA3AF),
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 7),
        Container(
          height: 48,
          decoration: BoxDecoration(
            color: readOnly ? const Color(0xFFF8FAFC) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 14, right: 10),
                child: Icon(icon, size: 16, color: const Color(0xFF9CA3AF)),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: keyboardType,
                  obscureText: obscureText,
                  readOnly: readOnly,
                  maxLength: maxLength,
                  onChanged: onChanged,
                  style: TextStyle(
                    fontSize: 14,
                    color: readOnly ? const Color(0xFF6B7280) : const Color(0xFF374151),
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9CA3AF), fontWeight: FontWeight.w400),
                    border: InputBorder.none,
                    counterText: '',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (isPassword && onTogglePassword != null)
                IconButton(
                  icon: Icon(
                    obscureText ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: 18,
                    color: const Color(0xFF9CA3AF),
                  ),
                  onPressed: onTogglePassword,
                  padding: const EdgeInsets.only(right: 8),
                  constraints: const BoxConstraints(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PasswordChecklistRule extends StatelessWidget {
  final String rule;
  const _PasswordChecklistRule({required this.rule});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFFD1D5DB),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            rule,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
        ],
      ),
    );
  }
}
