import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';

class WindowsWindowChrome extends StatefulWidget {
  const WindowsWindowChrome({
    super.key,
    required this.dragStart,
    required this.child,
  });

  final double dragStart;
  final Widget child;

  static double topInsetOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_WindowChromeInset>()
          ?.height ??
      0;

  @override
  State<WindowsWindowChrome> createState() => _WindowsWindowChromeState();
}

class _WindowChromeInset extends InheritedWidget {
  const _WindowChromeInset({required this.height, required super.child});

  final double height;

  @override
  bool updateShouldNotify(_WindowChromeInset oldWidget) =>
      oldWidget.height != height;
}

class _WindowsWindowChromeState extends State<WindowsWindowChrome> {
  static const _channel = MethodChannel('life_manager/window_frame');
  static const _height = 36.0;
  static const _top = 4.0;
  static const _right = 8.0;
  static const _buttonWidth = 42.0;

  bool _enabled = false;
  bool _maximized = false;
  bool _hoveringMaximize = false;
  int _configuration = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onWindowEvent);
    _configure();
  }

  @override
  void didUpdateWidget(covariant WindowsWindowChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dragStart != widget.dragStart) _configure();
  }

  Future<void> _configure() async {
    final configuration = ++_configuration;
    try {
      final maximized = await _channel.invokeMethod<bool>('configure', [
        _height,
        _top,
        _right,
        _buttonWidth,
        widget.dragStart,
      ]);
      if (!mounted || configuration != _configuration || maximized == null) {
        return;
      }
      if (!_enabled || maximized != _maximized) {
        setState(() {
          _enabled = true;
          _maximized = maximized;
        });
      }
    } on MissingPluginException {
      // A runner without custom chrome continues using its system title bar.
    } on PlatformException catch (error) {
      debugPrint('Could not configure the Windows frame: ${error.message}');
    }
  }

  Future<void> _onWindowEvent(MethodCall call) async {
    final value = call.arguments;
    if (!mounted || value is! bool) return;
    switch (call.method) {
      case 'maximized':
        if (value != _maximized) setState(() => _maximized = value);
      case 'maximizeHover':
        if (value != _hoveringMaximize) {
          setState(() => _hoveringMaximize = value);
        }
    }
  }

  Future<void> _send(String method) async {
    try {
      if (method == 'toggleMaximize') {
        final maximized = await _channel.invokeMethod<bool>(method);
        if (mounted && maximized != null && maximized != _maximized) {
          setState(() => _maximized = maximized);
        }
      } else {
        await _channel.invokeMethod<void>(method);
      }
    } on PlatformException catch (error) {
      debugPrint('Windows window command failed: ${error.message}');
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Widget _captionButton({
    required IconData icon,
    required String label,
    required String command,
    bool hovered = false,
    bool destructive = false,
  }) {
    final ink = OnetakeTheme.of(context).ink;
    final hoverColor = destructive
        ? const Color(0xFFC42B1C)
        : ink.withValues(alpha: 0.10);
    return IconButton(
      key: ValueKey(command),
      icon: Icon(icon, size: 15, semanticLabel: label),
      onPressed: () => _send(command),
      style: ButtonStyle(
        fixedSize: const WidgetStatePropertyAll(
          Size(_buttonWidth, _height - _top),
        ),
        minimumSize: const WidgetStatePropertyAll(Size.zero),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          return hovered || states.contains(WidgetState.hovered)
              ? hoverColor
              : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          return destructive && states.contains(WidgetState.hovered)
              ? Colors.white
              : ink;
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _WindowChromeInset(
      height: _enabled ? _height : 0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_enabled)
            Positioned(
              top: _top,
              right: _right,
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  textDirection: TextDirection.ltr,
                  children: [
                    _captionButton(
                      icon: Icons.remove_rounded,
                      label: tr('Minimize window', '最小化窗口'),
                      command: 'minimize',
                    ),
                    _captionButton(
                      icon: _maximized
                          ? Icons.filter_none_rounded
                          : Icons.crop_square_rounded,
                      label: _maximized
                          ? tr('Restore window', '还原窗口')
                          : tr('Maximize window', '最大化窗口'),
                      command: 'toggleMaximize',
                      hovered: _hoveringMaximize,
                    ),
                    _captionButton(
                      icon: Icons.close_rounded,
                      label: tr('Close window', '关闭窗口'),
                      command: 'close',
                      destructive: true,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
