import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:translator/translator.dart';
import '../localization/app_translations.dart';

/// Automatic translation service dedicated exclusively to dynamic video /
/// treatment data (category, title, doctor, description) when Arabic mode is active.
/// Uses `translator` (Google Translate) with memory + disk cache and offline fallback.
class VideoTranslationService {
  static final GoogleTranslator _translator = GoogleTranslator();
  static const String _prefsKey = 'video_ar_translations_v1';
  static const int _maxCacheEntries = 500;

  static final Map<String, String> _memoryCache = <String, String>{};
  static final Map<String, Future<String>> _inFlight = <String, Future<String>>{};
  static Future<void>? _loadFuture;
  static bool _isLoaded = false;
  static Timer? _persistTimer;

  static Future<void> ensureLoaded() {
    if (_isLoaded) return Future.value();
    return _loadFuture ??= _loadFromPrefs();
  }

  static Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final ks = k.toString().trim();
            final vs = v.toString().trim();
            if (ks.isNotEmpty && vs.isNotEmpty) {
              _memoryCache[ks] = vs;
            }
          });
        }
      }
    } catch (_) {
      // Non-fatal: continue with empty cache
    } finally {
      _isLoaded = true;
    }
  }

  static void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_memoryCache.length > _maxCacheEntries) {
          final keysToRemove = _memoryCache.keys
              .take(_memoryCache.length - _maxCacheEntries)
              .toList(growable: false);
          for (final k in keysToRemove) {
            _memoryCache.remove(k);
          }
        }
        await prefs.setString(_prefsKey, jsonEncode(_memoryCache));
      } catch (_) {}
    });
  }

  static bool _shouldSkipTranslation(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    // Already contains Arabic script
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) return true;
    // Only numbers, punctuation, or symbols (e.g. dates "2026-12-01")
    if (RegExp(r'^[\d\s\-_.,:/+%()]+$').hasMatch(trimmed)) return true;
    return false;
  }

  /// Returns an immediate cached or manual Arabic translation if available, else null.
  static String? getCachedSync(String text) {
    final trimmed = text.trim();
    if (_shouldSkipTranslation(trimmed)) return trimmed;

    final manual = AppTranslations.tr(trimmed, forceArabic: true);
    if (manual != trimmed) return manual;

    return _memoryCache[trimmed];
  }

  /// Translates dynamic French video text to Arabic via `translator` with caching.
  static Future<String> translateToArabic(String text) async {
    final trimmed = text.trim();
    if (_shouldSkipTranslation(trimmed)) return text;

    await ensureLoaded();

    final cached = getCachedSync(trimmed);
    if (cached != null) return cached;

    final existing = _inFlight[trimmed];
    if (existing != null) return existing;

    final future = () async {
      try {
        final translation = await _translator
            .translate(trimmed, from: 'fr', to: 'ar')
            .timeout(const Duration(seconds: 6));
        final result = translation.text.trim();
        if (result.isNotEmpty) {
          _memoryCache[trimmed] = result;
          _schedulePersist();
          return result;
        }
      } catch (_) {
        // Fallback silently to original text when offline or throttled
      } finally {
        _inFlight.remove(trimmed);
      }
      return text;
    }();

    _inFlight[trimmed] = future;
    return future;
  }
}
