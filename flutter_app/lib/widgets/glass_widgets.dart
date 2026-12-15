import 'dart:ui';
import 'package:flutter/material.dart';

class StudioColors {
  static const navyBg = Color(0xFF0F172A);
  static const glassSurface = Color(0xFF1E293B);
  static const glassSurfaceAlt = Color(0xFF162033);
  static const bluePrimary = Color(0xFF2563EB);
  static const borderSlate = Color(0xFF334155);
  static const emerald = Color(0xFF10B981);
  static const cyan = Color(0xFF38BDF8);
  static const textPrimary = Color(0xFFF8FAFC);
  static const textMuted = Color(0xFF94A3B8);
  static const danger = Color(0xFFF87171);
  static const warning = Color(0xFFFBBF24);
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final double borderRadius;
  final bool blur;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.borderRadius = 16,
    this.blur = false,
  });

  @override
  Widget build(BuildContext context) {
    final container = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF162235),
            Color(0xFF1E293B),
          ],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? StudioColors.borderSlate.withOpacity(0.85),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.24),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (!blur) return container;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: container,
      ),
    );
  }
}

class ForgePilotLogoMark extends StatelessWidget {
  final double size;

  const ForgePilotLogoMark({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _ForgePilotHexPainter(),
    );
  }
}

class _ForgePilotHexPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final r = w * 0.45;

    final hexPath = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.866, cy - r * 0.5)
      ..lineTo(cx + r * 0.866, cy + r * 0.5)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.866, cy + r * 0.5)
      ..lineTo(cx - r * 0.866, cy - r * 0.5)
      ..close();

    final fillPaint = Paint()
      ..color = const Color(0xFF042F2E)
      ..style = PaintingStyle.fill;
    canvas.drawPath(hexPath, fillPaint);

    final strokePaint = Paint()
      ..color = const Color(0xFF022C22)
      ..strokeWidth = (w * 0.08).clamp(1.2, 2.6)
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(hexPath, strokePaint);

    final boltPath = Path()
      ..moveTo(cx + r * 0.14, cy - r * 0.54)
      ..lineTo(cx - r * 0.36, cy + r * 0.06)
      ..lineTo(cx - r * 0.04, cy + r * 0.06)
      ..lineTo(cx - r * 0.16, cy + r * 0.54)
      ..lineTo(cx + r * 0.36, cy - r * 0.08)
      ..lineTo(cx + r * 0.04, cy - r * 0.08)
      ..close();

    final boltPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF6EE7B7), Color(0xFF22D3EE)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;
    canvas.drawPath(boltPath, boltPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GlowingProBadge extends StatelessWidget {
  const GlowingProBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF10B981), Color(0xFF06B6D4)],
        ),
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: StudioColors.emerald.withOpacity(0.45),
            blurRadius: 16,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: StudioColors.cyan.withOpacity(0.30),
            blurRadius: 22,
          ),
        ],
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ForgePilotLogoMark(size: 18),
          SizedBox(width: 6),
          Text(
            'ForgePilot AI',
            style: TextStyle(
              color: Color(0xFF042F2E),
              fontWeight: FontWeight.w900,
              fontSize: 13,
              letterSpacing: 0.25,
            ),
          ),
        ],
      ),
    );
  }
}

class MarkdownSectionView extends StatelessWidget {
  final String markdown;

  const MarkdownSectionView({super.key, required this.markdown});

  @override
  Widget build(BuildContext context) {
    final lines = markdown.split('\n');
    final widgets = <Widget>[];
    var inCodeBlock = false;
    final codeBuffer = <String>[];

    void flushCode() {
      if (codeBuffer.isEmpty) return;
      widgets.add(
        Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF070B16),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: StudioColors.cyan.withOpacity(0.25)),
          ),
          child: SelectableText(
            codeBuffer.join('\n'),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: Color(0xFFA5F3FC),
              height: 1.4,
            ),
          ),
        ),
      );
      codeBuffer.clear();
    }

    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().startsWith('```')) {
        if (inCodeBlock) {
          flushCode();
          inCodeBlock = false;
        } else {
          inCodeBlock = true;
        }
        continue;
      }
      if (inCodeBlock) {
        codeBuffer.add(line);
        continue;
      }
      if (line.trim().isEmpty) {
        widgets.add(const SizedBox(height: 6));
        continue;
      }
      if (line.startsWith('# ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(
              line.substring(2).trim(),
              style: const TextStyle(
                color: StudioColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
      } else if (line.startsWith('## ') || line.startsWith('### ')) {
        final text = line.replaceFirst(RegExp(r'^#{2,3}\s+'), '');
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Text(
              text,
              style: const TextStyle(
                color: StudioColors.cyan,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      } else if (line.trimLeft().startsWith('- ') || line.trimLeft().startsWith('* ')) {
        final clean = line.trimLeft().substring(2);
        final isChecked = clean.startsWith('[x] ') || clean.startsWith('[X] ');
        final isUnchecked = clean.startsWith('[ ] ');
        final display = isChecked || isUnchecked ? clean.substring(4) : clean;
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isChecked
                      ? Icons.check_circle
                      : (isUnchecked ? Icons.radio_button_unchecked : Icons.arrow_right_rounded),
                  size: 16,
                  color: isChecked ? StudioColors.emerald : StudioColors.cyan,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SelectableText(
                    display.replaceAll('**', ''),
                    style: const TextStyle(
                      color: StudioColors.textPrimary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.trimLeft().startsWith('|')) {
        if (RegExp(r'^[\|\s:-]+$').hasMatch(line.trim())) continue;
        final cells = line
            .split('|')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        widgets.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.03),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white.withOpacity(0.07)),
            ),
            child: Row(
              children: [
                for (final cell in cells)
                  Expanded(
                    child: Text(
                      cell.replaceAll('`', ''),
                      style: const TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      } else {
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: SelectableText(
              line.replaceAll('**', ''),
              style: const TextStyle(
                color: StudioColors.textMuted,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
        );
      }
    }
    flushCode();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }
}
