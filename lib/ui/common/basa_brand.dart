import 'package:flutter/material.dart';

import '../theme/basa_theme.dart';

/// The reading illustration used on the sign-in, startup, and home surfaces.
class BasaReadingArtwork extends StatelessWidget {
  const BasaReadingArtwork({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      painter: _BookIllustration(Theme.of(context).colorScheme),
      size: Size.infinite,
    ),
  );
}

class _BookIllustration extends CustomPainter {
  final ColorScheme colors;
  const _BookIllustration(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 440).clamp(0.0, size.height / 280);
    canvas.translate((size.width - 440 * scale) / 2, (size.height - 280 * scale) / 2);
    canvas.scale(scale);
    final paint = Paint();

    // The open book sits under a rising sun. The pages are drawn at an angle
    // so the illustration reads like cover art rather than an interface icon.
    canvas.drawCircle(const Offset(315, 101), 67, paint..color = colors.secondaryContainer);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = colors.onPrimary.withValues(alpha: 0.35);
    for (final radius in [83.0, 101.0, 119.0]) {
      canvas.drawCircle(const Offset(315, 101), radius, paint);
    }
    paint.style = PaintingStyle.fill;
    final cover = Path()
      ..moveTo(46, 149)
      ..quadraticBezierTo(145, 125, 223, 176)
      ..quadraticBezierTo(299, 127, 394, 151)
      ..lineTo(366, 230)
      ..quadraticBezierTo(284, 220, 223, 253)
      ..quadraticBezierTo(158, 221, 72, 230)
      ..close();
    canvas.drawPath(cover, paint..color = colors.onPrimaryContainer);

    final leftPage = Path()
      ..moveTo(55, 133)
      ..quadraticBezierTo(151, 118, 223, 169)
      ..lineTo(223, 241)
      ..quadraticBezierTo(151, 207, 78, 215)
      ..close();
    final rightPage = Path()
      ..moveTo(223, 169)
      ..quadraticBezierTo(297, 118, 385, 133)
      ..lineTo(363, 215)
      ..quadraticBezierTo(291, 207, 223, 241)
      ..close();
    canvas.drawPath(leftPage, paint..color = colors.surfaceContainerLowest);
    canvas.drawPath(rightPage, paint..color = colors.primaryContainer);

    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5
      ..color = colors.primary.withValues(alpha: 0.6);
    for (final offset in [0.0, 14.0, 28.0]) {
      canvas.drawPath(
        Path()..moveTo(87 + offset / 4, 153 + offset)..quadraticBezierTo(151, 151 + offset, 203, 181 + offset),
        paint,
      );
      canvas.drawPath(
        Path()..moveTo(244, 182 + offset)..quadraticBezierTo(299, 151 + offset, 356 - offset / 4, 154 + offset),
        paint,
      );
    }
    paint.style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(104, 67), 5, paint..color = colors.secondaryContainer);
    canvas.drawCircle(const Offset(134, 46), 2, paint..color = colors.onPrimary.withValues(alpha: 0.75));
  }

  @override
  bool shouldRepaint(_BookIllustration old) => old.colors != colors;
}

/// Shared full-page feedback for startup and account sign-in.
class BasaLoadingScreen extends StatelessWidget {
  final String title;
  final String message;
  const BasaLoadingScreen({super.key, required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.primary,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AspectRatio(aspectRatio: 1.7, child: BasaReadingArtwork()),
                  const SizedBox(height: 18),
                  Text(title, textAlign: TextAlign.center,
                    style: theme.textTheme.headlineLarge?.copyWith(color: colors.onPrimary)),
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text(message, textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: colors.onPrimary)),
                  ),
                  const SizedBox(height: 22),
                  LinearProgressIndicator(
                    color: colors.onPrimary,
                    backgroundColor: colors.onPrimary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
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

class BasaStartupLoadingApp extends StatelessWidget {
  final String title;
  const BasaStartupLoadingApp({super.key, required this.title});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: title,
    debugShowCheckedModeBanner: false,
    theme: basaThemeData(Brightness.light),
    darkTheme: basaThemeData(Brightness.dark),
    home: BasaLoadingScreen(title: title, message: 'Preparing BASA on this device…'),
  );
}
