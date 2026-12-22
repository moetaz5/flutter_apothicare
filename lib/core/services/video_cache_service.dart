import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import '../constants/app_constants.dart';

class _InitQueueEntry<T> {
  final Future<T> Function() task;
  final bool Function()? isStillValid;
  final Completer<T?> completer;

  _InitQueueEntry({
    required this.task,
    required this.isStillValid,
    required this.completer,
  });
}

/// Service centralisé de mise en cache (mémoire + disque) et de sérialisation
/// d'initialisation pour une ouverture instantanée des vidéos.
class VideoCacheService {
  VideoCacheService._();

  static const int _maxCacheFiles = 12;
  static const int _maxCacheBytes = 120 * 1024 * 1024; // 120 Mo
  static const int _maxPoolSize = 3;
  static const List<String> _validExts = ['.mp4', '.mov', '.m4v', '.webm', '.mkv'];

  static Future<Directory>? _cacheDirFuture;
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );

  // Pool LRU en mémoire de contrôleurs déjà initialisés (évite toute ré-allocation de décodeur)
  static final LinkedHashMap<String, VideoPlayerController> _controllerPool =
      LinkedHashMap();
  static final Map<String, int> _activeRefCounts = {};
  static final Map<String, Future<VideoPlayerController?>> _inFlightInits = {};

  // File d'attente d'initialisation réseau (1 à la fois)
  static final ListQueue<_InitQueueEntry<dynamic>> _initQueue = ListQueue();
  static bool _isInitRunning = false;

  // File d'attente de mise en cache disque en arrière-plan (1 à la fois)
  static final Set<String> _inFlightDownloads = {};
  static final ListQueue<String> _downloadQueue = ListQueue();
  static bool _isDownloading = false;

  static String resolveVideoUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleaned = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    if (cleaned.startsWith('uploads/')) {
      return '${AppConstants.backBaseUrl}$cleaned';
    }
    return '${AppConstants.backBaseUrl}uploads/$cleaned';
  }

  /// Retourne immédiatement un contrôleur déjà initialisé en mémoire s'il existe.
  static VideoPlayerController? checkoutReadyController(String url) {
    if (url.isEmpty) return null;
    final ctrl = _controllerPool[url];
    if (ctrl == null) return null;
    try {
      if (ctrl.value.isInitialized && !ctrl.value.hasError) {
        // Marquer comme le plus récemment utilisé (LRU)
        _controllerPool.remove(url);
        _controllerPool[url] = ctrl;
        _activeRefCounts[url] = (_activeRefCounts[url] ?? 0) + 1;
        return ctrl;
      }
    } catch (_) {}

    // Contrôleur invalide : retirer du pool
    _controllerPool.remove(url);
    _activeRefCounts.remove(url);
    try {
      ctrl.dispose();
    } catch (_) {}
    return null;
  }

  /// Récupère (ou initialise en dédupliquant) un contrôleur depuis la mémoire, le disque, puis le réseau.
  static Future<VideoPlayerController?> acquireController(
    String url, {
    bool priority = false,
    bool Function()? isStillValid,
  }) async {
    if (url.isEmpty) return null;

    final ready = checkoutReadyController(url);
    if (ready != null) return ready;

    Future<VideoPlayerController?> initFuture;
    if (_inFlightInits.containsKey(url)) {
      initFuture = _inFlightInits[url]!;
    } else {
      initFuture = _createAndPoolController(
        url,
        priority: priority,
        isStillValid: isStillValid,
      );
      _inFlightInits[url] = initFuture;
      initFuture.whenComplete(() {
        if (identical(_inFlightInits[url], initFuture)) {
          _inFlightInits.remove(url);
        }
      });
    }

    final ctrl = await initFuture;
    if (ctrl == null) return null;
    if (isStillValid != null && !isStillValid()) {
      return null;
    }

    final pooled = _controllerPool[url];
    if (identical(pooled, ctrl)) {
      _controllerPool.remove(url);
      _controllerPool[url] = ctrl;
      _activeRefCounts[url] = (_activeRefCounts[url] ?? 0) + 1;
      return ctrl;
    }
    return checkoutReadyController(url);
  }

  static Future<VideoPlayerController?> _createAndPoolController(
    String url, {
    required bool priority,
    bool Function()? isStillValid,
  }) async {
    final created = await createController(url);
    final ctrl = created.controller;

    try {
      if (created.fromCache) {
        await ctrl.initialize();
      } else {
        var didRunInit = false;
        await enqueueNetworkInit<void>(
          () async {
            didRunInit = true;
            await ctrl.initialize();
          },
          priority: priority,
          isStillValid: isStillValid,
        );
        if (!didRunInit) {
          try {
            ctrl.dispose();
          } catch (_) {}
          return null;
        }
      }

      if (!ctrl.value.isInitialized || ctrl.value.hasError) {
        try {
          ctrl.dispose();
        } catch (_) {}
        return null;
      }

      final prev = _controllerPool[url];
      if (prev != null && !identical(prev, ctrl)) {
        try {
          prev.dispose();
        } catch (_) {}
      }
      _controllerPool[url] = ctrl;
      _activeRefCounts[url] = _activeRefCounts[url] ?? 0;
      _evictIdleOverflow(protectUrl: url);

      if (!created.fromCache) {
        cacheInBackground(url);
      }

      return ctrl;
    } catch (e) {
      try {
        ctrl.dispose();
      } catch (_) {}
      rethrow;
    }
  }

  /// Libère une référence sur un contrôleur sans le détruire tant qu'il reste dans le pool LRU.
  static void releaseController(String url, VideoPlayerController? controller) {
    if (controller == null) return;
    if (url.isNotEmpty && identical(_controllerPool[url], controller)) {
      final nextCount = (_activeRefCounts[url] ?? 1) - 1;
      _activeRefCounts[url] = nextCount < 0 ? 0 : nextCount;
      if (_activeRefCounts[url] == 0) {
        try {
          if (controller.value.isPlaying) {
            controller.pause();
          }
        } catch (_) {}
        _evictIdleOverflow();
      }
      return;
    }

    try {
      controller.pause();
      controller.dispose();
    } catch (_) {}
  }

  static void _evictIdleOverflow({String? protectUrl}) {
    if (_controllerPool.length <= _maxPoolSize) return;
    final candidates = _controllerPool.keys.toList();
    for (final key in candidates) {
      if (_controllerPool.length <= _maxPoolSize) break;
      if (key == protectUrl) continue;
      if ((_activeRefCounts[key] ?? 0) <= 0) {
        final evicted = _controllerPool.remove(key);
        _activeRefCounts.remove(key);
        try {
          evicted?.pause();
          evicted?.dispose();
        } catch (_) {}
      }
    }
  }

  /// Préchauffe en arrière-plan une vidéo pour que son ouverture soit immédiate.
  static void warmUpVideo(String rawVideo) {
    final url = resolveVideoUrl(rawVideo);
    if (url.isEmpty) return;
    if (_controllerPool.containsKey(url) || _inFlightInits.containsKey(url)) {
      return;
    }
    acquireController(url, priority: false).then((ctrl) {
      if (ctrl != null) {
        releaseController(url, ctrl);
      }
    }).catchError((_) {});
  }

  static void clearMemoryPool() {
    final keys = _controllerPool.keys.toList();
    for (final key in keys) {
      if ((_activeRefCounts[key] ?? 0) <= 0) {
        final ctrl = _controllerPool.remove(key);
        _activeRefCounts.remove(key);
        try {
          ctrl?.pause();
          ctrl?.dispose();
        } catch (_) {}
      }
    }
  }

  static Future<Directory> _getCacheDir() {
    return _cacheDirFuture ??= () async {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}${Platform.pathSeparator}apothicare_video_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }();
  }

  static String _cacheFileName(String url) {
    final hash = md5.convert(utf8.encode(url)).toString();
    String ext = '.mp4';
    try {
      final path = Uri.parse(url).path.toLowerCase();
      final dotIdx = path.lastIndexOf('.');
      if (dotIdx != -1) {
        final candidate = path.substring(dotIdx);
        if (_validExts.contains(candidate)) {
          ext = candidate;
        }
      }
    } catch (_) {}
    return '$hash$ext';
  }

  static Future<File?> getCachedFile(String url) async {
    if (url.isEmpty) return null;
    try {
      final dir = await _getCacheDir();
      final file = File('${dir.path}${Platform.pathSeparator}${_cacheFileName(url)}');
      if (await file.exists() && await file.length() > 0) {
        return file;
      }
    } catch (_) {}
    return null;
  }

  static Future<({VideoPlayerController controller, bool fromCache})> createController(
    String url,
  ) async {
    final cached = await getCachedFile(url);
    if (cached != null) {
      return (
        controller: VideoPlayerController.file(cached),
        fromCache: true,
      );
    }
    return (
      controller: VideoPlayerController.networkUrl(Uri.parse(url)),
      fromCache: false,
    );
  }

  static Future<T?> enqueueNetworkInit<T>(
    Future<T> Function() task, {
    bool priority = false,
    bool Function()? isStillValid,
  }) {
    final completer = Completer<T?>();
    final entry = _InitQueueEntry<T>(
      task: task,
      isStillValid: isStillValid,
      completer: completer,
    );
    if (priority) {
      _initQueue.addFirst(entry);
    } else {
      _initQueue.addLast(entry);
    }
    _pumpInitQueue();
    return completer.future;
  }

  static void _pumpInitQueue() {
    if (_isInitRunning || _initQueue.isEmpty) return;
    _isInitRunning = true;

    () async {
      while (_initQueue.isNotEmpty) {
        final entry = _initQueue.removeFirst();
        if (entry.isStillValid != null && !entry.isStillValid!()) {
          if (!entry.completer.isCompleted) {
            entry.completer.complete(null);
          }
          continue;
        }
        try {
          final res = await entry.task();
          if (!entry.completer.isCompleted) {
            entry.completer.complete(res);
          }
        } catch (e, st) {
          if (!entry.completer.isCompleted) {
            entry.completer.completeError(e, st);
          }
        }
      }
      _isInitRunning = false;
    }();
  }

  static void cacheInBackground(String url) {
    if (url.isEmpty) return;
    if (_inFlightDownloads.contains(url)) return;
    _inFlightDownloads.add(url);
    _downloadQueue.addLast(url);
    _pumpDownloadQueue();
  }

  static void _pumpDownloadQueue() {
    if (_isDownloading || _downloadQueue.isEmpty) return;
    _isDownloading = true;

    () async {
      while (_downloadQueue.isNotEmpty) {
        final url = _downloadQueue.removeFirst();
        try {
          final dir = await _getCacheDir();
          final targetPath = '${dir.path}${Platform.pathSeparator}${_cacheFileName(url)}';
          final targetFile = File(targetPath);
          if (await targetFile.exists() && await targetFile.length() > 0) {
            continue;
          }

          final partPath = '$targetPath.part';
          final partFile = File(partPath);
          if (await partFile.exists()) {
            await partFile.delete();
          }

          await _dio.download(url, partPath);

          if (await partFile.exists() && await partFile.length() > 0) {
            if (await targetFile.exists()) {
              await targetFile.delete();
            }
            await partFile.rename(targetPath);
            await _pruneCache(dir);
          } else if (await partFile.exists()) {
            await partFile.delete();
          }
        } catch (_) {
          try {
            final dir = await _getCacheDir();
            final partFile = File('${dir.path}${Platform.pathSeparator}${_cacheFileName(url)}.part');
            if (await partFile.exists()) {
              await partFile.delete();
            }
          } catch (_) {}
        } finally {
          _inFlightDownloads.remove(url);
        }
      }
      _isDownloading = false;
    }();
  }

  static Future<void> _pruneCache(Directory dir) async {
    try {
      final entities = await dir.list().toList();
      final files = <({File file, DateTime modified, int size})>[];
      int totalBytes = 0;

      for (final entity in entities) {
        if (entity is File && !entity.path.endsWith('.part')) {
          final stat = await entity.stat();
          files.add((file: entity, modified: stat.modified, size: stat.size));
          totalBytes += stat.size;
        }
      }

      if (files.length <= _maxCacheFiles && totalBytes <= _maxCacheBytes) {
        return;
      }

      // Trier du plus ancien au plus récent pour purger les moins récents en premier
      files.sort((a, b) => a.modified.compareTo(b.modified));
      int currentCount = files.length;
      int currentBytes = totalBytes;

      for (final entry in files) {
        if (currentCount <= _maxCacheFiles && currentBytes <= _maxCacheBytes) {
          break;
        }
        try {
          await entry.file.delete();
          currentCount--;
          currentBytes -= entry.size;
        } catch (_) {}
      }
    } catch (_) {}
  }
}
