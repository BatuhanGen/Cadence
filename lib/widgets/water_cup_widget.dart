import 'dart:math' as math;

import 'package:flutter/material.dart';

class HydrationGlass extends StatefulWidget {
  const HydrationGlass({
    super.key,
    required this.goalLiters,
    required this.progressValue,
    required this.progressGradient,
    required this.width,
    required this.height,
    required this.onLevelSelected,
  });

  final int goalLiters;
  final double progressValue;
  final Gradient progressGradient;
  final double width;
  final double height;
  final ValueChanged<int> onLevelSelected;

  @override
  State<HydrationGlass> createState() => _HydrationGlassState();
}

class _HydrationGlassState extends State<HydrationGlass>
    with SingleTickerProviderStateMixin {
  late double _guideRatio;
  late final AnimationController _waveController;
  late final List<Offset> _bubbles;

  @override
  void initState() {
    super.initState();
    _guideRatio = widget.progressValue.clamp(0.0, 1.0);
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    final rand = math.Random(42);
    _bubbles = List.generate(
      10,
      (_) => Offset(0.2 + rand.nextDouble() * 0.6, rand.nextDouble()),
    );
  }

  @override
  void didUpdateWidget(covariant HydrationGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progressValue != widget.progressValue) {
      _guideRatio = widget.progressValue.clamp(0.0, 1.0);
    }
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  void _updateFromGesture(Offset localPosition) {
    final safeHeight = widget.height.clamp(1.0, double.infinity);
    final relativeY = (localPosition.dy / safeHeight).clamp(0.0, 1.0);
    final nextRatio = (1 - relativeY).clamp(0.0, 1.0);
    final safeGoal = widget.goalLiters > 0 ? widget.goalLiters.toDouble() : 1.0;
    final targetLiters = (nextRatio * safeGoal).clamp(0.0, safeGoal);
    final targetGlasses = (targetLiters / 0.25).round().clamp(0, 32);

    setState(() {
      _guideRatio = nextRatio;
    });
    widget.onLevelSelected(targetGlasses);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final wavePhase = _waveController.value * (math.pi * 2.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => _updateFromGesture(details.localPosition),
      onPanUpdate: (details) => _updateFromGesture(details.localPosition),
      child: AnimatedBuilder(
        animation: _waveController,
        builder: (context, _) {
          return CustomPaint(
            size: Size(widget.width, widget.height),
            painter: _RealisticGlassCupPainter(
              fillRatio: _guideRatio,
              wavePhase: wavePhase,
              waterGradient: widget.progressGradient,
              borderColor: colorScheme.primary,
              bubbles: _bubbles,
              animValue: _waveController.value,
            ),
          );
        },
      ),
    );
  }
}

class _RealisticGlassCupPainter extends CustomPainter {
  const _RealisticGlassCupPainter({
    required this.fillRatio,
    required this.wavePhase,
    required this.waterGradient,
    required this.borderColor,
    required this.bubbles,
    required this.animValue,
  });

  final double fillRatio;
  final double wavePhase;
  final Gradient waterGradient;
  final Color borderColor;
  final List<Offset> bubbles;
  final double animValue;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Tapered glass cup geometry (wider top, narrower bottom)
    final topWidth = w * 0.90;
    final bottomWidth = w * 0.70;
    final topInset = (w - topWidth) / 2;
    final bottomInset = (w - bottomWidth) / 2;
    final glassTopY = 16.0;
    final glassBottomY = h - 16.0;

    // Outer Glass Path
    final glassPath = Path()
      ..moveTo(topInset, glassTopY)
      ..lineTo(w - topInset, glassTopY)
      ..lineTo(w - bottomInset, glassBottomY)
      ..lineTo(bottomInset, glassBottomY)
      ..close();

    // Subtle Glass Shadow / Glow
    final shadowPath = Path()
      ..moveTo(topInset - 2, glassTopY)
      ..lineTo(w - topInset + 2, glassTopY)
      ..lineTo(w - bottomInset + 2, glassBottomY + 4)
      ..lineTo(bottomInset - 2, glassBottomY + 4)
      ..close();
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = borderColor.withOpacity(0.08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Render Water inside Glass
    canvas.save();
    final clipPath = Path()
      ..moveTo(topInset + 3, glassTopY + 2)
      ..lineTo(w - topInset - 3, glassTopY + 2)
      ..lineTo(w - bottomInset - 3, glassBottomY - 3)
      ..lineTo(bottomInset + 3, glassBottomY - 3)
      ..close();
    canvas.clipPath(clipPath);

    if (fillRatio > 0.005) {
      final fillTopY = glassBottomY - ((glassBottomY - glassTopY) * fillRatio.clamp(0.0, 1.0));
      final amplitude = 3.5;
      final waveLength = w * 0.85;

      // Primary Surface Wave
      final waterPath = Path();
      waterPath.moveTo(0, fillTopY);
      for (double x = 0; x <= w; x += 3) {
        final y = fillTopY + math.sin((x / waveLength * math.pi * 2) + wavePhase) * amplitude;
        waterPath.lineTo(x, y);
      }
      waterPath.lineTo(w, h + 10);
      waterPath.lineTo(0, h + 10);
      waterPath.close();

      // Back Deep Wave
      final backWavePath = Path();
      backWavePath.moveTo(0, fillTopY);
      for (double x = 0; x <= w; x += 3) {
        final y = fillTopY + math.sin((x / waveLength * math.pi * 2) + wavePhase + math.pi) * (amplitude * 0.65);
        backWavePath.lineTo(x, y);
      }
      backWavePath.lineTo(w, h + 10);
      backWavePath.lineTo(0, h + 10);
      backWavePath.close();

      // Draw secondary back wave for depth
      final backPaint = Paint()..color = waterGradient.colors.first.withOpacity(0.35);
      canvas.drawPath(backWavePath, backPaint);

      // Draw main water fill
      final waterRect = Rect.fromLTWH(0, fillTopY - 8, w, h - fillTopY + 12);
      final waterPaint = Paint()..shader = waterGradient.createShader(waterRect);
      canvas.drawPath(waterPath, waterPaint);

      // Water surface highlights
      final surfaceLine = Path();
      for (double x = 0; x <= w; x += 3) {
        final y = fillTopY + math.sin((x / waveLength * math.pi * 2) + wavePhase) * amplitude;
        if (x == 0) {
          surfaceLine.moveTo(x, y);
        } else {
          surfaceLine.lineTo(x, y);
        }
      }
      canvas.drawPath(
        surfaceLine,
        Paint()
          ..color = Colors.white.withOpacity(0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      // Floating Water Bubbles
      for (final bubble in bubbles) {
        final bx = bubble.dx * w;
        final floatOffset = (animValue + bubble.dy) % 1.0;
        final by = glassBottomY - (floatOffset * (glassBottomY - fillTopY));
        if (by > fillTopY + 6 && by < glassBottomY - 6) {
          canvas.drawCircle(
            Offset(bx, by),
            2.2,
            Paint()..color = Colors.white.withOpacity(0.45),
          );
        }
      }
    }
    canvas.restore();

    // Glass Crystal Rim (Top Ellipse)
    final rimRect = Rect.fromCenter(
      center: Offset(w / 2, glassTopY),
      width: topWidth,
      height: 10,
    );
    canvas.drawOval(
      rimRect,
      Paint()
        ..color = Colors.white.withOpacity(0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // Glass Bottom Base (Heavy Crystal Base)
    final baseRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(bottomInset - 2, glassBottomY - 2, w - bottomInset + 2, glassBottomY + 8),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      baseRect,
      Paint()..color = Colors.white.withOpacity(0.18),
    );
    canvas.drawRRect(
      baseRect,
      Paint()
        ..color = borderColor.withOpacity(0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Outer Glass Outline
    canvas.drawPath(
      glassPath,
      Paint()
        ..color = borderColor.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );

    // Glass Specular Shine (Left Reflection Line)
    final shinePath = Path()
      ..moveTo(topInset + 6, glassTopY + 8)
      ..lineTo(bottomInset + 6, glassBottomY - 6)
      ..lineTo(bottomInset + 12, glassBottomY - 6)
      ..lineTo(topInset + 12, glassTopY + 8)
      ..close();
    canvas.drawPath(
      shinePath,
      Paint()..color = Colors.white.withOpacity(0.22),
    );

    // Measurement Guide Markings (25%, 50%, 75%)
    final markPaint = Paint()
      ..color = borderColor.withOpacity(0.40)
      ..strokeWidth = 1.4;
    for (int i = 1; i <= 3; i++) {
      final markRatio = i / 4.0;
      final my = glassBottomY - ((glassBottomY - glassTopY) * markRatio);
      final mx = w - bottomInset - ((topInset - bottomInset) * markRatio) - 10;
      canvas.drawLine(Offset(mx, my), Offset(mx + 8, my), markPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RealisticGlassCupPainter oldDelegate) {
    return oldDelegate.fillRatio != fillRatio ||
        oldDelegate.wavePhase != wavePhase ||
        oldDelegate.waterGradient != waterGradient ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.animValue != animValue;
  }
}
