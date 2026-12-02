import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'features/shared/week_start_localizations.dart';
import 'features/shared/desktop_tooltip_theme.dart';
import 'features/shared/windows_window_chrome.dart';
import 'l10n/app_locale.dart';
import 'l10n/failure_message.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_controller.dart';
import 'app/privacy_manager.dart';
import 'app/reminder_coordinator.dart';
import 'app/sound_service.dart';
import 'data/app_database.dart';
import 'data/widget_configuration_store.dart';
import 'data/appearance_preference_store.dart';
import 'data/calendar_preference_store.dart';
import 'data/backup_service.dart';
import 'data/life_repository.dart';
import 'data/migration_gate.dart';
import 'data/privacy_store.dart';
import 'data/profile_paths.dart';
import 'data/software_update_service.dart';
import 'domain/appearance.dart';
import 'theme/onetake_theme.dart';
import 'features/shared/onetake_motion.dart';
import 'features/workspace/workspace.dart';
import 'features/settings/privacy_dialog.dart';
import 'features/settings/settings_transfer.dart';
import 'features/widget/desktop_widget.dart';
import 'features/widget/native_widget_service.dart';
import 'features/widget/macos_widget_bridge.dart';
import 'domain/widget_configuration.dart';

Future<void> main(List<String> args) => _startApplication(args);

Future<void> _startApplication(
  List<String> args, {
  bool migrationApproved = false,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppearancePreferenceStore? earlyAppearanceStore;
  try {
    earlyAppearanceStore = await AppearancePreferenceStore.openDefault();
    AppLocale.current = await earlyAppearanceStore.loadLanguage();
  } catch (failure) {
    AppLocale.current = AppLanguage.zh;
    debugPrint('Could not load the display language at startup: $failure');
  }
  final privacyStore = await PrivacyStore.openDefault();
  late final PrivacySettings privacySettings;
  try {
    privacySettings = await privacyStore.load();
    if (privacySettings.enabled && privacySettings.lockOnLaunch) {
      await privacyStore.setSession(unlocked: false);
    }
  } catch (_) {
    runApp(
      MaterialApp(
        locale: AppLocale.locale,
        supportedLocales: _supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Center(
            child: Text(
              tr(
                'Privacy settings could not be read. Restore the settings from a trusted backup before opening TodoNavi.',
                '无法读取隐私设置。请在打开 TodoNavi 前从受信任的备份恢复设置。',
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  final root = ProfilePaths.dataRoot();
  final freshDatabase = AppDatabase.fileInDataRoot(root);
  final legacyDatabase = ProfilePaths.legacyDatabaseIn(root);
  final offerLegacyImport =
      !ProfilePaths.usesLegacyProfileIn(root) &&
      !await freshDatabase.exists() &&
      await legacyDatabase.exists();
  final databaseFile = await AppDatabase.defaultFile();
  final backupService = BackupService(databaseFile);
  late final AppDatabase database;
  try {
    if (await backupService.pendingRestoreName() != null) {
      final companion = NativeWidgetService();
      if (companion.isAvailable) {
        await companion.close();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      await backupService.applyScheduledRestore(
        appSchemaVersion: AppDatabase.currentSchemaVersion,
      );
    }
    final olderSchema = await MigrationGate.olderSchema(databaseFile);
    if (olderSchema != null && olderSchema > 0 && !migrationApproved) {
      runApp(_MigrationApprovalApp(arguments: args, olderSchema: olderSchema));
      return;
    }
    // A schema-0 file is not a valid managed backup. Its creation transaction
    // must validate/recover it first, without deleting or replacing the file.
    if (olderSchema != 0) {
      await backupService.ensureAutomaticBackup(
        appSchemaVersion: AppDatabase.currentSchemaVersion,
      );
    }
    database = await AppDatabase.openDefault();
  } catch (failure) {
    runApp(
      _StartupFailureApp(
        backupService: backupService,
        hasPendingRestore: await backupService.hasScheduledRestore(),
        arguments: args,
        failure: failureMessage(
          failure,
          'Could not prepare the TodoNavi database.',
          '无法准备 TodoNavi 数据库。',
        ),
      ),
    );
    return;
  }
  final privacy = PrivacyManager(privacyStore, privacySettings);
  privacy.startInactivityCheck();
  final appearanceStore =
      earlyAppearanceStore ?? await AppearancePreferenceStore.openDefault();
  final calendarPreferenceStore = await CalendarPreferenceStore.openDefault();
  unawaited(SoundService.instance.initialize());
  final controller = AppController(
    LifeRepository(database),
    appearanceStore: appearanceStore,
    calendarPreferenceStore: calendarPreferenceStore,
    backupService: backupService,
    widgetStore: WidgetConfigurationStore(databaseFile.parent),
  );
  var controllerInitialized = false;
  try {
    await controller.initialize();
    controllerInitialized = true;
    final restoredSettings = await backupService.restoredPortableSettings();
    if (restoredSettings != null) {
      final transfer = SettingsTransfer.decode(restoredSettings);
      await transfer.applyTo(controller, transfer.categories.keys.toSet());
      // Do not open the app with a replayable personalization receipt. If
      // finalization fails, startup stops before the user can make new edits.
      await backupService.markRestoreOpened();
    }
  } catch (failure) {
    controller.dispose();
    await database.close();
    privacy.dispose();
    runApp(
      _StartupFailureApp(
        backupService: backupService,
        hasPendingRestore: await backupService.hasScheduledRestore(),
        arguments: args,
        failure: controllerInitialized
            ? failureMessage(
                failure,
                'Database opened, but restored personalization could not be finalized.',
                '数据库已打开，但无法完成个性化设置恢复。',
              )
            : failureMessage(
                failure,
                'Database or profile settings could not be loaded.',
                '无法加载数据库或配置文件设置。',
              ),
        databaseOpened: controllerInitialized,
      ),
    );
    return;
  }
  try {
    await backupService.markRestoreOpened();
  } catch (_) {
    // A status receipt must never block access to a verified database.
  }
  if (Platform.isWindows && !SoftwareUpdateService.forkUpdatesDisabled) {
    unawaited(_checkUpdatesInBackground());
  }
  if (Platform.isMacOS) {
    try {
      await MacOSWidgetBridge(
        controller,
        privacy,
        WidgetConfigurationStore(databaseFile.parent),
      ).start();
    } catch (failure) {
      debugPrint('Could not initialize macOS floating widgets: $failure');
      stderr.writeln('Could not initialize macOS floating widgets: $failure');
    }
  }
  if (Platform.isWindows) {
    final companion = NativeWidgetService();
    if (companion.isAvailable && kReleaseMode) {
      try {
        await companion.synchronizeStartup();
      } catch (failure) {
        debugPrint('Could not synchronize widget startup: $failure');
      }
      try {
        await companion.restoreEnabledWidgets();
      } catch (failure) {
        debugPrint('Could not restore enabled widgets: $failure');
      }
    }
    if (companion.isAvailable &&
        ((await controller.repository.notificationSettings()).enabled ||
            await controller.repository.hasEventReminders() ||
            await controller.repository.hasTaskReminders())) {
      try {
        await companion.ensureRemindersRunning();
      } catch (failure) {
        debugPrint('Could not start reminder companion: $failure');
      }
    }
  }
  final taskArgument = args.indexOf('--task-id');
  if (taskArgument >= 0 && taskArgument + 1 < args.length) {
    controller.select(args[taskArgument + 1]);
  }
  final legacyWidgetMode =
      Platform.isWindows && args.contains('--legacy-flutter-widget');
  final reminderCoordinator = ReminderCoordinator(
    appController: controller,
    privacyManager: privacy,
  );
  if (!legacyWidgetMode) {
    unawaited(reminderCoordinator.initialize());
  }
  runApp(
    ProviderScope(
      overrides: [
        appControllerProvider.overrideWith((ref) => controller),
        privacyManagerProvider.overrideWith((ref) => privacy),
        reminderCoordinatorProvider.overrideWith((ref) => reminderCoordinator),
      ],
      child: legacyWidgetMode && !privacy.enabled
          ? DesktopWidgetApp(
              diagnostics: args.contains('--widget-diagnostics'),
              onExit: () async {
                await database.close();
                exit(0);
              },
            )
          : LifeManagerApp(
              databaseFile: databaseFile,
              appearanceFile: appearanceStore.file,
              openAppearance: args.contains('--appearance'),
              initialNavigation:
                  args.contains('--navigate') &&
                      args.indexOf('--navigate') + 1 < args.length
                  ? args[args.indexOf('--navigate') + 1]
                  : null,
              editWidget: args.contains('--edit-widget')
                  ? (args.contains('calendar')
                        ? DesktopWidgetKind.calendar
                        : DesktopWidgetKind.tasks)
                  : null,
              legacyImportFile: offerLegacyImport ? legacyDatabase : null,
            ),
    ),
  );
}

Future<void> _checkUpdatesInBackground() async {
  final service = SoftwareUpdateService();
  try {
    final store = UpdatePreferenceStore.forActiveProfile();
    final preferences = await store.load();
    if (!preferences.automaticChecks ||
        (preferences.lastChecked != null &&
            DateTime.now().toUtc().difference(preferences.lastChecked!) <
                const Duration(hours: 24))) {
      return;
    }
    final version = await const MethodChannel('life_manager/window_theme')
        .invokeMethod<String>('getVersion');
    if (version == null) return;
    await service.check(
      currentVersion: version,
      channel: preferences.channel,
      portable:
          ProfilePaths.portableDirectoryIn(
            ProfilePaths.dataRoot(),
            Platform.resolvedExecutable,
          ) !=
          null,
    );
    await store.save(preferences.copyWith(lastChecked: DateTime.now().toUtc()));
  } catch (error) {
    debugPrint('Background update check failed: $error');
  } finally {
    service.close();
  }
}

const _supportedLocales = [Locale('zh', 'CN'), Locale('en', 'US')];

class _MigrationApprovalApp extends StatefulWidget {
  const _MigrationApprovalApp({
    required this.arguments,
    required this.olderSchema,
  });
  final List<String> arguments;
  final int olderSchema;

  @override
  State<_MigrationApprovalApp> createState() => _MigrationApprovalAppState();
}

class _MigrationApprovalAppState extends State<_MigrationApprovalApp> {
  bool busy = false;

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: AppLocale.locale,
    supportedLocales: _supportedLocales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 480,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storage_outlined, size: 40),
                const SizedBox(height: 16),
                Text(tr('Database upgrade required', '需要升级数据库')),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'This database uses schema ${widget.olderSchema}. TodoNavi will create and verify a Before upgrade backup, then migrate it to schema ${AppDatabase.currentSchemaVersion}. If backup or migration fails, the workspace will not open. Your data will not be reset.',
                    '当前数据库结构版本为 ${widget.olderSchema}。TodoNavi 将先创建并校验一份「升级前」备份，再将其迁移至版本 ${AppDatabase.currentSchemaVersion}。若备份或迁移失败，工作区将不会打开，你的数据也不会被重置。',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          await _startApplication(
                            widget.arguments,
                            migrationApproved: true,
                          );
                        },
                  child: Text(
                    tr('Back up and upgrade database', '备份并升级数据库'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: busy ? null : () => exit(0),
                  child: Text(tr('Exit without changes', '不做更改并退出')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _StartupFailureApp extends StatefulWidget {
  const _StartupFailureApp({
    required this.backupService,
    required this.hasPendingRestore,
    required this.arguments,
    required this.failure,
    this.databaseOpened = false,
  });
  final BackupService backupService;
  final bool hasPendingRestore;
  final List<String> arguments;
  final String failure;
  final bool databaseOpened;

  @override
  State<_StartupFailureApp> createState() => _StartupFailureAppState();
}

class _StartupFailureAppState extends State<_StartupFailureApp> {
  bool busy = false;
  String? error;

  Future<void> _cancelRestore() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.backupService.cancelScheduledRestore();
      await main(widget.arguments);
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failureMessage(
            failure,
            'Could not cancel the scheduled restore.',
            '无法取消已安排的恢复。',
          );
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: AppLocale.locale,
    supportedLocales: _supportedLocales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.databaseOpened
                    ? tr(
                        'The database opened, but restored personalization could not be applied. The main app was not started. Your Before Restore database and settings recovery files remain available.',
                        '数据库已打开，但无法应用恢复的个性化设置，主程序未启动。你的「恢复前」数据库与设置恢复文件仍然保留可用。',
                      )
                    : tr(
                        'TodoNavi could not prepare its database. The main app was not started. Review the error below before retrying.',
                        'TodoNavi 无法准备数据库，主程序未启动。请先查看下方错误信息后再重试。',
                      ),
              ),
              const SizedBox(height: 12),
              SelectableText(widget.failure),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Check disk space and file access, then restart the app.',
                  '请检查磁盘空间与文件访问权限，然后重新启动应用。',
                ),
              ),
              if (widget.hasPendingRestore)
                OutlinedButton(
                  onPressed: busy ? null : _cancelRestore,
                  child: Text(
                    tr(
                      'Cancel scheduled restore and retry current database',
                      '取消待执行的恢复并重试当前数据库',
                    ),
                  ),
                ),
              if (error != null) Text(error!),
            ],
          ),
        ),
      ),
    ),
  );
}

class LifeManagerApp extends ConsumerStatefulWidget {
  const LifeManagerApp({
    super.key,
    this.databaseFile,
    this.appearanceFile,
    this.openAppearance = false,
    this.editWidget,
    this.initialNavigation,
    this.legacyImportFile,
  });

  final File? databaseFile;
  final File? appearanceFile;
  final bool openAppearance;
  final DesktopWidgetKind? editWidget;
  final String? initialNavigation;
  final File? legacyImportFile;

  @override
  ConsumerState<LifeManagerApp> createState() => _LifeManagerAppState();
}

class _LifeManagerAppState extends ConsumerState<LifeManagerApp>
    with WidgetsBindingObserver {
  StreamSubscription<FileSystemEvent>? _databaseChanges;
  Timer? _refreshDebounce;
  Timer? _backupTimer;
  bool _databaseRefreshPending = false;
  bool _appearanceRefreshPending = false;
  String? _lastCaptionTheme;

  void _syncCaptionTheme(ThemeData theme) {
    if (!Platform.isWindows) return;
    String rgb(Color color) => color
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .substring(2)
        .toUpperCase();
    final values = [
      theme.brightness == Brightness.dark ? 'dark' : 'light',
      rgb(theme.colorScheme.surface),
      rgb(theme.colorScheme.onSurface),
    ];
    final signature = values.join('/');
    if (_lastCaptionTheme == signature) return;
    _lastCaptionTheme = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await const MethodChannel('life_manager/window_theme')
            .invokeMethod<void>('set', values);
      } on MissingPluginException {
        _lastCaptionTheme = null;
      } on PlatformException {
        _lastCaptionTheme = null;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(appControllerProvider).backupService != null) {
      _backupTimer = Timer.periodic(const Duration(hours: 6), (_) {
        ref.read(appControllerProvider).checkAutomaticBackup();
      });
    }
    final file = widget.databaseFile;
    if (Platform.isWindows && file != null) {
      _databaseChanges = file.parent.watch().listen((event) {
        final changed = [
          event.path.toLowerCase(),
          if (event case FileSystemMoveEvent(destination: final destination?))
            destination.toLowerCase(),
        ];
        final databaseChanged = changed.any(
          (path) => path.startsWith(file.path.toLowerCase()),
        );
        final appearanceChanged =
            widget.appearanceFile != null &&
            changed.contains(widget.appearanceFile!.path.toLowerCase());
        if (!databaseChanged && !appearanceChanged) return;
        _databaseRefreshPending |= databaseChanged;
        _appearanceRefreshPending |= appearanceChanged;
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(const Duration(milliseconds: 250), () {
          if (!mounted) return;
          final controller = ref.read(appControllerProvider);
          final refreshDatabase = _databaseRefreshPending;
          final refreshAppearance = _appearanceRefreshPending;
          _databaseRefreshPending = false;
          _appearanceRefreshPending = false;
          if (refreshDatabase) controller.refresh();
          if (refreshAppearance) controller.reloadTheme();
        });
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final privacy = ref.read(privacyManagerProvider);
    if (state == AppLifecycleState.resumed) {
      unawaited(privacy.resumed());
      ref.read(appControllerProvider).refresh();
      ref.read(appControllerProvider).checkAutomaticBackup();
      final reminders = ref.read(reminderCoordinatorProvider);
      if (reminders != null) unawaited(reminders.checkNow());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      privacy.becameInactive();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshDebounce?.cancel();
    _backupTimer?.cancel();
    _databaseChanges?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final preference = controller.theme;
    final language = controller.language;
    AppLocale.current = language;
    final privacy = ref.watch(privacyManagerProvider);
    final mode = switch (preference) {
      ThemeModePreference.light => ThemeMode.light,
      ThemeModePreference.dark => ThemeMode.dark,
      ThemeModePreference.system => ThemeMode.system,
    };
    return MaterialApp(
      locale: language.locale,
      supportedLocales: _supportedLocales,
      localizationsDelegates: [
        WeekStartLocalizationsDelegate(controller.firstWeekday),
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      title: 'TodoNavi',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      themeAnimationDuration: OnetakeMotion.themeMorph,
      themeAnimationCurve: Curves.easeOutCubic,
      theme: _theme(
        Brightness.light,
        ref.watch(appControllerProvider).customization.light,
      ),
      darkTheme: _theme(
        Brightness.dark,
        ref.watch(appControllerProvider).customization.dark,
      ),
      builder: (context, child) {
        _syncCaptionTheme(Theme.of(context));
        final existing = MediaQuery.of(context);
        final content = child ?? const SizedBox.shrink();
        final systemScale = existing.textScaler.scale(16) / 16;
        final preferenceScale = ref
            .read(appControllerProvider)
            .customization
            .textScale;
        return MediaQuery(
          data: existing.copyWith(
            textScaler: TextScaler.linear(systemScale * preferenceScale),
            disableAnimations:
                ref.read(appControllerProvider).customization.reducedMotion ||
                existing.disableAnimations,
          ),
          child: Platform.isWindows
              ? WindowsWindowChrome(
                  dragStart: privacy.locked
                      ? 0
                      : Workspace.sidebarWidthFor(
                          existing.size.width,
                          controller.customization.sidebarWidth,
                        ),
                  child: content,
                )
              : content,
        );
      },
      home: privacy.locked
          ? const LockScreen()
          : Listener(
              onPointerDown: (_) => privacy.activity(),
              child: Focus(
                onKeyEvent: (_, _) {
                  privacy.activity();
                  return KeyEventResult.ignored;
                },
                child: Workspace(
                  openAppearance: widget.openAppearance,
                  editWidget: widget.editWidget,
                  initialNavigation: widget.initialNavigation,
                  legacyImportFile: widget.legacyImportFile,
                ),
              ),
            ),
    );
  }

  ThemeData _theme(Brightness brightness, ThemePalette palette) {
    final ot = OnetakeTheme.fromPalette(brightness, palette);
    final isDark = brightness == Brightness.dark;
    final foregroundOn = OnetakeTheme.readableOn;

    // Keep ColorScheme containers opaque so callers using `.withValues(alpha:)`
    // soften the tint rather than accidentally amplifying alpha on `accent`.
    final primaryContainer = Color.lerp(
      ot.cardSurface,
      ot.accent,
      isDark ? 0.22 : 0.11,
    )!;
    final errorContainer = Color.lerp(
      ot.cardSurface,
      ot.error,
      isDark ? 0.22 : 0.10,
    )!;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette['accent'],
          brightness: brightness,
        ).copyWith(
          surface: ot.cardSurface,
          surfaceContainerLowest: ot.deepSurface,
          surfaceContainerLow: ot.deepSurface,
          surfaceContainer: ot.cardSurface,
          surfaceContainerHigh: ot.cardSurface,
          surfaceContainerHighest: ot.deepSurface,
          onSurface: ot.ink,
          onSurfaceVariant: ot.mute,
          primary: ot.accent,
          onPrimary: foregroundOn(ot.accent),
          primaryContainer: primaryContainer,
          onPrimaryContainer: ot.ink,
          secondary: ot.ink,
          onSecondary: foregroundOn(ot.ink),
          secondaryContainer: ot.deepSurface,
          onSecondaryContainer: ot.ink,
          outline: ot.hairlineStrong,
          outlineVariant: ot.hairline,
          error: ot.error,
          onError: foregroundOn(ot.error),
          errorContainer: errorContainer,
          onErrorContainer: ot.error,
        );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Inter',
      fontFamilyFallback: OnetakeTheme.sansFallback,
    );
    final text = base.textTheme;
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      fontFamilyFallback: OnetakeTheme.sansFallback,
      extensions: <ThemeExtension<dynamic>>[ot],
      visualDensity: ref.read(appControllerProvider).customization.compact
          ? VisualDensity.compact
          : VisualDensity.standard,
      colorScheme: scheme,
      tooltipTheme: desktopTooltipTheme(scheme),
      scaffoldBackgroundColor: ot.ground,
      splashFactory: InkSparkle.splashFactory,
      hoverColor: ot.ink.withValues(alpha: isDark ? 0.06 : 0.04),
      highlightColor: ot.ink.withValues(alpha: isDark ? 0.08 : 0.05),
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.65,
          height: 1.15,
          color: ot.ink,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.35,
          color: ot.ink,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: ot.ink,
        ),
        titleSmall: text.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: ot.ink,
        ),
        bodyMedium: text.bodyMedium?.copyWith(color: ot.ink, height: 1.4),
        bodySmall: text.bodySmall?.copyWith(color: ot.mute, height: 1.4),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: ot.accent, width: 1.5);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return BorderSide(color: ot.accent, width: 1.6);
          }
          return BorderSide(color: ot.hairlineStrong, width: 1.5);
        }),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return ot.accent;
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(foregroundOn(ot.accent)),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered)) return ot.accentSoft;
          if (states.contains(WidgetState.focused) ||
              states.contains(WidgetState.pressed)) {
            return ot.accentGlow;
          }
          return null;
        }),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return foregroundOn(ot.accent);
          }
          return ot.mute;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return ot.accent;
          return ot.deepSurface;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return ot.hairlineStrong;
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ot.cardSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: ot.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: ot.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: scheme.primary, width: 1.75),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: ot.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: ot.error, width: 1.75),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 11,
        ),
        labelStyle: TextStyle(color: ot.mute, fontWeight: FontWeight.w500),
        floatingLabelStyle: TextStyle(
          color: ot.accent,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: TextStyle(color: ot.mute),
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        childrenPadding: EdgeInsets.symmetric(vertical: 12),
        shape: Border(),
        collapsedShape: Border(),
      ),
      cardTheme: CardThemeData(
        color: isDark
            ? ot.cardSurface.withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.74),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.85),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? ot.cardSurface.withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.16)
                : ot.hairline,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark
            ? ot.cardSurface.withValues(alpha: 0.90)
            : Colors.white.withValues(alpha: 0.88),
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.55 : 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.88),
          ),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(
            isDark
                ? ot.cardSurface.withValues(alpha: 0.90)
                : Colors.white.withValues(alpha: 0.88),
          ),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.88),
              ),
            ),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.56),
        selectedColor: ot.accent.withValues(alpha: isDark ? 0.24 : 0.16),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.18)
              : ot.ink.withValues(alpha: 0.10),
        ),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          color: ot.ink,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 38)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16),
          ),
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : ot.deepSurface.withValues(alpha: 0.72);
            }
            if (states.contains(WidgetState.pressed)) {
              return Color.lerp(ot.accent, Colors.black, 0.08)!
                  .withValues(alpha: 0.92);
            }
            if (states.contains(WidgetState.hovered)) {
              return Color.lerp(ot.accent, Colors.white, 0.10)!
                  .withValues(alpha: 0.90);
            }
            return ot.accent.withValues(alpha: 0.84);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return ot.mute.withValues(alpha: 0.55);
            }
            return foregroundOn(ot.accent);
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: ot.hairline.withValues(alpha: 0.5));
            }
            return BorderSide(
              color: Colors.white.withValues(alpha: isDark ? 0.34 : 0.55),
              width: 1.1,
            );
          }),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontFamily: 'Inter',
              fontFamilyFallback: OnetakeTheme.sansFallback,
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              letterSpacing: -0.1,
            ),
          ),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 38)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 15),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return Colors.transparent;
            }
            if (states.contains(WidgetState.pressed)) {
              return isDark
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.78);
            }
            if (states.contains(WidgetState.hovered)) {
              return isDark
                  ? Colors.white.withValues(alpha: 0.13)
                  : Colors.white.withValues(alpha: 0.70);
            }
            return isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.52);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return ot.mute.withValues(alpha: 0.48);
            }
            return ot.ink;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: ot.hairline.withValues(alpha: 0.55));
            }
            if (states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)) {
              return BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.34)
                    : ot.accent.withValues(alpha: 0.42),
                width: 1.15,
              );
            }
            return BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.20)
                  : ot.ink.withValues(alpha: 0.12),
            );
          }),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontFamily: 'Inter',
              fontFamilyFallback: OnetakeTheme.sansFallback,
              fontWeight: FontWeight.w500,
              fontSize: 13.5,
            ),
          ),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ot.ink,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return isDark
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.84);
            }
            if (states.contains(WidgetState.hovered)) {
              return isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.45);
            }
            return isDark
                ? Colors.white.withValues(alpha: 0.04)
                : ot.deepSurface.withValues(alpha: 0.55);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return ot.ink;
            return ot.mute;
          }),
          side: WidgetStatePropertyAll(
            BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.18)
                  : ot.ink.withValues(alpha: 0.10),
            ),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? ot.cardSurface : ot.ink,
        contentTextStyle: TextStyle(
          color: isDark ? ot.ink : ot.cardSurface,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isDark ? BorderSide(color: ot.hairline) : BorderSide.none,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: ot.hairline,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
