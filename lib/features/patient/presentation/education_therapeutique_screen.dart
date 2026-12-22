import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/traitement_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/video_cache_service.dart';
import '../../../core/services/video_translation_service.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/full_screen_video_viewer.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../../shared/widgets/video_translated_text.dart';
import '../../../shared/widgets/wave_clipper.dart';

class EducationTherapeutiqueScreen extends StatefulWidget {
  const EducationTherapeutiqueScreen({super.key});

  @override
  State<EducationTherapeutiqueScreen> createState() => _EducationTherapeutiqueScreenState();
}

class _EducationTherapeutiqueScreenState extends State<EducationTherapeutiqueScreen> with RouteAware {
  final int _currentTabIndex = 0;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String?> _activePlayingId = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    VideoTranslationService.ensureLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      context.read<TraitementProvider>().fetchTraitements(
            patientId: auth.currentUser?.id,
            idRole: auth.currentUser?.idRole,
            forceRefresh: true,
          );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    // When navigating to Details, Quiz, or any screen pushed on top
    _activePlayingId.value = null;
    super.didPushNext();
  }

  @override
  void didPop() {
    _activePlayingId.value = null;
    super.didPop();
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _searchController.dispose();
    _activePlayingId.dispose();
    super.dispose();
  }

  void _onBottomNavTapped(int index) {
    _activePlayingId.value = null;
    if (index == 0) {
      Navigator.pushReplacementNamed(context, AppRoutes.homePatient);
    } else if (index == 1) {
      Navigator.pushReplacementNamed(context, AppRoutes.actualites);
    } else if (index == 2) {
      Navigator.pushReplacementNamed(context, AppRoutes.profile);
    } else if (index == 3) {
      _showLogoutDialog();
    }
  }

  void _showLogoutDialog() {
    _activePlayingId.value = null;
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

  void _showTraitementDetails(Map<String, dynamic> item) {
    _activePlayingId.value = null;
    Navigator.pushNamed(
      context,
      AppRoutes.detailsTraitement,
      arguments: item,
    );
  }

  void _openQuizDialog(Map<String, dynamic> item) {
    _activePlayingId.value = null;
    Navigator.pushNamed(
      context,
      AppRoutes.quizTraitement,
      arguments: item,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final provider = context.watch<TraitementProvider>();
    final topPadding = MediaQuery.of(context).padding.top;
    final items = provider.filteredTraitements;
    final categories = provider.categories;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                // Section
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
                      Padding(
                        padding: EdgeInsets.only(top: topPadding + 12, bottom: 28, left: 18, right: 18),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _activePlayingId.value = null;
                                    Navigator.pop(context);
                                  },
                                  borderRadius: BorderRadius.circular(30),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.9),
                                      borderRadius: BorderRadius.circular(30),
                                      border: Border.all(color: AppColors.primaryGreen, width: 1.5),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.04),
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
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const LanguageSwitcherButton(compact: true),
                              ],
                            ),
                            const SizedBox(height: 10),

                            Container(
                              width: 60,
                              height: 60,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF71A246), Color(0xFF5D8A38)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primaryGreen.withValues(alpha: 0.32),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: const Icon(LucideIcons.graduationCap, color: Colors.white, size: 28),
                            ),
                            const SizedBox(height: 12),

                            const Text(
                              'Éducation thérapeutique',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: AppColors.forestGreen,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Visualiser des vidéos éducatives',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF4B6A3A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: CustomPaint(
                          size: const Size(double.infinity, 24),
                          painter: WavePainter(),
                        ),
                      ),
                    ],
                  ),
                ),

                // ─── SEARCH & FILTER HEADER ───
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Search Box
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF244082).withValues(alpha: 0.06),
                              blurRadius: 14,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: TextField(
                          controller: _searchController,
                          onChanged: (val) => provider.setSearchQuery(val),
                          decoration: InputDecoration(
                            hintText: 'Rechercher un traitement…',
                            hintStyle: TextStyle(fontSize: 13.5, color: Color(0xFF9CA3AF)),
                            prefixIcon: Icon(LucideIcons.search, size: 18, color: AppColors.primaryGreen),
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Category Filter Pills
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildFilterPill(
                              label: 'Tous',
                              isSelected: provider.selectedCategory == null,
                              onTap: () => provider.setCategory(null),
                            ),
                            ...categories.map((cat) {
                              final catId = cat['id']?.toString();
                              final catNom = cat['nom']?.toString() ?? '';
                              final catNomAr = cat['nom_ar']?.toString();
                              return _buildFilterPill(
                                label: catNom,
                                explicitArabic: catNomAr,
                                autoTranslate: true,
                                isSelected: provider.selectedCategory == catId,
                                onTap: () => provider.setCategory(catId),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Loading or Empty State Handling
                      if (provider.isLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: CircularProgressIndicator(color: AppColors.primaryGreen),
                          ),
                        )
                      else if (items.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 20),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(LucideIcons.settings, size: 36, color: Color(0xFF9CA3AF)),
                              SizedBox(height: 14),
                              Text(
                                'Aucun traitement trouvé',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1F2937),
                                ),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Essayez de modifier votre recherche ou vos filtres.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (!provider.isLoading && items.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList.builder(
                itemCount: items.length,
                addAutomaticKeepAlives: false,
                itemBuilder: (ctx, idx) {
                  final item = items[idx] is Map ? items[idx] as Map<String, dynamic> : <String, dynamic>{};
                  return TreatmentVideoCard(
                    key: ValueKey(item['id']?.toString() ?? '$idx'),
                    item: item,
                    isPriority: idx == 0,
                    activePlayingId: _activePlayingId,
                    onQuizTap: () => _openQuizDialog(item),
                    onDetailsTap: () => _showTraitementDetails(item),
                  );
                },
              ),
            ),
        ],
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: _currentTabIndex,
        notifCount: auth.unreadNotifications,
        onTap: _onBottomNavTapped,
      ),
    );
  }

  Widget _buildFilterPill({
    required String label,
    String? explicitArabic,
    bool autoTranslate = false,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final textStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
      color: isSelected ? Colors.white : const Color(0xFF4B5563),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryGreen : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? AppColors.primaryGreen : const Color(0xFFE5E7EB),
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.primaryGreen.withValues(alpha: 0.25),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: autoTranslate
              ? VideoTranslatedText(
                  label,
                  explicitArabic: explicitArabic,
                  style: textStyle,
                )
              : Text(label, style: textStyle),
        ),
      ),
    );
  }
}

  // Section
class TreatmentVideoCard extends StatefulWidget {
  final Map<String, dynamic> item;
  final bool isPriority;
  final ValueNotifier<String?>? activePlayingId;
  final VoidCallback onQuizTap;
  final VoidCallback onDetailsTap;

  const TreatmentVideoCard({
    super.key,
    required this.item,
    this.isPriority = false,
    this.activePlayingId,
    required this.onQuizTap,
    required this.onDetailsTap,
  });

  @override
  State<TreatmentVideoCard> createState() => _TreatmentVideoCardState();
}

class _TreatmentVideoCardState extends State<TreatmentVideoCard> with RouteAware {
  VideoPlayerController? _controller;
  String? _videoUrl;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _autoPlayWhenReady = false;
  bool _isPlaying = false;
  bool _initStarted = false;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _setupVideoForCurrentLocale();
    widget.activePlayingId?.addListener(_onActivePlayerChanged);
  }

  void _setupVideoForCurrentLocale() {
    final videoFile = TraitementProvider.resolveVideoForLocale(widget.item);
    final nextUrl = (videoFile != null && videoFile.trim().isNotEmpty)
        ? VideoCacheService.resolveVideoUrl(videoFile)
        : null;
    if (nextUrl == _videoUrl && (_controller != null || _initStarted)) {
      return;
    }

    final prevUrl = _videoUrl;
    final prevCtrl = _controller;
    _videoUrl = nextUrl;
    _controller = null;
    _isInitialized = false;
    _isPlaying = false;
    _hasError = false;
    _initStarted = false;

    if (prevCtrl != null) {
      prevCtrl.removeListener(_handlePlayerValueChanged);
      VideoCacheService.releaseController(prevUrl ?? '', prevCtrl);
    }

    if (nextUrl != null) {
      final ready = VideoCacheService.checkoutReadyController(nextUrl);
      if (ready != null) {
        _controller = ready..addListener(_handlePlayerValueChanged);
        _isInitialized = true;
        _isPlaying = ready.value.isPlaying;
        _initStarted = true;
      } else {
        _initVideo();
      }
    }
  }

  void _onActivePlayerChanged() {
    final activeId = widget.activePlayingId?.value;
    final myId = widget.item['id']?.toString();
    if (activeId == null || (myId != null && activeId != myId)) {
      _pauseVideo();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    // When navigating to Details, Quiz, or any screen pushed on top
    _pauseVideo();
    super.didPushNext();
  }

  @override
  void didPop() {
    _pauseVideo();
    super.didPop();
  }

  void _handlePlayerValueChanged() {
    if (_isDisposed || !mounted || _controller == null) return;
    final playingNow = _controller!.value.isPlaying;
    if (playingNow != _isPlaying) {
      setState(() {
        _isPlaying = playingNow;
      });
    }
  }

  void _pauseVideo() {
    if (_controller != null && _controller!.value.isPlaying) {
      _controller!.pause();
      if (mounted) {
        setState(() {
          _isPlaying = false;
        });
      }
    }
  }

  Future<void> _initVideo({bool highPriority = false}) async {
    if (_initStarted || _isInitialized || _hasError) return;
    final videoUrl = _videoUrl;
    if (videoUrl == null || videoUrl.isEmpty) return;

    _initStarted = true;

    try {
      final ctrl = await VideoCacheService.acquireController(
        videoUrl,
        priority: highPriority || widget.isPriority,
        isStillValid: () => !_isDisposed && mounted,
      );
      if (_isDisposed || !mounted) {
        if (ctrl != null) {
          VideoCacheService.releaseController(videoUrl, ctrl);
        }
        return;
      }
      if (ctrl == null) return;

      _controller = ctrl..addListener(_handlePlayerValueChanged);
      setState(() {
        _isInitialized = true;
        _isPlaying = ctrl.value.isPlaying;
      });
      if (_autoPlayWhenReady && !ctrl.value.isPlaying) {
        _autoPlayWhenReady = false;
        _togglePlay();
      }
    } catch (_) {
      if (!_isDisposed && mounted) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    routeObserver.unsubscribe(this);
    widget.activePlayingId?.removeListener(_onActivePlayerChanged);
    _controller?.removeListener(_handlePlayerValueChanged);
    VideoCacheService.releaseController(_videoUrl ?? '', _controller);
    _controller = null;
    super.dispose();
  }

  void _togglePlay() {
    if (_controller == null || !_isInitialized) return;
    final myId = widget.item['id']?.toString();
    setState(() {
      if (_controller!.value.isPlaying) {
        _controller!.pause();
        if (widget.activePlayingId?.value == myId) {
          widget.activePlayingId?.value = null;
        }
      } else {
        if (myId != null) {
          widget.activePlayingId?.value = myId;
        }
        _controller!.play();
      }
    });
  }

  void _openFullScreenVideo() async {
    if (_controller == null || !_isInitialized) return;
    final myId = widget.item['id']?.toString();
    if (myId != null) {
      widget.activePlayingId?.value = myId;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => FullScreenVideoViewer(
          controller: _controller!,
          title: widget.item['nom']?.toString() ?? 'Vidéo éducative',
          autoTranslateTitle: widget.item['nom'] != null,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final nom = widget.item['nom']?.toString() ?? 'Traitement';
    final nomAr = widget.item['nom_ar']?.toString();
    final doctor = widget.item['doctor']?.toString();
    final doctorAr = widget.item['doctor_ar']?.toString();
    final date = widget.item['date']?.toString();
    final catName = widget.item['categories'] is Map ? widget.item['categories']['nom']?.toString() : null;
    final catNameAr = widget.item['categories'] is Map ? widget.item['categories']['nom_ar']?.toString() : null;
    final videoFile = TraitementProvider.resolveVideoForLocale(widget.item);
    final expectedUrl = (videoFile != null && videoFile.trim().isNotEmpty)
        ? VideoCacheService.resolveVideoUrl(videoFile)
        : null;
    if (expectedUrl != _videoUrl) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed) return;
        setState(() {
          _setupVideoForCurrentLocale();
        });
      });
    }
    final hasVideo = videoFile != null && videoFile.isNotEmpty;

    final isPlaying = _controller != null && _controller!.value.isPlaying;
    final questionsList = widget.item['questions'] is List ? (widget.item['questions'] as List) : const [];

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE8EEF5), width: 1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF163820).withValues(alpha: 0.07),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ─── VIDEO CONTAINER ───
            Container(
              width: double.infinity,
              height: 230,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0A192F), Color(0xFF112240), Color(0xFF0A192F)],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Subtle decorative ambient glow behind vertical videos
                  Positioned(
                    width: 180,
                    height: 180,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.primaryGreen.withValues(alpha: 0.10),
                      ),
                    ),
                  ),

                  // Video frame
                  if (hasVideo && _isInitialized && _controller != null)
                    GestureDetector(
                      onTap: _togglePlay,
                      child: SizedBox.expand(
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: SizedBox(
                            width: _controller!.value.size.width,
                            height: _controller!.value.size.height,
                            child: VideoPlayer(_controller!),
                          ),
                        ),
                      ),
                    )
                  else if (hasVideo && !_hasError)
                    GestureDetector(
                      onTap: () {
                        _autoPlayWhenReady = true;
                        _initVideo(highPriority: true);
                      },
                      behavior: HitTestBehavior.opaque,
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5),
                      ),
                    )
                  else
                    const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.videoOff, size: 34, color: Color(0xFF64748B)),
                        SizedBox(height: 8),
                        Text(
                          'Aucune vidéo disponible',
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),

                  // Circular Play Button Overlay
                  if (hasVideo && _isInitialized && !isPlaying)
                    GestureDetector(
                      onTap: _togglePlay,
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.42),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 2.2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),

                  // Fullscreen Button Overlay (top-right)
                  if (hasVideo && _isInitialized && _controller != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _openFullScreenVideo,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.30), width: 1),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.maximize2, color: Colors.white, size: 12.5),
                                SizedBox(width: 5),
                                Text(
                                  'Plein écran',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Bottom Progress Bar & Fullscreen Shortcut when playing
                  if (hasVideo && _isInitialized && _controller != null && isPlaying)
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.transparent, Colors.black.withValues(alpha: 0.8)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: VideoProgressIndicator(
                                _controller!,
                                allowScrubbing: true,
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                colors: const VideoProgressColors(
                                  playedColor: Color(0xFF71A246),
                                  bufferedColor: Colors.white24,
                                  backgroundColor: Colors.white12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            InkWell(
                              onTap: _openFullScreenVideo,
                              child: const Icon(LucideIcons.maximize2, color: Colors.white, size: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // ─── CARD BODY ───
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Meta Row: Category Badge + Date
                  if ((catName != null && catName.isNotEmpty) || (date != null && date.isNotEmpty)) ...[
                    Row(
                      children: [
                        if (catName != null && catName.isNotEmpty)
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: AppColors.primaryGreen.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: VideoTranslatedText(
                                  catName,
                                  explicitArabic: catNameAr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF2E6028),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (date != null && date.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(LucideIcons.calendar, size: 12, color: Color(0xFF64748B)),
                                const SizedBox(width: 5),
                                Text(
                                  date,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Title & Doctor Info Row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFEAF5E5), Color(0xFFD9EDD0)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(LucideIcons.pill, color: AppColors.primaryGreen, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            VideoTranslatedText(
                              nom,
                              explicitArabic: nomAr,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF163820),
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (doctor != null && doctor.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  const Icon(LucideIcons.stethoscope, size: 13, color: Color(0xFF6B7280)),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: VideoTranslatedText(
                                      doctor,
                                      explicitArabic: doctorAr,
                                      prefixFrench: 'Dr. ',
                                      prefixArabic: 'د. ',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF6B7280),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (questionsList.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFED7AA)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.award, size: 13, color: Color(0xFFEA580C)),
                              const SizedBox(width: 4),
                              Text(
                                '${questionsList.length} Q',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFEA580C),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),

                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFFF1F5F9), height: 1),
                  const SizedBox(height: 14),

                  // Action Buttons Row: Lire la suite (Left) + Quiz (Right)
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            _pauseVideo();
                            widget.onDetailsTap();
                          },
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF4F9F1),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: AppColors.primaryGreen.withValues(alpha: 0.35),
                                width: 1.2,
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(LucideIcons.bookOpen, size: 15, color: AppColors.forestGreen),
                                SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    'Lire la suite',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.forestGreen,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            _pauseVideo();
                            widget.onQuizTap();
                          },
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFF97316), Color(0xFFEA580C)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(13),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFF97316).withValues(alpha: 0.30),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(LucideIcons.helpCircle, size: 15, color: Colors.white),
                                SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    'Passer le Quiz',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
