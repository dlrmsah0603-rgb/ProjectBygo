import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// 전 탭 공통 팁 배너 카드 (우측 × 버튼으로 숨기기 지원)
class BygoTipBanner extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onDismiss;
  final EdgeInsetsGeometry margin;
  final Key? closeButtonKey;

  const BygoTipBanner({
    super.key,
    required this.icon,
    required this.text,
    this.onDismiss,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 0),
    this.closeButtonKey,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.bygoPalette;
    return Container(
      width: double.infinity,
      margin: margin,
      padding: EdgeInsets.fromLTRB(12, 8, onDismiss != null ? 4 : 12, 8),
      decoration: BoxDecoration(
        color: palette.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.hairline, width: 1),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 15,
            color: palette.inkMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: palette.inkSecondary,
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              key: closeButtonKey ?? const ValueKey('tip_banner_close_button'),
              tooltip: '팁 숨기기',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(
                Icons.close,
                size: 16,
                color: palette.inkMuted,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                onDismiss!();
              },
            ),
        ],
      ),
    );
  }
}
