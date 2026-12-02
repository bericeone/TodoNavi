import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show MatrixUtils, PipelineOwner, RenderFlow, RenderObjectVisitor;
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;

import '../../app/sound_service.dart';
import '../branding/brand_mark.dart';
import 'navi_avatar.dart';
import 'navi_flight_particles.dart';

/// Current choreography state of the single persistent Navi across the app.
enum NaviStageMode {
  /// Resting gently in the top-left `TodoNavi` brand perch with small hover motion.
  perched,

  /// Orbiting in 3D around the AI chat composer (front & behind occlusion).
  orbit,

  /// Positioned on the left side of the latest AI reply, dancing while speaking.
  speaking,

  /// Swooped out to deliver an active reminder beside the floating reminder card.
  reminding,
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
  GlobalKey? _reminderAnchorKey;

  bool _inAiView = false;
  bool _aiReady = false;
  bool _aiLocked = false;
  bool _aiHasMessages = false;
  bool _aiIsRunning = false;
  bool _aiInputFocused = false;
  bool _reminderActive = false;
  bool _pendingReminderEdgeLaunch = false;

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

  final trail = NaviFlightTrail();

  double _vx = 0;
  double _vy = 0;
  double _turnFlashAt = -10.0;
  double _sparkleUntil = -10.0;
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

  void registerReminderAnchor(GlobalKey? anchorKey) {
    _reminderAnchorKey = anchorKey;
  }

  void unregisterReminderAnchor(GlobalKey anchorKey) {
    if (_reminderAnchorKey == anchorKey) {
      _reminderAnchorKey = null;
    }
  }

  /// Activates or clears Navi's reminder-delivery choreography.
  /// When [arrivalPulse] is true, Navi bursts with extra sparkles and excitement.
  void setReminderState({
    required bool active,
    bool arrivalPulse = false,
  }) {
    final becameActive = active && !_reminderActive;
    _reminderActive = active;
    if (becameActive) {
      _pendingReminderEdgeLaunch = true;
      _sparkleUntil = elapsed + 1.4;
    } else if (active && arrivalPulse) {
      _sparkleUntil = elapsed + 1.1;
    }
  }

  void triggerSparkle() {
    _sparkleUntil = elapsed + 0.95;
    SoundService.instance.playNaviPoke();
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
    final reminderRect = _reminderActive ? _rectInHost(_reminderAnchorKey) : null;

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
    if (_reminderActive && reminderRect != null) {
      nextMode = NaviStageMode.reminding;
    } else if (!_inAiView || _aiLocked || !_aiReady) {
      nextMode = NaviStageMode.perched;
    } else if (_aiHasMessages && replyVisible) {
      nextMode = NaviStageMode.speaking;
    } else if (composerRect != null) {
      nextMode = NaviStageMode.orbit;
    } else {
      nextMode = NaviStageMode.perched;
    }

    if (nextMode != mode) {
      final previousMode = mode;
      mode = nextMode;
      _isFlyingTransit = true;
      if (initialized &&
          previousMode != NaviStageMode.reminding &&
          nextMode != NaviStageMode.reminding) {
        if (previousMode == NaviStageMode.perched &&
            nextMode != NaviStageMode.perched) {
          SoundService.instance.play(AppSound.naviFlyIn);
        } else if (previousMode != NaviStageMode.perched &&
            nextMode == NaviStageMode.perched) {
          SoundService.instance.play(AppSound.naviFlyOut);
        }
      }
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

      case NaviStageMode.reminding:
        final anchor = reminderRect!.center;
        final d = elapsed * (sparkleBoost ? 4.4 : 2.9);
        final hop = sparkleBoost ? math.sin(d * 1.2).abs() * 7.5 : 0.0;
        targetX = anchor.dx + math.sin(d) * (sparkleBoost ? 6.0 : 3.8);
        targetY =
            anchor.dy -
            hop +
            math.sin(d * 2.0) * (sparkleBoost ? 3.8 : 2.8) +
            math.cos(d) * 1.1;
        targetZ = 1.0;
        targetSize = sparkleBoost ? 50.0 : 46.0;
        targetTilt = math.sin(d + 0.3) * (sparkleBoost ? 0.22 : 0.13);
        targetBreath =
            1.0 + math.sin(d * 2.2) * (sparkleBoost ? 0.055 : 0.032);
        targetFacing = -1.0; // Faces right toward the reminder bubble.
        targetOpacity = 1.0;
        targetExcited = true;
        targetDancing = sparkleBoost;
    }

    if (!initialized) {
      if (brandRect == null &&
          composerRect == null &&
          replyRect == null &&
          reminderRect == null) {
        return;
      }
      if (mode == NaviStageMode.reminding && _pendingReminderEdgeLaunch) {
        final hostObj = hostKey.currentContext?.findRenderObject();
        final hostWidth = hostObj is RenderBox && hostObj.hasSize
            ? hostObj.size.width
            : targetX + 120.0;
        x = hostWidth + 42.0;
        y = (targetY - 64.0).clamp(16.0, double.infinity);
        _pendingReminderEdgeLaunch = false;
        _isFlyingTransit = true;
      } else {
        x = targetX;
        y = targetY;
        _isFlyingTransit = false;
      }
      z = targetZ;
      size = targetSize;
      tilt = targetTilt;
      breath = targetBreath;
      opacity = targetOpacity;
      if (targetFacing != null) facingSign = targetFacing;
      initialized = true;
    } else {
      if (mode == NaviStageMode.reminding && _pendingReminderEdgeLaunch) {
        _pendingReminderEdgeLaunch = false;
        _isFlyingTransit = true;
      }
      final dx = targetX - x;
      final dy = targetY - y;
      final dist = math.sqrt(dx * dx + dy * dy);

      if (dist < 18.0 && _isFlyingTransit) {
        _isFlyingTransit = false;
      } else if (dist > 48.0) {
        _isFlyingTransit = true;
      }

      // Smooth spring-damped pursuit: graceful arc when swooping across workspace,
      // crisp responsive tracking once arrived in orbit/perch/speaking/reminding.
      final posRate = _isFlyingTransit
          ? (mode == NaviStageMode.reminding ? 9.2 : 7.8)
          : (mode == NaviStageMode.orbit ? 14.0 : 12.5);
      final alpha = 1.0 - math.exp(-posRate * safeDt);
      final prevX = x;
      final prevY = y;

      // Subtle fairy swoop lift when flying long horizontal distances.
      final arcFactor = mode == NaviStageMode.reminding ? 0.20 : 0.14;
      final arcCap = mode == NaviStageMode.reminding ? 52.0 : 34.0;
      final arcLift = _isFlyingTransit
          ? -math.min(dist * arcFactor, arcCap) * (1.0 - math.exp(-6.0 * safeDt))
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

    trail.update(
      position: Offset(x, y),
      size: size,
      now: elapsed,
      emitting:
          _isFlyingTransit ||
          mode == NaviStageMode.orbit ||
          dancing ||
          sparkleBoost,
      behindComposer: renderBehindComposer,
    );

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
          RepaintBoundary(child: widget.child),
          if (!staticMode)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: _NaviFlightLayer(controller: _controller),
                ),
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

/// Paints Navi between the chat background and the floating composer.
class NaviBehindComposerLayer extends StatelessWidget {
  const NaviBehindComposerLayer({
    super.key,
    required this.controller,
    required this.stageKey,
  });

  final NaviStageController controller;
  final GlobalKey stageKey;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: _NaviFlightLayer(controller: controller, stageKey: stageKey),
    );
  }
}

class _NaviFlightLayer extends StatelessWidget {
  const _NaviFlightLayer({required this.controller, this.stageKey});

  final NaviStageController controller;

  // Null for the front layer, which already uses the host's coordinates.
  final GlobalKey? stageKey;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        CustomPaint(
          painter: _NaviTrailPainter(
            controller: controller,
            stageKey: stageKey,
            isDark: isDark,
          ),
        ),
        _NaviSpriteFlow(
          motion: _NaviFlightMotion(controller, stageKey),
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              CustomPaint(painter: _NaviGlowPainter(controller, isDark)),
              Flow(
                clipBehavior: Clip.none,
                delegate: _NaviSpriteMotion(controller),
                children: [
                  Image.asset(
                    NaviAvatar.asset,
                    width: _spriteSize,
                    height: _spriteSize,
                    filterQuality: FilterQuality.high,
                    semanticLabel: 'Navi',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// Keep layout fixed. The flight transform scales this reference to Navi's
// current size, including the glow, and applies opacity to both together.
const _spriteSize = 44.0;
const _spriteBounds = _spriteSize * 1.62;

Matrix4? _hostToComposerTransform(
  NaviStageController controller,
  GlobalKey stageKey,
) {
  final host = controller.hostKey.currentContext?.findRenderObject();
  final stage = stageKey.currentContext?.findRenderObject();
  if (host is! RenderBox ||
      stage is! RenderBox ||
      !host.hasSize ||
      !stage.hasSize ||
      !host.attached ||
      !stage.attached) {
    return null;
  }
  return Matrix4.tryInvert(stage.getTransformTo(host));
}

class _NaviSpriteFlow extends Flow {
  _NaviSpriteFlow({required _NaviFlightMotion motion, required Widget child})
    : super(delegate: motion, clipBehavior: Clip.none, children: [child]);

  @override
  RenderFlow createRenderObject(BuildContext context) =>
      _RenderNaviSpriteFlow(delegate as _NaviFlightMotion);
}

class _RenderNaviSpriteFlow extends RenderFlow {
  _RenderNaviSpriteFlow(_NaviFlightMotion motion)
    : super(delegate: motion, clipBehavior: Clip.none);

  _NaviFlightMotion get _motion => super.delegate as _NaviFlightMotion;

  @override
  set delegate(FlowDelegate value) {
    final oldController = _motion.controller;
    super.delegate = value;
    if (attached && oldController != _motion.controller) {
      oldController.removeListener(_updateSemantics);
      _motion.controller.addListener(_updateSemantics);
    }
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.controller.addListener(_updateSemantics);
  }

  @override
  void detach() {
    _motion.controller.removeListener(_updateSemantics);
    super.detach();
  }

  void _updateSemantics() {
    if (SemanticsBinding.instance.semanticsEnabled) markNeedsSemanticsUpdate();
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    // Flow retains both copies for painting, but only the visible sprite
    // belongs in the accessibility tree.
    if (_motion.spriteCenter != null) super.visitChildrenForSemantics(visitor);
  }
}

class _NaviFlightMotion extends FlowDelegate {
  _NaviFlightMotion(this.controller, this.stageKey)
    : super(repaint: controller);

  final NaviStageController controller;
  final GlobalKey? stageKey;

  Offset? get spriteCenter {
    final key = stageKey;
    if (!controller.initialized ||
        controller.renderBehindComposer != (key != null) ||
        (controller.opacity * 255).round() <= 0) {
      return null;
    }
    final center = Offset(controller.x, controller.y);
    if (key == null) return center;
    final transform = _hostToComposerTransform(controller, key);
    if (transform == null) return null;
    return MatrixUtils.transformPoint(transform, center);
  }

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(
        width: _spriteBounds,
        height: _spriteBounds,
      );

  @override
  void paintChildren(FlowPaintingContext context) {
    final center = spriteCenter;
    if (center == null) return;
    final scale = controller.size / _spriteSize;
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-_spriteBounds / 2, -_spriteBounds / 2, 0, 1),
      opacity: controller.opacity.clamp(0.0, 1.0),
    );
  }

  @override
  bool shouldRepaint(covariant _NaviFlightMotion oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.stageKey != stageKey;
}

class _NaviSpriteMotion extends FlowDelegate {
  _NaviSpriteMotion(this.controller) : super(repaint: controller);

  final NaviStageController controller;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(width: _spriteSize, height: _spriteSize);

  @override
  void paintChildren(FlowPaintingContext context) {
    final center = context.size.center(Offset.zero);
    final breath = controller.breath + controller.turnFlash * 0.04;
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..rotateZ(controller.tilt)
        ..scaleByDouble(controller.facingSign * breath, breath, 1, 1)
        ..translateByDouble(-_spriteSize / 2, -_spriteSize / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(covariant _NaviSpriteMotion oldDelegate) =>
      oldDelegate.controller != controller;
}

class _NaviGlowPainter extends CustomPainter {
  _NaviGlowPainter(this.controller, this.isDark) : super(repaint: controller);

  final NaviStageController controller;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final dancing = controller.dancing;
    final excited = controller.excited;
    final alpha =
        ((dancing
                        ? 0.52
                        : excited
                        ? 0.42
                        : 0.28) *
                    (0.84 + 0.16 * controller.shimmer) +
                controller.turnFlash * 0.22)
            .clamp(0.0, 0.80);
    final center = size.center(Offset.zero);
    final radius = _spriteSize * (dancing ? 1.62 : 1.48) / 2;
    final gradient = RadialGradient(
      colors: isDark
          ? [
              const Color(0xFFF0ABFC).withValues(alpha: alpha),
              const Color(0xFF818CF8).withValues(alpha: excited ? 0.24 : 0.15),
              const Color(0xFF38BDF8).withValues(alpha: dancing ? 0.14 : 0.06),
              Colors.transparent,
            ]
          : [
              const Color(0xFF4F46E5)
                  .withValues(alpha: (alpha * 0.85).clamp(0.0, 0.65)),
              const Color(0xFFC084FC).withValues(alpha: excited ? 0.24 : 0.16),
              const Color(0xFF60A5FA).withValues(alpha: 0.08),
              Colors.transparent,
            ],
      stops: const [0.0, 0.44, 0.72, 1.0],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = gradient.createShader(
          Rect.fromCircle(center: center, radius: radius),
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _NaviGlowPainter oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.isDark != isDark;
}

class _NaviTrailPainter extends CustomPainter {
  _NaviTrailPainter({
    required this.controller,
    required this.stageKey,
    required this.isDark,
  }) : _renderer = NaviFlightParticleRenderer(isDark: isDark),
       super(repaint: controller);

  final NaviStageController controller;
  final GlobalKey? stageKey;
  final bool isDark;
  final NaviFlightParticleRenderer _renderer;

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.initialized || controller.trail.particles.isEmpty) return;
    final key = stageKey;
    final transform = key == null
        ? null
        : _hostToComposerTransform(controller, key);
    if (key != null && transform == null) return;

    for (final particle in controller.trail.particles) {
      if (particle.behindComposer != (key != null)) continue;
      final origin = transform == null
          ? particle.origin
          : MatrixUtils.transformPoint(transform, particle.origin);
      _renderer.paint(canvas, particle, origin, controller.elapsed);
    }
  }

  @override
  bool shouldRepaint(covariant _NaviTrailPainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.stageKey != stageKey ||
      oldDelegate.isDark != isDark;
}
