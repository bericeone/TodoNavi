import 'dart:math' as math;
import 'dart:ui';

class NaviFlightParticle {
  const NaviFlightParticle({
    required this.origin,
    required this.drift,
    required this.bornAt,
    required this.lifetime,
    required this.radius,
    required this.glint,
    required this.rotation,
    required this.behindComposer,
  });

  final Offset origin;
  final Offset drift;
  final double bornAt;
  final double lifetime;
  final double radius;
  final bool glint;
  final double rotation;
  final bool behindComposer;
}

/// Samples the flight path by distance, so a slower flight leaves fewer
/// particles and a fast turn keeps a readable trail between frames.
class NaviFlightTrail {
  final particles = <NaviFlightParticle>[];
  Offset? _previous;
  double _previousTime = 0;
  double _remainingDistance = 0;
  bool _wasBehind = false;
  int _sequence = 0;

  void update({
    required Offset position,
    required double size,
    required double now,
    required bool emitting,
    required bool behindComposer,
  }) {
    particles.removeWhere(
      (particle) => now - particle.bornAt >= particle.lifetime,
    );
    final previous = _previous;
    final previousTime = _previousTime;
    final changedLayer = behindComposer != _wasBehind;
    _previous = emitting ? position : null;
    _previousTime = now;
    _wasBehind = behindComposer;
    if (!emitting || previous == null || changedLayer) {
      _remainingDistance = 0;
      return;
    }

    final segment = position - previous;
    final distance = segment.distance;
    if (distance == 0) return;
    if (distance > size * 5) {
      _remainingDistance = 0;
      return;
    }
    final spacing = (size * 0.12).clamp(3.2, 6.8);
    final forward = segment / distance;
    final side = Offset(-forward.dy, forward.dx);
    final carry = math.min(_remainingDistance, spacing);
    for (var along = spacing - carry; along <= distance; along += spacing) {
      final next = _sequence++;
      final grain = (next * 7 % 17) / 16;
      final spread = (next * 11 % 19) / 18 - 0.5;
      final glint = next % 13 == 3 || next % 13 == 9;
      final point = previous + forward * along;
      particles.add(
        NaviFlightParticle(
          origin:
              point - forward * (size * 0.08) + side * (spread * size * 0.16),
          drift:
              -forward * (7 + grain * 9) +
              side * (spread * 20) -
              const Offset(0, 3),
          bornAt: previousTime + (now - previousTime) * (along / distance),
          lifetime: 0.41 + grain * 0.27,
          radius:
              size * (glint ? 0.035 + grain * 0.015 : 0.015 + grain * 0.013),
          glint: glint,
          rotation: spread * 0.65,
          behindComposer: behindComposer,
        ),
      );
    }
    _remainingDistance = (carry + distance) % spacing;
    if (particles.length > 44) particles.removeRange(0, particles.length - 44);
  }
}

class NaviFlightParticleRenderer {
  NaviFlightParticleRenderer({required bool isDark})
    : _haloColor = isDark ? const Color(0xff74baff) : const Color(0xff66b2e9),
      _dustColor = isDark ? const Color(0xffc8eaff) : const Color(0xff3d82ba),
      _glintColor = isDark ? const Color(0xfff2fcff) : const Color(0xff296ea8);

  final Color _haloColor;
  final Color _dustColor;
  final Color _glintColor;
  final _halo = Paint()
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.0);
  final _core = Paint();
  final _glint = Path()
    ..moveTo(0, -1.7)
    ..lineTo(0.24, -0.28)
    ..lineTo(1.15, 0)
    ..lineTo(0.24, 0.28)
    ..lineTo(0, 1.7)
    ..lineTo(-0.24, 0.28)
    ..lineTo(-1.15, 0)
    ..lineTo(-0.24, -0.28)
    ..close();

  void paint(
    Canvas canvas,
    NaviFlightParticle particle,
    Offset origin,
    double now,
  ) {
    final age = math.max(0.0, now - particle.bornAt);
    final life = 1.0 - age / particle.lifetime;
    if (life <= 0) return;
    final center = origin + particle.drift * age;
    final radius = particle.radius * (0.6 + 0.4 * life);
    final opacity = life * (0.62 + life * 0.38);
    canvas.drawCircle(
      center,
      radius * 2.2,
      _halo..color = _haloColor.withValues(alpha: opacity * 0.41),
    );
    if (particle.glint) {
      final gleam = 0.8 + 0.2 * math.cos(age * 19);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(particle.rotation);
      canvas.scale(radius * gleam);
      canvas.drawPath(
        _glint,
        _core..color = _glintColor.withValues(alpha: opacity),
      );
      canvas.restore();
    } else {
      canvas.drawCircle(
        center,
        radius,
        _core..color = _dustColor.withValues(alpha: opacity * 0.84),
      );
    }
  }
}
