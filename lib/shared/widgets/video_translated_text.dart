import 'package:flutter/material.dart' as material;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../../core/providers/locale_provider.dart';
import '../../core/services/video_translation_service.dart';

/// Displays dynamic video text (title, category, doctor, description),
/// automatically translating it to Arabic when [LocaleProvider.isArabic] is true.
class VideoTranslatedText extends StatefulWidget {
  final String text;
  final String? explicitArabic;
  final String prefixFrench;
  final String prefixArabic;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const VideoTranslatedText(
    this.text, {
    super.key,
    this.explicitArabic,
    this.prefixFrench = '',
    this.prefixArabic = '',
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  State<VideoTranslatedText> createState() => _VideoTranslatedTextState();
}

class _VideoTranslatedTextState extends State<VideoTranslatedText> {
  String? _translated;
  String _lastSource = '';

  @override
  void initState() {
    super.initState();
    _resolveIfNeeded(LocaleProvider.isArabicGlobal);
  }

  @override
  void didUpdateWidget(covariant VideoTranslatedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.explicitArabic != widget.explicitArabic) {
      _translated = null;
      _lastSource = '';
    }
  }

  void _resolveIfNeeded(bool isAr) {
    if (!isAr) return;
    final explicit = widget.explicitArabic?.trim() ?? '';
    if (explicit.isNotEmpty) {
      _translated = explicit;
      return;
    }

    final src = widget.text.trim();
    if (src.isEmpty) return;

    final syncHit = VideoTranslationService.getCachedSync(src);
    if (syncHit != null) {
      _translated = syncHit;
      return;
    }

    if (_lastSource == src) return;
    _lastSource = src;

    VideoTranslationService.translateToArabic(src).then((result) {
      if (!mounted) return;
      if (widget.text.trim() == src && result != _translated) {
        setState(() {
          _translated = result;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    bool isAr = LocaleProvider.isArabicGlobal;
    try {
      isAr = context.watch<LocaleProvider>().isArabic;
    } catch (_) {}

    if (isAr) {
      _resolveIfNeeded(true);
    }

    final TextStyle? effectiveStyle =
        (isAr && widget.style != null && (widget.style!.letterSpacing ?? 0) < 0)
            ? widget.style!.copyWith(letterSpacing: 0)
            : widget.style;

    final String body;
    if (!isAr) {
      body = '${widget.prefixFrench}${widget.text}';
    } else {
      final explicit = widget.explicitArabic?.trim() ?? '';
      final arText = explicit.isNotEmpty
          ? explicit
          : (_translated ?? VideoTranslationService.getCachedSync(widget.text) ?? widget.text);
      body = '${widget.prefixArabic}$arText';
    }

    return material.Text(
      body,
      style: effectiveStyle,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
