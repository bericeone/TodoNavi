import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../branding/brand_mark.dart';
import 'navi_avatar.dart';

/// Current choreography state of the single persistent Navi across the app.
enum NaviStageMode {
  /// Resting gently in the top-left `TodoNavi` brand perch with small hover motion.
  perched,

  /// Orbiting in 3D around the AI chat composer (front & behind occlusion).
  orbit,

  /// Positioned on the left side of the latest AI reply, dancing while speaking.
  speaking,
}

/// Single fairy-dust particle emitted along Navi's flight and dance paths.
class NaviTrailMote {
  const NaviTrailMote({
    required this.x,
    required this.y,
    required this.bornAt,
    required this.size,
    required this.pink,
    required this.behindComposer,
  });

  final double x;
  final double y;
  final double bornAt;
  final double size;
  final bool pink;
  final bool behindComposer;
}

/// Coordinates the single living Navi fairy across the entire [Workspace]:
/// - Perched gently at the top-left `TodoNavi` logo outside AI view.
/// - Swoops down into 3D orbit around the chat composer when entering AI view.
/// - Flies to the left of the latest AI reply and dances while speaking.
/// - Swoops smoothly back to the top-left logo upon leaving AI view.
class NaviStageController extends ChangeNotifier {
  final GlobalKey hostKey = GlobalKey(debugLabel: 'navi-stage-host');
  final GlobalKey brandAnchorKey = GlobalKey(debugLabel: 'navi-brand-anchor');

  /// Notifies only when Navi leaves or returns to the top-left logo perch.
  final ValueNotifier<bool> awayFromPerch = ValueNotifier<bool>(false);

  GlobalKey? _orbitComposerKey;
  bool _orbitIsHero = true;
  GlobalKey? _replyAnchorKey;
  GlobalKey? _chatViewportKey;

  bool _inAiView = false;
  bool _aiReady = false;
  bool _aiLocked = false;
  bool _aiHasMessages = false;
  bool _aiIsRunning = false;
  bool _aiInputFocused = false;

  // Live 60fps state in hostKey-local coordinates.
  bool initialized = false;
  NaviStageMode mode = NaviStageMode.perched;
  double x = 32;
  double y = 32;
  double z = 1.0;
  double size = 30;
  double facingSign = 1.0; // Strictly +1.0 (left) or -1.0 (right).
  double tilt = 0.0;
  double breath = 1.0;
  double shimmer = 0.5;
  double turnFlash = 0.0;
  double opacity = 1.0;
  bool excited = false;
  bool dancing = false;
  bool renderBehindComposer = false;
  double elapsed = 0;

  final List<NaviTrailMote> trail = [];

  double _vx = 0;
  double _vy = 0;
  double _turnFlashAt = -10.0;
  double _sparkleUntil = -10.0;
  double _lastTrailAt = -1.0;
  double _orbitPhase = 0.0;
  bool _isFlyingTransit = false;

  late final double _seedA;
  late final double _seedB;
  late final double _seedC;
  late final double _dirSign;

  NaviStageController() {
    final rng = math.Random();
    _seedA = rng.nextDouble() * math.pi * 2;
    _seedB = rng.nextDouble() * math.pi * 2;
    _seedC = rng.nextDouble() * math.pi * 2;
    _dirSign = rng.nextBool() ? 1.0 : -1.0;
  }

  GlobalKey? get orbitComposerKey => _orbitComposerKey;

  void setWorkspaceState({required bool inAiView}) {
    _inAiView = inAiView;
  }

  void setAiState({
    required bool ready,
    required bool locked,
    required bool hasMessages,
    required bool isRunning,
    required bool inputFocused,
  }) {
    _aiReady = ready;
    _aiLocked = locked;
    _aiHasMessages = hasMessages;
    _aiIsRunning = isRunning;
    _aiInputFocused = inputFocused;
  }

  void registerOrbitComposer(GlobalKey? key, {required bool isHero}) {
    _orbitComposerKey = key;
    _orbitIsHero = isHero;
  }

  void unregisterOrbitComposer(GlobalKey key) {
    if (_orbitComposerKey == key) {
      _orbitComposerKey = null;
    }
  }

  void registerReplyAnchor(GlobalKey? replyKey, GlobalKey? viewportKey) {
    _replyAnchorKey = replyKey;
    _chatViewportKey = viewportKey;
  }

  void unregisterReplyAnchor(GlobalKey replyKey) {
    if (_replyAnchorKey == replyKey) {
      _replyAnchorKey = null;
    }
  }

  void triggerSparkle() {
    _sparkleUntil = elapsed + 0.95;
  }

  Rect? _rectInHost(GlobalKey? key) {
    if (key == null) return null;
    final hostObj = hostKey.currentContext?.findRenderObject();
    final targetObj = key.currentContext?.findRenderObject();
    if (hostObj is! RenderBox ||
        targetObj is! RenderBox ||
        !hostObj.hasSize ||
        !targetObj.hasSize ||
        !hostObj.attached ||
        !targetObj.attached) {
      return null;
    }
    final topLeft = targetObj.localToGlobal(Offset.zero, ancestor: hostObj);
    return topLeft & targetObj.size;
  }

  ({double nx, double ny, double nz}) _sampleOrbit(double s) {
    final theta = s * 0.96 * _dirSign + _seedA;
    final nx = math.cos(theta) * 0.92 + 0.14 * math.sin(theta * 2.13 + _seedB);
    final nz = math.sin(theta) * 0.88 + 0.16 * math.cos(theta * 1.67 + _seedC);
    final ny = _orbitIsHero
        ? (0.58 * math.sin(theta * 1.55 + _seedB) +
              0.32 * math.cos(theta * 0.85 + _seedC))
        : (0.48 * math.sin(theta * 1.7 + _seedB) - 0.18);
    return (
      nx: nx.clamp(-1.05, 1.05),
      ny: ny.clamp(-1.0, 1.0),
      nz: nz.clamp(-1.0, 1.0),
    );
  }

  void _flipFacing(double nextSign) {
    if (facingSign != nextSign) {
      facingSign = nextSign;
      _turnFlashAt = elapsed;
    }
  }

  /// Advances physics by [dt] seconds and notifies visual overlays.
  void step(double dt) {
    final safeDt = dt.clamp(0.0, 0.05);
    elapsed += safeDt;

    final brandRect = _rectInHost(brandAnchorKey);
    final composerRect = _inAiView ? _rectInHost(_orbitComposerKey) : null;
    final replyRect = _inAiView ? _rectInHost(_replyAnchorKey) : null;
    final viewportRect = _inAiView ? _rectInHost(_chatViewportKey) : null;

    // Check if the latest AI reply anchor is mounted and inside the visible chat viewport.
    bool replyVisible = false;
    if (replyRect != null) {
      if (viewportRect != null) {
        replyVisible =
            replyRect.center.dy >= viewportRect.top + 8 &&
            replyRect.center.dy <= viewportRect.bottom - 56;
      } else {
        replyVisible = true;
      }
    }

    // Decide desired high-level choreography mode.
    final NaviStageMode nextMode;
    if (!_inAiView || _aiLocked || !_aiReady) {
      nextMode = NaviStageMode.perched;
    } else if (_aiHasMessages && replyVisible) {
      nextMode = NaviStageMode.speaking;
    } else if (composerRect != null) {
      nextMode = NaviStageMode.orbit;
    } else {
      nextMode = NaviStageMode.perched;
    }

    if (nextMode != mode) {
      mode = nextMode;
      _isFlyingTransit = true;
    }

    final orbitSpeed = (_aiInputFocused || _aiIsRunning) ? 1.38 : 0.92;
    _orbitPhase += safeDt * orbitSpeed;

    final sparkleBoost = elapsed < _sparkleUntil;
    double targetX = x;
    double targetY = y;
    double targetZ = 1.0;
    double targetSize = 30.0;
    double targetTilt = 0.0;
    double targetBreath = 1.0;
    double targetOpacity = 1.0;
    double? targetFacing;
    bool targetExcited = sparkleBoost;
    bool targetDancing = false;

    switch (mode) {
      case NaviStageMode.perched:
        final anchor = brandRect?.center ?? const Offset(32, 34);
        final swayX = sparkleBoost ? 6.5 : 4.8;
        final swayY = sparkleBoost ? 3.2 : 2.0;
        final t = elapsed * (sparkleBoost ? 4.2 : 2.2);
        targetX = anchor.dx + math.sin(t) * swayX;
        targetY = anchor.dy + math.sin(t * 2.0) * swayY + math.cos(t) * 0.7;
        targetZ = 1.0;
        targetSize = sparkleBoost ? 34.0 : 31.0;
        targetTilt = math.sin(t + 0.25) * (sparkleBoost ? 0.24 : 0.16);
        targetBreath = 1.0 + math.sin(t * 2.0) * (sparkleBoost ? 0.05 : 0.026);
        targetFacing = 1.0;
        targetOpacity = 1.0;

      case NaviStageMode.orbit:
        final rect = composerRect!;
        final rx = (rect.width * 0.50).clamp(130.0, 410.0);
        final ry = _orbitIsHero ? 74.0 : 40.0;
        final p = _sampleOrbit(_orbitPhase);
        final pNext = _sampleOrbit(_orbitPhase + 0.04);
        final ovx = (pNext.nx - p.nx) / 0.04;
        final ovy = (pNext.ny - p.ny) / 0.04;

        targetX = rect.center.dx + p.nx * rx;
        targetY = rect.center.dy + p.ny * ry + (_orbitIsHero ? -8.0 : -6.0);
        targetZ = p.nz;
        final depthT = (p.nz + 1.0) * 0.5;
        final baseSize = _orbitIsHero ? 56.0 : 44.0;
        targetSize = baseSize * (0.72 + 0.44 * depthT);
        targetOpacity = p.nz < 0 ? (0.76 + 0.18 * (p.nz + 1.0)) : 1.0;
        targetTilt = (ovx * 0.10 + ovy * 0.05).clamp(-0.20, 0.20);
        targetBreath =
            1.0 +
            math.sin(elapsed * (_aiInputFocused ? 14.0 : 9.0)) *
                (_aiInputFocused ? 0.036 : 0.025);
        if (ovx > 0.08) {
          targetFacing = -1.0;
        } else if (ovx < -0.08) {
          targetFacing = 1.0;
        }
        targetExcited = _aiInputFocused || _aiIsRunning || sparkleBoost;

      case NaviStageMode.speaking:
        final anchor = replyRect!.center;
        if (_aiIsRunning) {
          // Expressive joyful fairy dance while speaking!
          final d = elapsed * 4.5;
          final hop = math.sin(d * 1.15).abs();
          final loopX = math.sin(d * 0.92) * 7.5 + math.sin(d * 1.85) * 2.5;
          final loopY = -hop * 9.5 + math.cos(d * 1.35) * 3.0;
          targetX = anchor.dx + loopX;
          targetY = anchor.dy + loopY;
          targetZ = 1.0;
          targetSize = 44.0;
          targetTilt = math.sin(d * 1.15) * 0.22 + math.cos(d * 2.3) * 0.07;
          targetBreath = 1.0 + math.sin(d * 2.3) * 0.052;
          targetFacing = -1.0; // Faces right toward her reply text.
          targetExcited = true;
          targetDancing = true;
        } else {
          // Calm attentive hover beside her latest reply.
          final c = elapsed * 1.9;
          targetX = anchor.dx + math.sin(c) * 2.8;
          targetY = anchor.dy + math.sin(c * 2.0) * 2.5;
          targetZ = 1.0;
          targetSize = 41.0;
          targetTilt = math.sin(c + 0.3) * 0.085;
          targetBreath = 1.0 + math.sin(c * 2.1) * 0.024;
          targetFacing = -1.0;
          targetExcited = sparkleBoost;
        }
    }

    if (!initialized) {
      if (brandRect == null && composerRect == null && replyRect == null) {
        return;
      }
      x = targetX;
      y = targetY;
      z = targetZ;
      size = targetSize;
      tilt = targetTilt;
      breath = targetBreath;
      opacity = targetOpacity;
      if (targetFacing != null) facingSign = targetFacing;
      initialized = true;
      _isFlyingTransit = false;
    } else {
      final dx = targetX - x;
      final dy = targetY - y;
      final dist = math.sqrt(dx * dx + dy * dy);

      if (dist < 18.0 && _isFlyingTransit) {
        _isFlyingTransit = false;
      } else if (dist > 48.0) {
        _isFlyingTransit = true;
      }

      // Smooth spring-damped pursuit: graceful arc when swooping across workspace,
      // crisp responsive tracking once arrived in orbit/perch/speaking.
      final posRate = _isFlyingTransit
          ? 7.8
          : (mode == NaviStageMode.orbit ? 14.0 : 12.5);
      final alpha = 1.0 - math.exp(-posRate * safeDt);
      final prevX = x;
      final prevY = y;

      // Subtle fairy swoop lift when flying long horizontal distances.
      final arcLift = _isFlyingTransit
          ? -math.min(dist * 0.14, 34.0) * (1.0 - math.exp(-6.0 * safeDt))
          : 0.0;

      x += dx * alpha;
      y += dy * alpha + arcLift;
      z += (targetZ - z) * (1.0 - math.exp(-12.0 * safeDt));
      size += (targetSize - size) * (1.0 - math.exp(-9.0 * safeDt));
      opacity += (targetOpacity - opacity) * (1.0 - math.exp(-12.0 * safeDt));

      if (safeDt > 0.0001) {
        final instVx = (x - prevX) / safeDt;
        final instVy = (y - prevY) / safeDt;
        final vAlpha = 1.0 - math.exp(-14.0 * safeDt);
        _vx += (instVx - _vx) * vAlpha;
        _vy += (instVy - _vy) * vAlpha;
      }

      // During transit flight, face & bank into her actual flight vector!
      if (_isFlyingTransit && dist > 26.0) {
        if (_vx > 24.0) {
          _flipFacing(-1.0);
        } else if (_vx < -24.0) {
          _flipFacing(1.0);
        }
        final flightTilt = (_vx * 0.00042 + _vy * 0.00018).clamp(-0.24, 0.24);
        tilt += (flightTilt - tilt) * (1.0 - math.exp(-12.0 * safeDt));
      } else {
        if (targetFacing != null) {
          _flipFacing(targetFacing);
        }
        tilt += (targetTilt - tilt) * (1.0 - math.exp(-12.0 * safeDt));
      }

      breath += (targetBreath - breath) * (1.0 - math.exp(-12.0 * safeDt));
    }

    excited = targetExcited || _isFlyingTransit;
    dancing = targetDancing && !_isFlyingTransit;
    shimmer = 0.5 + 0.5 * math.sin(elapsed * (dancing ? 9.0 : 5.2));
    turnFlash = (1.0 - ((elapsed - _turnFlashAt) / 0.22)).clamp(0.0, 1.0);

    // 3D occlusion behind composer activates only when arrived in orbit and z < 0.
    final arrivedInOrbit =
        mode == NaviStageMode.orbit &&
        !_isFlyingTransit &&
        composerRect != null;
    renderBehindComposer = arrivedInOrbit && z < 0.0;

    // Update top-left perch occupancy (only notifies when away/home toggles).
    final away = mode != NaviStageMode.perched || _isFlyingTransit;
    if (awayFromPerch.value != away) {
      awayFromPerch.value = away;
    }

    // Emit pastel pink & cyan fairy dust motes during flight, orbit, and dance.
    final shouldEmitTrail =
        _isFlyingTransit ||
        mode == NaviStageMode.orbit ||
        dancing ||
        sparkleBoost;
    final trailInterval = _isFlyingTransit
        ? 0.032
        : dancing
        ? 0.055
        : 0.095;
    if (shouldEmitTrail && elapsed - _lastTrailAt > trailInterval) {
      _lastTrailAt = elapsed;
      final spreadX = dancing ? math.sin(elapsed * 13.0) * 6.0 : 0.0;
      trail.add(
        NaviTrailMote(
          x: x + spreadX,
          y: y + size * 0.12,
          bornAt: elapsed,
          size: (_isFlyingTransit || dancing ? 4.8 : 4.0) * (size / 44.0),
          pink: trail.length.isEven,
          behindComposer: renderBehindComposer,
        ),
      );
      if (trail.length > 22) {
        trail.removeAt(0);
      }
    }
    trail.removeWhere((m) => elapsed - m.bornAt > 0.90);

    notifyListeners();
  }

  @override
  void dispose() {
    awayFromPerch.dispose();
    super.dispose();
  }
}

/// Plain [InheritedWidget] exposing [NaviStageController] without rebuilding
/// descendants on 60fps animation frames.
class NaviStageScope extends InheritedWidget {
  const NaviStageScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final NaviStageController controller;

  static NaviStageController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NaviStageScope>()?.controller;

  @override
  bool updateShouldNotify(covariant NaviStageScope oldWidget) =>
      oldWidget.controller != controller;
}

/// Workspace-level host owning the single persistent living Navi fairy.
class NaviStageHost extends StatefulWidget {
  const NaviStageHost({super.key, required this.inAiView, required this.child});

  final bool inAiView;
  final Widget child;

  @override
  State<NaviStageHost> createState() => _NaviStageHostState();
}

class _NaviStageHostState extends State<NaviStageHost>
    with SingleTickerProviderStateMixin {
  final _controller = NaviStageController();
  Ticker? _ticker;
  Duration? _lastTick;

  bool get _isAutomatedTest => Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _controller.setWorkspaceState(inAiView: widget.inAiView);
    if (!_isAutomatedTest) {
      _ticker = createTicker(_onTick)..start();
    }
  }

  @override
  void didUpdateWidget(covariant NaviStageHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inAiView != widget.inAiView) {
      _controller.setWorkspaceState(inAiView: widget.inAiView);
    }
  }

  void _onTick(Duration timestamp) {
    final prev = _lastTick;
    _lastTick = timestamp;
    if (prev == null) return;
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final dt = (timestamp - prev).inMicroseconds / 1e6;
    _controller.step(dt);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final staticMode =
        _isAutomatedTest || MediaQuery.disableAnimationsOf(context);
    return NaviStageScope(
      controller: _controller,
      child: Stack(
        key: _controller.hostKey,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (!staticMode)
            Positioned.fill(
              child: IgnorePointer(
                child: _NaviFrontOverlay(controller: _controller),
              ),
            ),
        ],
      ),
    );
  }
}

/// Top-left `TodoNavi` brand perch in the sidebar.
/// When the persistent living Navi is active, she rests right here with small
/// hover motion; when she flies off to the AI assistant, a subtle starlight
/// nest remains so the user visibly sees she left her perch.
class NaviHomePerch extends StatelessWidget {
  const NaviHomePerch({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    final stage = NaviStageScope.maybeOf(context);
    final staticMode =
        Platform.environment.containsKey('FLUTTER_TEST') ||
        MediaQuery.disableAnimationsOf(context);
    if (stage == null || staticMode) {
      return BrandMark(size: size);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: stage.triggerSparkle,
        child: SizedBox(
          key: stage.brandAnchorKey,
          width: size,
          height: size,
          child: ValueListenableBuilder<bool>(
            valueListenable: stage.awayFromPerch,
            builder: (context, away, _) {
              return AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: away
                        ? [
                            (isDark
                                    ? const Color(0xFFF0ABFC)
                                    : const Color(0xFF6366F1))
                                .withValues(alpha: isDark ? 0.16 : 0.12),
                            Colors.transparent,
                          ]
                        : [
                            (isDark
                                    ? const Color(0xFF818CF8)
                                    : const Color(0xFF4F46E5))
                                .withValues(alpha: isDark ? 0.14 : 0.10),
                            Colors.transparent,
                          ],
                  ),
                  border: away
                      ? Border.all(
                          color:
                              (isDark
                                      ? const Color(0xFFE879F9)
                                      : const Color(0xFF818CF8))
                                  .withValues(alpha: 0.28),
                          width: 1,
                        )
                      : null,
                ),
                child: away
                    ? Center(
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                (isDark
                                        ? const Color(0xFFF5D0FE)
                                        : const Color(0xFF818CF8))
                                    .withValues(alpha: 0.55),
                          ),
                        ),
                      )
                    : null,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Shared visual renderer for the single living HD Navi sprite (zero flat squish).
class NaviFairySprite extends StatelessWidget {
  const NaviFairySprite({
    super.key,
    required this.size,
    required this.facingSign,
    required this.tilt,
    required this.breath,
    required this.shimmer,
    required this.turnFlash,
    required this.excited,
    required this.dancing,
    required this.opacity,
    required this.isDark,
  });

  final double size;
  final double facingSign;
  final double tilt;
  final double breath;
  final double shimmer;
  final double turnFlash;
  final bool excited;
  final bool dancing;
  final double opacity;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final glowScale = dancing ? 1.62 : 1.48;
    final boxSize = size * glowScale;
    final finalBreath = breath + turnFlash * 0.04;
    final primaryAlpha =
        ((dancing
                        ? 0.52
                        : excited
                        ? 0.42
                        : 0.28) *
                    (0.84 + 0.16 * shimmer) +
                turnFlash * 0.22)
            .clamp(0.0, 0.80);

    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: SizedBox(
        width: boxSize,
        height: boxSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: isDark
                        ? [
                            const Color(0xFFF0ABFC)
                                .withValues(alpha: primaryAlpha),
                            const Color(0xFF818CF8)
                                .withValues(alpha: excited ? 0.24 : 0.15),
                            const Color(0xFF38BDF8)
                                .withValues(alpha: dancing ? 0.14 : 0.06),
                            Colors.transparent,
                          ]
                        : [
                            const Color(0xFF4F46E5).withValues(
                              alpha: (primaryAlpha * 0.85).clamp(0.0, 0.65),
                            ),
                            const Color(0xFFC084FC)
                                .withValues(alpha: excited ? 0.24 : 0.16),
                            const Color(0xFF60A5FA).withValues(alpha: 0.08),
                            Colors.transparent,
                          ],
                    stops: const [0.0, 0.44, 0.72, 1.0],
                  ),
                ),
              ),
            ),
            Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..rotateZ(tilt)
                ..scaleByDouble(
                  facingSign * finalBreath,
                  finalBreath,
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
    );
  }
}

class _NaviFrontOverlay extends StatelessWidget {
  const _NaviFrontOverlay({required this.controller});

  final NaviStageController controller;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.initialized) return const SizedBox.shrink();
        final frontMotes = [
          for (final m in controller.trail)
            if (!m.behindComposer) m,
        ];
        final showSprite = !controller.renderBehindComposer;
        final boxSize = controller.size * (controller.dancing ? 1.62 : 1.48);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (frontMotes.isNotEmpty)
              Positioned.fill(
                child: CustomPaint(
                  painter: NaviTrailPainter(
                    motes: frontMotes,
                    now: controller.elapsed,
                    isDark: isDark,
                  ),
                ),
              ),
            if (showSprite)
              Positioned(
                left: controller.x - boxSize / 2,
                top: controller.y - boxSize / 2,
                child: NaviFairySprite(
                  size: controller.size,
                  facingSign: controller.facingSign,
                  tilt: controller.tilt,
                  breath: controller.breath,
                  shimmer: controller.shimmer,
                  turnFlash: controller.turnFlash,
                  excited: controller.excited,
                  dancing: controller.dancing,
                  opacity: controller.opacity,
                  isDark: isDark,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Paints Navi behind the floating AI composer during the `z < 0` half of her
/// 3D orbit, converting host coordinates seamlessly into local stage space.
class NaviBehindComposerLayer extends StatelessWidget {
  const NaviBehindComposerLayer({
    super.key,
    required this.controller,
    required this.stageKey,
  });

  final NaviStageController controller;
  final GlobalKey stageKey;

  Offset? _hostToStageOffset(double hx, double hy) {
    final hostObj = controller.hostKey.currentContext?.findRenderObject();
    final stageObj = stageKey.currentContext?.findRenderObject();
    if (hostObj is! RenderBox ||
        stageObj is! RenderBox ||
        !hostObj.hasSize ||
        !stageObj.hasSize ||
        !hostObj.attached ||
        !stageObj.attached) {
      return null;
    }
    final global = hostObj.localToGlobal(Offset(hx, hy));
    return stageObj.globalToLocal(global);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.initialized) return const SizedBox.shrink();
        final backMotes = <NaviTrailMote>[];
        for (final m in controller.trail) {
          if (!m.behindComposer) continue;
          final local = _hostToStageOffset(m.x, m.y);
          if (local != null) {
            backMotes.add(
              NaviTrailMote(
                x: local.dx,
                y: local.dy,
                bornAt: m.bornAt,
                size: m.size,
                pink: m.pink,
                behindComposer: true,
              ),
            );
          }
        }

        final showSprite = controller.renderBehindComposer;
        final localPos = showSprite
            ? _hostToStageOffset(controller.x, controller.y)
            : null;
        if (backMotes.isEmpty && localPos == null) {
          return const SizedBox.shrink();
        }

        final boxSize = controller.size * (controller.dancing ? 1.62 : 1.48);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (backMotes.isNotEmpty)
              Positioned.fill(
                child: CustomPaint(
                  painter: NaviTrailPainter(
                    motes: backMotes,
                    now: controller.elapsed,
                    isDark: isDark,
                  ),
                ),
              ),
            if (localPos != null)
              Positioned(
                left: localPos.dx - boxSize / 2,
                top: localPos.dy - boxSize / 2,
                child: NaviFairySprite(
                  size: controller.size,
                  facingSign: controller.facingSign,
                  tilt: controller.tilt,
                  breath: controller.breath,
                  shimmer: controller.shimmer,
                  turnFlash: controller.turnFlash,
                  excited: controller.excited,
                  dancing: controller.dancing,
                  opacity: controller.opacity,
                  isDark: isDark,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Paints fading pastel fairy-dust motes in local coordinate space.
class NaviTrailPainter extends CustomPainter {
  const NaviTrailPainter({
    required this.motes,
    required this.now,
    required this.isDark,
  });

  final List<NaviTrailMote> motes;
  final double now;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final mote in motes) {
      final age = (now - mote.bornAt).clamp(0.0, 0.90);
      final life = (1.0 - age / 0.90).clamp(0.0, 1.0);
      if (life <= 0.02) continue;
      final center = Offset(mote.x, mote.y + age * 10);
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
  bool shouldRepaint(covariant NaviTrailPainter oldDelegate) => true;
}
