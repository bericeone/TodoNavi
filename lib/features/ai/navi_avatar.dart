import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'navi_stage.dart';

/// Lifelike animated Navi fairy avatar powered by the HD fairy sprite
/// (`assets/navi_fairy.png`), layered with a pastel pink-lavender & cyan
/// radial bloom halo, 3D perspective wing-flutter sway, figure-8 hover bob,
/// drifting fairy-dust sparkles, and interactive hover/tap excitement.
class NaviAvatar extends StatefulWidget {
  const NaviAvatar({super.key, this.size = 40, this.active = false});

  static const asset = 'assets/navi_fairy.png';

  final double size;
  final bool active;

  @override
  State<NaviAvatar> createState() => _NaviAvatarState();
}

class _NaviAvatarState extends State<NaviAvatar>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _hovered = false;
  bool _excitedPulse = false;

  bool get _isAutomatedTest => Platform.environment.containsKey('FLUTTER_TEST');
  bool get _isExcited => widget.active || _hovered || _excitedPulse;

  @override
  void initState() {
    super.initState();
    if (!_isAutomatedTest) {
      _controller = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: _isExcited ? 1700 : 3200),
      )..repeat();
    }
  }

  void _syncSpeed() {
    final ctrl = _controller;
    if (ctrl == null) return;
    final targetMs = _isExcited ? 1700 : 3200;
    if (ctrl.duration?.inMilliseconds != targetMs) {
      final current = ctrl.value;
      ctrl.duration = Duration(milliseconds: targetMs);
      ctrl.forward(from: current);
      ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant NaviAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncSpeed();
    }
  }

  void _triggerTapExcitement() {
    if (_isAutomatedTest) return;
    setState(() => _excitedPulse = true);
    _syncSpeed();
    Future<void>.delayed(const Duration(milliseconds: 950), () {
      if (!mounted) return;
      setState(() => _excitedPulse = false);
      _syncSpeed();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = _controller;

    Widget buildFrame(double phase) {
      final t = phase * math.pi * 2;
      final excited = _isExcited;
      final swayAmp = excited ? 0.085 : 0.062;
      final bobAmp = excited ? 0.068 : 0.045;
      final dx = math.sin(t) * widget.size * swayAmp;
      final dy =
          math.sin(t * 2) * widget.size * bobAmp +
          math.cos(t) * widget.size * 0.015;
      final tilt = math.sin(t + 0.35) * (excited ? 0.16 : 0.10);
      final breath =
          1.0 + math.sin(t * (excited ? 6.0 : 3.0)) * (excited ? 0.04 : 0.022);
      final shimmer = 0.5 + 0.5 * math.sin(t * (excited ? 4.0 : 2.0));

      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Soft luminous twilight + pastel-lavender aura behind the HD fairy.
            Positioned.fill(
              child: CustomPaint(
                painter: _NaviAuraPainter(
                  phase: phase,
                  dx: dx,
                  dy: dy,
                  shimmer: shimmer,
                  excited: excited,
                  isDark: isDark,
                ),
              ),
            ),
            // Animated HD Navi sprite: keeps spherical orb 100% round (no flat Y-skew).
            Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.rotate(
                angle: tilt,
                child: Transform.scale(
                  scale: breath,
                  child: Image.asset(
                    NaviAvatar.asset,
                    width: widget.size * 0.94,
                    height: widget.size * 0.94,
                    filterQuality: FilterQuality.high,
                    semanticLabel: 'Navi',
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final child = (ctrl == null || reduced)
        ? buildFrame(0.08)
        : AnimatedBuilder(
            animation: ctrl,
            builder: (context, _) => buildFrame(ctrl.value),
          );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) {
          setState(() => _hovered = true);
          _syncSpeed();
        }
      },
      onExit: (_) {
        if (_hovered) {
          setState(() => _hovered = false);
          _syncSpeed();
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _triggerTapExcitement,
        child: child,
      ),
    );
  }
}

class _NaviAuraPainter extends CustomPainter {
  const _NaviAuraPainter({
    required this.phase,
    required this.dx,
    required this.dy,
    required this.shimmer,
    required this.excited,
    required this.isDark,
  });

  final double phase;
  final double dx;
  final double dy;
  final double shimmer;
  final bool excited;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final t = phase * math.pi * 2;
    final center = Offset(w * 0.5 + dx, h * 0.54 + dy);

    // Light-mode subtle twilight halo keeps pure-white HD fairy luminous & legible;
    // Dark-mode blooms in pastel pink-lavender & cyan matching the sprite's aura!
    final auraRadius =
        w * (excited ? 0.58 + 0.05 * shimmer : 0.52 + 0.03 * shimmer);
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: isDark
            ? [
                const Color(0xFFF0ABFC)
                    .withValues(alpha: excited ? 0.42 : 0.28),
                const Color(0xFF818CF8)
                    .withValues(alpha: excited ? 0.26 : 0.16),
                const Color(0xFF38BDF8)
                    .withValues(alpha: excited ? 0.14 : 0.08),
                Colors.transparent,
              ]
            : [
                const Color(0xFF4F46E5)
                    .withValues(alpha: excited ? 0.36 : 0.26),
                const Color(0xFFC084FC)
                    .withValues(alpha: excited ? 0.24 : 0.18),
                const Color(0xFF60A5FA).withValues(alpha: 0.08),
                Colors.transparent,
              ],
        stops: const [0.0, 0.42, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: auraRadius));
    canvas.drawCircle(center, auraRadius, auraPaint);

    // Trailing pastel-pink & cyan fairy dust specks.
    _drawDust(
      canvas,
      Offset(w * 0.16 - dx * 0.7, h * 0.32 + math.sin(t * 2) * h * 0.04),
      radius: w * (0.032 + 0.012 * shimmer),
      color: isDark ? const Color(0xFFF5D0FE) : const Color(0xFFA855F7),
      alpha: 0.45 + 0.45 * shimmer,
    );
    _drawDust(
      canvas,
      Offset(w * 0.84 - dx * 0.6, h * 0.76 + math.cos(t * 2) * h * 0.04),
      radius: w * (0.028 + 0.010 * (1 - shimmer)),
      color: isDark ? const Color(0xFFBAE6FD) : const Color(0xFF3B82F6),
      alpha: 0.40 + 0.45 * (1 - shimmer),
    );
    if (excited) {
      _drawDust(
        canvas,
        Offset(w * 0.78 - dx * 0.45, h * 0.18 - math.sin(t) * h * 0.03),
        radius: w * 0.036,
        color: isDark ? Colors.white : const Color(0xFF818CF8),
        alpha: 0.85,
      );
    }
  }

  void _drawDust(
    Canvas canvas,
    Offset center, {
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final glow = Paint()
      ..color = color.withValues(alpha: (alpha * 0.55).clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.1);
    canvas.drawCircle(center, radius * 1.15, glow);
    canvas.drawCircle(
      center,
      radius * 0.52,
      Paint()..color = color.withValues(alpha: alpha.clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(covariant _NaviAuraPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.dx != dx ||
      oldDelegate.dy != dy ||
      oldDelegate.excited != excited ||
      oldDelegate.isDark != isDark;
}

class _TrailMote {
  _TrailMote({
    required this.x,
    required this.y,
    required this.z,
    required this.bornAt,
    required this.size,
    required this.pink,
  });

  final double x;
  final double y;
  final double z;
  final double bornAt;
  final double size;
  final bool pink;
}

/// Wraps [child] (such as the floating AI composer) so an animated HD Navi
/// organically flies around it in simulated 3D space:
/// - Smoothly mirrors horizontally (`scaleX` + banking tilt) to match left/right flight direction.
/// - Splits rendering into a BACK layer (`z < 0`, occluded behind [child]) and a
///   FRONT layer (`z >= 0`, soaring in front of [child]) with perspective scaling
///   and a trailing pastel fairy-dust ribbon.
/// - Fully non-interactive (`IgnorePointer`) so typing & clicking [child] are never blocked.
class NaviOrbitStage extends StatefulWidget {
  const NaviOrbitStage({
    super.key,
    required this.child,
    this.active = false,
    this.isHero = false,
    this.naviBaseSize = 54,
  });

  final Widget child;
  final bool active;
  final bool isHero;
  final double naviBaseSize;

  @override
  State<NaviOrbitStage> createState() => _NaviOrbitStageState();
}

class _NaviOrbitStageState extends State<NaviOrbitStage>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stageKey = GlobalKey(debugLabel: 'navi-orbit-stage');
  final GlobalKey _composerKey = GlobalKey(debugLabel: 'navi-orbit-composer');
  NaviStageController? _hostedStage;
  Ticker? _ticker;
  double _elapsed = 0;
  Duration? _lastTick;
  // Strictly +1.0 (left) or -1.0 (right) so the spherical fairy orb never
  // flattens like paper during turnarounds.
  double _facingSign = 1.0;
  double _turnFlashAt = -10.0;
  double _lastTrailAt = -1;
  final List<_TrailMote> _trail = [];

  late final double _seedA;
  late final double _seedB;
  late final double _seedC;
  late final double _dirSign;

  bool get _isAutomatedTest => Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    _seedA = rng.nextDouble() * math.pi * 2;
    _seedB = rng.nextDouble() * math.pi * 2;
    _seedC = rng.nextDouble() * math.pi * 2;
    _dirSign = rng.nextBool() ? 1.0 : -1.0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stage = NaviStageScope.maybeOf(context);
    if (_hostedStage != stage) {
      _hostedStage?.unregisterOrbitComposer(_composerKey);
      _hostedStage = stage;
    }
    if (stage != null) {
      stage.registerOrbitComposer(_composerKey, isHero: widget.isHero);
      _ticker?.dispose();
      _ticker = null;
    } else if (!_isAutomatedTest && _ticker == null) {
      _ticker = createTicker(_onTick)..start();
    }
  }

  @override
  void didUpdateWidget(covariant NaviOrbitStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hostedStage != null && oldWidget.isHero != widget.isHero) {
      _hostedStage!.registerOrbitComposer(_composerKey, isHero: widget.isHero);
    }
  }

  void _onTick(Duration timestamp) {
    final prev = _lastTick;
    _lastTick = timestamp;
    if (prev == null) return;
    final dt = ((timestamp - prev).inMicroseconds / 1e6).clamp(0.0, 0.05);
    final speed = widget.active ? 1.48 : 0.88;
    _elapsed += dt * speed;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _hostedStage?.unregisterOrbitComposer(_composerKey);
    _ticker?.dispose();
    super.dispose();
  }

  ({double nx, double ny, double nz}) _sampleOrbit(double s) {
    final theta = s * 0.92 * _dirSign + _seedA;
    // Wide figure-8 / elliptical 3D orbit around the composer with organic wobble.
    final nx = math.cos(theta) * 0.92 + 0.14 * math.sin(theta * 2.13 + _seedB);
    final nz = math.sin(theta) * 0.88 + 0.16 * math.cos(theta * 1.67 + _seedC);
    final ny = widget.isHero
        ? (0.58 * math.sin(theta * 1.55 + _seedB) +
              0.32 * math.cos(theta * 0.85 + _seedC))
        : (0.48 * math.sin(theta * 1.7 + _seedB) - 0.18);
    return (
      nx: nx.clamp(-1.05, 1.05),
      ny: ny.clamp(-1.0, 1.0),
      nz: nz.clamp(-1.0, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final staticMode = _isAutomatedTest || reduced;

    // Hosted inside Workspace's single persistent NaviStageHost:
    // register composer bounds and paint ONLY the behind-composer occlusion layer!
    final hosted = _hostedStage;
    if (hosted != null && !staticMode) {
      return Stack(
        key: _stageKey,
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: NaviBehindComposerLayer(
                controller: hosted,
                stageKey: _stageKey,
              ),
            ),
          ),
          KeyedSubtree(key: _composerKey, child: widget.child),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final boxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 720.0;
        final rx = (boxW * 0.50).clamp(120.0, 410.0);
        final ry = widget.isHero ? 74.0 : 40.0;

        if (staticMode) {
          // Deterministic perched pose for tests and reduced-motion accessibility.
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              widget.child,
              Positioned(
                top: widget.isHero ? -38 : -22,
                right: 18,
                child: IgnorePointer(
                  child: NaviAvatar(
                    size: widget.naviBaseSize * 0.9,
                    active: widget.active,
                  ),
                ),
              ),
            ],
          );
        }

        final p = _sampleOrbit(_elapsed);
        final pNext = _sampleOrbit(_elapsed + 0.04);
        final vx = (pNext.nx - p.nx) / 0.04;
        final vy = (pNext.ny - p.ny) / 0.04;

        // Natural sprite faces LEFT (+1); cleanly flip to -1 when moving RIGHT (vx > 0),
        // with a small velocity deadzone and subtle light-bloom flash (zero paper-thin squish!).
        if (vx > 0.08 && _facingSign != -1.0) {
          _facingSign = -1.0;
          _turnFlashAt = _elapsed;
        } else if (vx < -0.08 && _facingSign != 1.0) {
          _facingSign = 1.0;
          _turnFlashAt = _elapsed;
        }
        final turnFlash = (1.0 - ((_elapsed - _turnFlashAt) / 0.22)).clamp(
          0.0,
          1.0,
        );

        final offsetX = p.nx * rx;
        final offsetY = p.ny * ry + (widget.isHero ? -8.0 : -6.0);
        final depthT =
            (p.nz + 1.0) * 0.5; // 0 = farthest behind, 1 = closest front
        final depthScale = 0.72 + 0.44 * depthT;
        final depthOpacity = p.nz < 0 ? (0.76 + 0.18 * (p.nz + 1.0)) : 1.0;

        // Uniform luminous breath (keeps the spherical orb round) + banking lean.
        final breath =
            1.0 +
            math.sin(_elapsed * (widget.active ? 18.0 : 10.0)) *
                (widget.active ? 0.042 : 0.025) +
            turnFlash * 0.04;
        final bankTilt = (vx * 0.10 + vy * 0.05).clamp(-0.20, 0.20);
        final shimmer = 0.5 + 0.5 * math.sin(_elapsed * 5.2);

        // Emit sparkling fairy dust along the 3D trajectory.
        if (_elapsed - _lastTrailAt > (widget.active ? 0.055 : 0.095)) {
          _lastTrailAt = _elapsed;
          _trail.add(
            _TrailMote(
              x: offsetX,
              y: offsetY + 6,
              z: p.nz,
              bornAt: _elapsed,
              size: (widget.active ? 5.2 : 4.2) * depthScale,
              pink: _trail.length.isEven,
            ),
          );
          if (_trail.length > 14) {
            _trail.removeAt(0);
          }
        }
        _trail.removeWhere((m) => _elapsed - m.bornAt > 0.95);

        Widget buildNaviSprite() {
          final size = widget.naviBaseSize * depthScale;
          return IgnorePointer(
            child: Transform.translate(
              offset: Offset(offsetX, offsetY),
              child: Opacity(
                opacity: depthOpacity.clamp(0.0, 1.0),
                child: SizedBox(
                  width: size * 1.45,
                  height: size * 1.45,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Soft pastel pink-lavender & cyan fairy glow moving with Navi.
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: isDark
                                  ? [
                                      const Color(0xFFF0ABFC).withValues(
                                        alpha:
                                            ((widget.active ? 0.44 : 0.30) *
                                                        (0.85 +
                                                            0.15 * shimmer) +
                                                    turnFlash * 0.22)
                                                .clamp(0.0, 0.75),
                                      ),
                                      const Color(0xFF818CF8).withValues(
                                        alpha: widget.active ? 0.24 : 0.15,
                                      ),
                                      Colors.transparent,
                                    ]
                                  : [
                                      const Color(0xFF6366F1).withValues(
                                        alpha:
                                            ((widget.active ? 0.34 : 0.24) +
                                                    turnFlash * 0.15)
                                                .clamp(0.0, 0.65),
                                      ),
                                      const Color(0xFFC084FC).withValues(
                                        alpha: widget.active ? 0.22 : 0.16,
                                      ),
                                      Colors.transparent,
                                    ],
                              stops: const [0.0, 0.48, 1.0],
                            ),
                          ),
                        ),
                      ),
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..rotateZ(bankTilt)
                          ..scaleByDouble(
                            _facingSign * breath,
                            breath,
                            1.0,
                            1.0,
                          ),
                        child: Image.asset(
                          NaviAvatar.asset,
                          width: size,
                          height: size,
                          filterQuality: FilterQuality.high,
                          semanticLabel: 'Navi',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final backMotes = _trail.where((m) => m.z < 0).toList();
        final frontMotes = _trail.where((m) => m.z >= 0).toList();
        final isBehind = p.nz < 0;

        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // BACK LAYER (z < 0): occluded behind the floating composer!
            if (backMotes.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _OrbitTrailPainter(
                      motes: backMotes,
                      now: _elapsed,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
            if (isBehind) buildNaviSprite(),

            // CENTER LAYER (z = 0): the actual floating chat box / composer.
            widget.child,

            // FRONT LAYER (z >= 0): Navi & motes soaring in front of the chat box!
            if (frontMotes.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _OrbitTrailPainter(
                      motes: frontMotes,
                      now: _elapsed,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
            if (!isBehind) buildNaviSprite(),
          ],
        );
      },
    );
  }
}

class _OrbitTrailPainter extends CustomPainter {
  const _OrbitTrailPainter({
    required this.motes,
    required this.now,
    required this.isDark,
  });

  final List<_TrailMote> motes;
  final double now;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    for (final mote in motes) {
      final age = (now - mote.bornAt).clamp(0.0, 0.95);
      final life = (1.0 - age / 0.95).clamp(0.0, 1.0);
      if (life <= 0.02) continue;
      final center = Offset(cx + mote.x, cy + mote.y + age * 10);
      final color = mote.pink
          ? (isDark ? const Color(0xFFF5D0FE) : const Color(0xFFA855F7))
          : (isDark ? const Color(0xFFBAE6FD) : const Color(0xFF3B82F6));
      final r = mote.size * (0.4 + 0.6 * life);
      canvas.drawCircle(
        center,
        r * 1.4,
        Paint()
          ..color = color.withValues(alpha: life * 0.42)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r),
      );
      canvas.drawCircle(
        center,
        r * 0.55,
        Paint()..color = color.withValues(alpha: life * 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitTrailPainter oldDelegate) => true;
}
