import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/providers/locale_provider.dart';

class LanguageSwitcherButton extends StatelessWidget {
  final bool compact;

  const LanguageSwitcherButton({
    super.key,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final localeProv = context.watch<LocaleProvider>();
    final isAr = localeProv.isArabic;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => localeProv.toggleLocale(),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 8 : 9.5,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E3820).withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.globe,
                size: compact ? 16 : 17,
                color: AppColors.primaryGreen,
              ),
              const SizedBox(width: 5),
              Text(
                isAr ? 'FR' : 'AR',
                style: TextStyle(
                  fontSize: compact ? 12.5 : 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.forestGreen,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

