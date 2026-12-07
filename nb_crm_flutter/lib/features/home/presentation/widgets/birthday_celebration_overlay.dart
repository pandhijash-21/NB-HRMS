import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Full-screen birthday celebration shown once per day on first CRM login.
class BirthdayCelebrationOverlay extends StatefulWidget {
  const BirthdayCelebrationOverlay({
    super.key,
    required this.name,
    this.turningAge,
    required this.onDismiss,
  });

  final String name;
  final int? turningAge;
  final VoidCallback onDismiss;

  static Future<void> show(
    BuildContext context, {
    required String name,
    int? turningAge,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Birthday celebration',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (ctx, anim, secondary) {
        return BirthdayCelebrationOverlay(
          name: name,
          turningAge: turningAge,
          onDismiss: () => Navigator.of(ctx).maybePop(),
        );
      },
      transitionBuilder: (ctx, anim, secondary, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: curved, child: child),
        );
      },
    );
  }

  @override
  State<BirthdayCelebrationOverlay> createState() =>
      _BirthdayCelebrationOverlayState();
}

class _BirthdayCelebrationOverlayState extends State<BirthdayCelebrationOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _burst;
  late final AnimationController _pulse;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(42);
    _particles = List.generate(48, (i) {
      final angle = (i / 48) * math.pi * 2 + rng.nextDouble() * 0.4;
      final speed = 0.35 + rng.nextDouble() * 0.65;
      return _Particle(
        angle: angle,
        speed: speed,
        size: 5 + rng.nextDouble() * 8,
        color: _palette[i % _palette.length],
        spin: (rng.nextDouble() - 0.5) * 4,
      );
    });
    _burst = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..forward();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  static const _palette = [
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFFA855F7),
    Color(0xFFEF4444),
    Color(0xFF14B8A6),
  ];

  @override
  void dispose() {
    _burst.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ageLine = widget.turningAge != null
        ? 'Turning ${widget.turningAge} today'
        : 'Have a wonderful day';

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: _burst,
              builder: (context, _) {
                return CustomPaint(
                  size: MediaQuery.sizeOf(context),
                  painter: _ConfettiPainter(
                    particles: _particles,
                    t: Curves.easeOut.transform(_burst.value),
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: ScaleTransition(
                scale: Tween(begin: 0.92, end: 1.0).animate(
                  CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                ),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0F766E), Color(0xFF1E3A5F)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 28,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('🎂', style: TextStyle(fontSize: 52)),
                      const SizedBox(height: 12),
                      Text(
                        'Happy Birthday!',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.name,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: const Color(0xFFFDE68A),
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        ageLine,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'The NB family wishes you joy, health & success.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                      ),
                      const SizedBox(height: 22),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF0F766E),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 14,
                          ),
                        ),
                        onPressed: widget.onDismiss,
                        child: const Text('Thank you!'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Particle {
  const _Particle({
    required this.angle,
    required this.speed,
    required this.size,
    required this.color,
    required this.spin,
  });

  final double angle;
  final double speed;
  final double size;
  final Color color;
  final double spin;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.particles, required this.t});

  final List<_Particle> particles;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.42);
    final maxR = math.min(size.width, size.height) * 0.55;
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      final dist = maxR * p.speed * t;
      final dx = math.cos(p.angle) * dist;
      final dy = math.sin(p.angle) * dist + 40 * t * t;
      final pos = center + Offset(dx, dy);
      paint.color = p.color.withValues(alpha: (1.0 - t * 0.35).clamp(0.2, 1.0));
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.spin * t * math.pi);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: p.size,
        height: p.size * 0.55,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.t != t;
}
