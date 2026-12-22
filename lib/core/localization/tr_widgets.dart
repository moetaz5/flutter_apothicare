import 'dart:ui' as ui show TextHeightBehavior;
import 'package:flutter/material.dart' as material;
import 'package:flutter/widgets.dart' hide Text, RichText, Icon;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../providers/locale_provider.dart';
import 'app_translations.dart';

export 'app_translations.dart';

InlineSpan _translateInlineSpan(InlineSpan span, bool isAr) {
  if (!isAr) return span;
  if (span is TextSpan) {
    return TextSpan(
      text: span.text != null ? AppTranslations.tr(span.text!, forceArabic: true) : null,
      children: span.children?.map((c) => _translateInlineSpan(c, isAr)).toList(),
      style: span.style,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: span.semanticsLabel,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }
  return span;
}

/// Drop-in replacement for Flutter's [material.RichText] that automatically translates
/// child [TextSpan] strings to Arabic when [LocaleProvider.isArabic] is active.
class RichText extends StatelessWidget {
  final InlineSpan text;
  final TextAlign textAlign;
  final TextDirection? textDirection;
  final bool softWrap;
  final TextOverflow overflow;
  final double textScaleFactor;
  final TextScaler? textScaler;
  final int? maxLines;
  final Locale? locale;
  final StrutStyle? strutStyle;
  final TextWidthBasis textWidthBasis;
  final ui.TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  const RichText({
    super.key,
    required this.text,
    this.textAlign = TextAlign.start,
    this.textDirection,
    this.softWrap = true,
    this.overflow = TextOverflow.clip,
    this.textScaleFactor = 1.0,
    this.textScaler,
    this.maxLines,
    this.locale,
    this.strutStyle,
    this.textWidthBasis = TextWidthBasis.parent,
    this.textHeightBehavior,
    this.selectionColor,
  });

  @override
  Widget build(BuildContext context) {
    bool isAr = LocaleProvider.isArabicGlobal;
    try {
      isAr = context.watch<LocaleProvider>().isArabic;
    } catch (_) {}

    return material.RichText(
      text: _translateInlineSpan(text, isAr),
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler ?? TextScaler.linear(textScaleFactor),
      maxLines: maxLines,
      locale: locale,
      strutStyle: strutStyle,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

/// Drop-in replacement for Flutter's [material.Text] that automatically translates
/// French UI strings to Arabic when [LocaleProvider.isArabic] is active.
/// Supports `const Text(...)` and `const Text.rich(...)` seamlessly.
class Text extends StatelessWidget {
  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final double? textScaleFactor;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final ui.TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaleFactor,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaleFactor,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  InlineSpan _translateSpan(InlineSpan span, bool isAr) {
    if (!isAr) return span;
    if (span is TextSpan) {
      return TextSpan(
        text: span.text != null ? AppTranslations.tr(span.text!, forceArabic: true) : null,
        children: span.children?.map((c) => _translateSpan(c, isAr)).toList(),
        style: span.style,
        recognizer: span.recognizer,
        mouseCursor: span.mouseCursor,
        onEnter: span.onEnter,
        onExit: span.onExit,
        semanticsLabel: span.semanticsLabel,
        locale: span.locale,
        spellOut: span.spellOut,
      );
    }
    return span;
  }

  @override
  Widget build(BuildContext context) {
    bool isAr = LocaleProvider.isArabicGlobal;
    try {
      isAr = context.watch<LocaleProvider>().isArabic;
    } catch (_) {}

    final TextStyle? effectiveStyle =
        (isAr && style != null && (style!.letterSpacing ?? 0) < 0)
            ? style!.copyWith(letterSpacing: 0)
            : style;

    if (textSpan != null) {
      return material.Text.rich(
        _translateSpan(textSpan!, isAr),
        style: effectiveStyle,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler ?? (textScaleFactor != null ? TextScaler.linear(textScaleFactor!) : null),
        maxLines: maxLines,
        semanticsLabel: semanticsLabel != null ? AppTranslations.tr(semanticsLabel!, forceArabic: isAr) : null,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }

    final translated = isAr ? AppTranslations.tr(data ?? '', forceArabic: true) : (data ?? '');
    return material.Text(
      translated,
      style: effectiveStyle,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler ?? (textScaleFactor != null ? TextScaler.linear(textScaleFactor!) : null),
      maxLines: maxLines,
      semanticsLabel: semanticsLabel != null ? AppTranslations.tr(semanticsLabel!, forceArabic: isAr) : null,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

/// Drop-in replacement for Flutter's [material.Icon] that automatically mirrors
/// horizontal directional icons (`arrowLeft`, `arrowRight`, `chevronLeft`,
/// `chevronRight`, `undo2`, `reply`, `logOut`) when Arabic RTL mode is active.
class Icon extends StatelessWidget {
  final IconData? icon;
  final double? size;
  final double? fill;
  final double? weight;
  final double? grade;
  final double? opticalSize;
  final Color? color;
  final List<Shadow>? shadows;
  final String? semanticLabel;
  final TextDirection? textDirection;
  final bool? applyTextScaling;
  final BlendMode? blendMode;

  const Icon(
    this.icon, {
    super.key,
    this.size,
    this.fill,
    this.weight,
    this.grade,
    this.opticalSize,
    this.color,
    this.shadows,
    this.semanticLabel,
    this.textDirection,
    this.applyTextScaling,
    this.blendMode,
  });

  static bool _shouldFlipInRtl(IconData? icon) {
    if (icon == null) return false;
    final code = icon.codePoint;
    return code == LucideIcons.arrowLeft.codePoint ||
        code == LucideIcons.arrowRight.codePoint ||
        code == LucideIcons.chevronLeft.codePoint ||
        code == LucideIcons.chevronRight.codePoint ||
        code == LucideIcons.undo2.codePoint ||
        code == LucideIcons.reply.codePoint ||
        code == LucideIcons.logOut.codePoint;
  }

  @override
  Widget build(BuildContext context) {
    bool isAr = LocaleProvider.isArabicGlobal;
    try {
      isAr = context.watch<LocaleProvider>().isArabic;
    } catch (_) {}

    final inner = material.Icon(
      icon,
      size: size,
      fill: fill,
      weight: weight,
      grade: grade,
      opticalSize: opticalSize,
      color: color,
      shadows: shadows,
      semanticLabel: semanticLabel,
      textDirection: textDirection,
      applyTextScaling: applyTextScaling,
      blendMode: blendMode,
    );

    if (isAr && _shouldFlipInRtl(icon)) {
      return Transform.flip(
        flipX: true,
        child: inner,
      );
    }
    return inner;
  }
}

/// Drop-in replacement for [material.InputDecoration] that automatically translates
/// `labelText`, `hintText`, `helperText`, `errorText`, `prefixText`, `suffixText`, `counterText`.
class InputDecoration extends material.InputDecoration {
  InputDecoration({
    super.icon,
    super.iconColor,
    super.label,
    String? labelText,
    super.labelStyle,
    super.floatingLabelStyle,
    String? helperText,
    super.helperStyle,
    super.helperMaxLines,
    String? hintText,
    super.hintStyle,
    super.hintTextDirection,
    super.hintMaxLines,
    super.hintFadeDuration,
    super.maintainHintHeight,
    Widget? error,
    String? errorText,
    super.errorStyle,
    super.errorMaxLines,
    super.floatingLabelBehavior,
    super.floatingLabelAlignment,
    super.isCollapsed,
    super.isDense,
    super.contentPadding,
    super.prefixIcon,
    super.prefixIconConstraints,
    super.prefix,
    String? prefixText,
    super.prefixStyle,
    super.prefixIconColor,
    super.suffixIcon,
    super.suffix,
    String? suffixText,
    super.suffixStyle,
    super.suffixIconColor,
    super.suffixIconConstraints,
    super.counter,
    String? counterText,
    super.counterStyle,
    super.filled,
    super.fillColor,
    super.focusColor,
    super.hoverColor,
    super.errorBorder,
    super.focusedBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.enabledBorder,
    super.border,
    super.enabled = true,
    super.semanticCounterText,
    super.alignLabelWithHint,
    super.constraints,
  }) : super(
          labelText: labelText != null ? AppTranslations.tr(labelText) : null,
          helperText: helperText != null ? AppTranslations.tr(helperText) : null,
          hintText: hintText != null ? AppTranslations.tr(hintText) : null,
          error: error,
          errorText: errorText != null ? AppTranslations.tr(errorText) : null,
          prefixText: prefixText != null ? AppTranslations.tr(prefixText) : null,
          suffixText: suffixText != null ? AppTranslations.tr(suffixText) : null,
          counterText: counterText != null ? AppTranslations.tr(counterText) : null,
        );
}
