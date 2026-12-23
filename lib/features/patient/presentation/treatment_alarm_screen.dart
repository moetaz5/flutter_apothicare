import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/services/treatment_alarm_service.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/utils/app_toast.dart';

/// Écran plein écran d'alarme Apothicare (utilisé sur iOS à l'ouverture/test
/// de la notification d'alarme, et en fallback in-app).
class TreatmentAlarmScreen extends StatefulWidget {
  final String produit;
  final String posologie;
  final String timeStr;
  final int? remainingDays;

  const TreatmentAlarmScreen({
    super.key,
    required this.produit,
    this.posologie = '',
    this.timeStr = '08:00',
    this.remainingDays,
  });

  @override
  State<TreatmentAlarmScreen> createState() => _TreatmentAlarmScreenState();
}

class _TreatmentAlarmScreenState extends State<TreatmentAlarmScreen> {
  @override
  void initState() {
    super.initState();
    // Joue la sonnerie personnalisée Apothicare pendant 8 secondes (1 seule fois)
    TreatmentAlarmService.playAlarmSound8s();
  }

  @override
  void dispose() {
    TreatmentAlarmService.stopAlarmSound();
    TreatmentAlarmService.markAlarmScreenClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isAr = StorageService.getLanguageCode() == 'ar';
    final cleanPoso = widget.posologie.trim();
    final produit = widget.produit;
    final posologie = widget.posologie;
    final timeStr = widget.timeStr;
    final remainingDays = widget.remainingDays;

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color(0xFF163820),
                Color(0xFF234F2C),
                Color(0xFF132E1B),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 28, 26, 28),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF71A246).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: const Color(0xFF71A246)),
                    ),
                    child: Text(
                      isAr ? '⏰ منبه أبوتيكير' : '⏰ ALARME APOTHICARE',
                      style: const TextStyle(
                        color: Color(0xFFDCFCE7),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    timeStr.isNotEmpty ? timeStr : '08:00',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 58,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isAr
                        ? 'حان موعد تناول دوائك'
                        : 'Il est l\'heure de prendre votre traitement',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFBBF7D0),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 30),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF71A246).withValues(alpha: 0.28),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            LucideIcons.pill,
                            color: Color(0xFFDCFCE7),
                            size: 28,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isAr ? 'العلاج' : 'TRAITEMENT',
                          style: const TextStyle(
                            color: Color(0xFF86EFAC),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          produit,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (cleanPoso.isNotEmpty && cleanPoso != '-') ...[
                          const SizedBox(height: 10),
                          Text(
                            isAr
                                ? 'الجرعة : $cleanPoso مرات / يوم'
                                : 'Posologie : $cleanPoso fois / jour',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFE2F5E8),
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (remainingDays != null && remainingDays! > 0) ...[
                          const SizedBox(height: 4),
                          Text(
                            isAr
                                ? 'المدة المتبقية : $remainingDays أيام'
                                : 'Jours restants : $remainingDays j',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFBBF7D0),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        TreatmentAlarmService.stopAlarmSound();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(LucideIcons.check, size: 20),
                      label: Text(
                        isAr ? 'تم التناول ✓' : 'Pris ✓',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF71A246),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await TreatmentAlarmService.stopAlarmSound();
                        await TreatmentAlarmService.scheduleSnooze10Min(
                          produit: produit,
                          posologie: posologie,
                          remainingDays: remainingDays,
                        );
                        if (!context.mounted) return;
                        AppToast.showInfo(
                          isAr
                              ? 'سيتم التذكير بعد 10 دقائق'
                              : 'Rappel programmé dans 10 minutes',
                          context,
                        );
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(LucideIcons.alarmClock, size: 18),
                      label: Text(
                        isAr ? 'تذكير بعد 10 دقائق' : 'Rappeler dans 10 min',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFEF3C7),
                        backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
