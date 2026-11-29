import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/icon_picker.dart';
import '../shared/event_color_picker.dart';
import '../shared/weekdays.dart';
import '../widget/native_widget_service.dart';

enum _EventEditScope { occurrence, future, series }

String eventDurationLabel(DateTime start, DateTime end, {bool allDay = false}) {
  if (!end.isAfter(start)) {
    return tr('End must follow Start', '结束时间必须晚于开始时间');
  }
  if (allDay) {
    final days = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    return tr(days == 1 ? '1 day' : '$days days', '$days 天');
  }
  final minutes = end.difference(start).inMinutes;
  final days = minutes ~/ 1440;
  final hours = (minutes % 1440) ~/ 60;
  final rest = minutes % 60;
  final parts = <String>[];
  if (days > 0) {
    parts.add(tr('$days ${days == 1 ? 'day' : 'days'}', '$days 天'));
  }
  if (hours > 0) {
    parts.add(tr('$hours ${hours == 1 ? 'hour' : 'hours'}', '$hours 小时'));
  }
  if (rest > 0) {
    parts.add(tr('$rest ${rest == 1 ? 'minute' : 'minutes'}', '$rest 分钟'));
  }
  return parts.isEmpty
      ? tr('Less than 1 minute', '不足 1 分钟')
      : parts.join(' ');
}

class EventEditor extends ConsumerStatefulWidget {
  const EventEditor({
    super.key,
    this.event,
    required this.initialDay,
    this.initialTime,
    required this.onClose,
  });
  final FixedEvent? event;
  final DateTime initialDay;
  final TimeOfDay? initialTime;
  final VoidCallback onClose;

  @override
  ConsumerState<EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends ConsumerState<EventEditor> {
  Color _inheritedColor() {
    final controller = ref.read(appControllerProvider);
    final value = controller.categories
        .where((item) => item.id == categoryId)
        .firstOrNull
        ?.eventColor;
    return value == null ? Theme.of(context).colorScheme.primary : Color(value);
  }

  static const builtInDetails = <EventDetailType>[
    EventDetailType(id: 'location', name: 'Location'),
    EventDetailType(id: 'room', name: 'Room'),
    EventDetailType(
      id: 'meeting-link',
      name: 'Meeting link / URL',
    ),
    EventDetailType(
      id: 'contact',
      name: 'Organizer or Contact',
    ),
  ];
  late final TextEditingController title;
  late final TextEditingController notes;
  List<EventDetail> details = [];
  List<EventDetailType> detailTypes = [];
  late DateTime start;
  late DateTime end;
  bool allDay = false;
  EventRepeatKind? repeatKind;
  Set<int> weekdays = {};
  DateTime? repeatUntil;
  String? categoryId;
  int? colorValue;
  String? iconName;
  int? reminderMinutes;
  _EventEditScope editScope = _EventEditScope.occurrence;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    title = TextEditingController(text: widget.event?.title ?? '');
    notes = TextEditingController(text: widget.event?.notes ?? '');
    details = List.of(widget.event?.details ?? const []);
    _loadDetailTypes();
    allDay = widget.event?.allDay ?? false;
    repeatKind = widget.event?.repeat?.kind;
    weekdays = {...?widget.event?.repeat?.weekdays};
    repeatUntil = widget.event?.repeat?.untilDate == null
        ? null
        : DateTime.parse(widget.event!.repeat!.untilDate!);
    categoryId = widget.event?.categoryId;
    colorValue = widget.event?.colorValue;
    iconName = widget.event?.iconName;
    reminderMinutes = widget.event?.reminderMinutes;
    start =
        widget.event?.startsAt.toLocal() ??
        DateTime(
          widget.initialDay.year,
          widget.initialDay.month,
          widget.initialDay.day,
          widget.initialTime?.hour ??
              (widget.initialDay.hour == 0 ? 9 : widget.initialDay.hour),
          widget.initialTime?.minute ?? widget.initialDay.minute,
        );
    end = widget.event?.endsAt.toLocal() ?? start.add(const Duration(hours: 1));
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _loadDetailTypes() async {
    final loaded = await ref
        .read(appControllerProvider)
        .repository
        .eventDetailTypes();
    if (mounted) setState(() => detailTypes = loaded);
  }

  Future<void> _addDetail(String typeId) async {
    if (typeId == 'manage') {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Custom detail types', '自定义详情类型')),
          content: SizedBox(
            width: 350,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  tr(
                    'Deleting a type removes it from this list. Details already saved on events stay intact.',
                    '删除类型仅会将其从此列表中移除，事件中已保存的详情不受影响。',
                  ),
                ),
                const SizedBox(height: 8),
                if (detailTypes.isEmpty)
                  Text(tr('No custom types yet.', '暂无自定义类型。')),
                for (final type in detailTypes)
                  ListTile(
                    title: Text(type.name),
                    trailing: IconButton(
                      tooltip: tr(
                        'Delete ${type.name} from catalog',
                        '从目录中删除 ${type.name}',
                      ),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await ref
                            .read(appControllerProvider)
                            .repository
                            .deleteEventDetailType(type.id);
                        await _loadDetailTypes();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Done', '完成')),
            ),
          ],
        ),
      );
      return;
    }
    EventDetailType? type;
    if (typeId == 'custom') {
      var enteredName = '';
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Add custom detail type', '添加自定义详情类型')),
          content: TextField(
            onChanged: (value) => enteredName = value,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('Type name', '类型名称')),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, enteredName),
              child: Text(tr('Add', '添加')),
            ),
          ],
        ),
      );
      if (name == null || name.trim().isEmpty || !mounted) return;
      if (name.trim().length > 60) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Enter a detail type name up to 60 characters', '详情类型名称最多可输入 60 个字符'))));
        return;
      }
      try {
        type = await ref
            .read(appControllerProvider)
            .repository
            .addEventDetailType(name);
        await _loadDetailTypes();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(failureMessage(error, 'Could not add detail type.', '无法添加详情类型。'))));
        }
        return;
      }
    } else {
      type = [
        ...builtInDetails,
        ...detailTypes,
      ].where((item) => item.id == typeId).firstOrNull;
    }
    if (type != null && mounted) {
      setState(
        () => details.add(
          EventDetail(typeId: type!.id, label: type.name, value: ''),
        ),
      );
    }
  }

  Widget _detailsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr('Details', '详细信息'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: tr('Add detail', '添加详情'),
            icon: const Icon(Icons.add),
            onSelected: _addDetail,
            itemBuilder: (_) => [
              for (final type in [...builtInDetails, ...detailTypes])
                PopupMenuItem(value: type.id, child: Text(eventDetailTypeLabel(type.id, type.name))),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'manage',
                child: Text(tr('Manage custom types', '管理自定义类型')),
              ),
              PopupMenuItem(
                value: 'custom',
                child: Text(tr('Add custom detail type', '添加自定义详情类型')),
              ),
            ],
          ),
        ],
      ),
      for (var index = 0; index < details.length; index++) ...[
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('detail-$index-${details[index].typeId}'),
                initialValue: details[index].value,
                keyboardType: details[index].typeId == 'meeting-link'
                    ? TextInputType.url
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: eventDetailTypeLabel(details[index].typeId, details[index].label),
                ),
                validator: details[index].typeId == 'meeting-link'
                    ? (value) {
                        if (value == null || value.trim().isEmpty) return null;
                        final uri = Uri.tryParse(value.trim());
                        return uri != null &&
                                (uri.scheme == 'https' ||
                                    uri.scheme == 'http') &&
                                uri.host.isNotEmpty
                            ? null
                            : tr(
                                'Enter a valid HTTP or HTTPS URL',
                                '请输入有效的 HTTP 或 HTTPS 链接',
                              );
                      }
                    : null,
                onChanged: (value) {
                  final current = details[index];
                  details[index] = EventDetail(
                    typeId: current.typeId,
                    label: current.label,
                    value: value,
                  );
                },
              ),
            ),
            PopupMenuButton<String>(
              tooltip: tr('Detail actions', '详情操作'),
              icon: const Icon(Icons.more_vert),
              onSelected: (action) async {
                if (action == 'remove') {
                  setState(() => details.removeAt(index));
                } else {
                  final chosen = await showDialog<EventDetailType>(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: Text(tr('Edit type', '修改类型')),
                      children: [
                        for (final type in [...builtInDetails, ...detailTypes])
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(context, type),
                            child: Text(eventDetailTypeLabel(type.id, type.name)),
                          ),
                      ],
                    ),
                  );
                  if (chosen != null && mounted) {
                    setState(() {
                      details[index] = EventDetail(
                        typeId: chosen.id,
                        label: chosen.name,
                        value: details[index].value,
                      );
                    });
                  }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(tr('Edit Type', '修改类型')),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(tr('Remove Detail', '移除详情')),
                ),
              ],
            ),
          ],
        ),
      ],
    ],
  );

  Future<void> _pick(bool isStart, bool dateOnly) async {
    final current = isStart ? start : end;
    DateTime? next;
    if (dateOnly) {
      final date = await showDatePicker(
        context: context,
        initialDate: current,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      );
      if (date != null) {
        next = DateTime(
          date.year,
          date.month,
          date.day + (allDay && !isStart ? 1 : 0),
          current.hour,
          current.minute,
        );
      }
    } else {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(current),
      );
      if (time != null) {
        next = DateTime(
          current.year,
          current.month,
          current.day,
          time.hour,
          time.minute,
        );
      }
    }
    if (next != null) {
      setState(() {
        if (isStart) {
          start = next!;
          if (allDay) end = DateTime(start.year, start.month, start.day + 1);
        } else {
          end = next!;
        }
      });
    }
  }

  Future<void> _save() async {
    for (final detail in details.where(
      (item) => item.typeId == 'meeting-link' && item.value.trim().isNotEmpty,
    )) {
      final uri = Uri.tryParse(detail.value.trim());
      if (uri == null ||
          !const ['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Enter a valid HTTP or HTTPS meeting link.',
                '请输入有效的 HTTP 或 HTTPS 会议链接。',
              ),
            ),
          ),
        );
        return;
      }
    }
    if (title.text.trim().isEmpty || !end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Enter a title and an end after the start.',
              '请输入标题，并确保结束时间晚于开始时间。',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final draft = EventDraft(
        title: title.text,
        notes: notes.text,
        startsAt: start,
        endsAt: end,
        location:
            details
                .where(
                  (item) => item.typeId == 'location' || item.typeId == 'room',
                )
                .map((item) => item.value)
                .firstOrNull ??
            '',
        details: details.where((item) => item.value.trim().isNotEmpty).toList(),
        allDay: allDay,
        categoryId: categoryId,
        colorValue: colorValue,
        iconName: iconName,
        reminderMinutes: reminderMinutes,
        repeat: repeatKind == null
            ? null
            : EventRepeat(
                kind: repeatKind!,
                weekdays: weekdays,
                untilDate: repeatUntil == null ? null : localDate(repeatUntil!),
              ),
      );
      final controller = ref.read(appControllerProvider);
      if (reminderMinutes != null) {
        final companion = NativeWidgetService();
        if (!Platform.isWindows || !companion.isAvailable) {
          throw UserFacingStateError(
            tr(
              'Event reminders require the packaged Windows tray companion',
              '日程事件提醒需要打包版 Windows 托盘助手支持',
            ),
          );
        }
        await companion.ensureRemindersRunning();
      }
      if (widget.event == null) {
        await controller.addEvent(draft);
      } else if (widget.event!.nominalDate != null &&
          editScope == _EventEditScope.occurrence) {
        await controller.updateEventOccurrence(widget.event!, draft);
      } else if (widget.event!.nominalDate != null) {
        final occurrence = widget.event!;
        final original = (await controller.repository.events()).firstWhere(
          (event) => event.id == occurrence.id,
        );
        final first =
            original.activeFromDate ?? localDate(original.startsAt.toLocal());
        final today = localDate(DateTime.now());
        final boundary = editScope == _EventEditScope.future
            ? occurrence.nominalDate!
            : (today.compareTo(first) > 0 ? today : first);
        await controller.splitEventSeries(occurrence, boundary, draft);
      } else {
        await controller.updateEvent(widget.event!, draft);
      }
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not save event.', '无法保存日程事件。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final event = widget.event;
    if (event == null) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              event.repeat == null
                  ? tr('Delete event?', '删除日程事件？')
                  : tr('Delete entire event series?', '删除整个重复事件系列？'),
            ),
            content: Text(
              event.repeat == null
                  ? tr(
                      'Move "${event.title}" to Trash? It can be restored.',
                      '将“${event.title}”移入回收站？之后仍可恢复。',
                    )
                  : tr(
                      'Move every generation of "${event.title}" to Trash? '
                          'Past and future dates will be hidden.',
                      '将“${event.title}”的整个系列移入回收站？过去和未来的日期都将隐藏。',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Delete', '删除')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => busy = true);
    try {
      if (event.repeat == null) {
        await ref.read(appControllerProvider).deleteEvent(event.id);
      } else {
        await ref.read(appControllerProvider).deleteEventFamily(event);
      }
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not delete event.', '无法删除日程事件。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggleCancelled() async {
    final occurrence = widget.event;
    if (occurrence?.nominalDate == null) return;
    setState(() => busy = true);
    try {
      await ref
          .read(appControllerProvider)
          .setEventOccurrenceCancelled(occurrence!, !occurrence.cancelled);
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not update the event.', '无法更新此日程。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _endSeries() async {
    final event = widget.event;
    if (event == null || event.nominalDate == null) return;
    final endDate = MaterialLocalizations.of(context).formatShortDate(DateTime.parse(event.nominalDate!));
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('End this event series?', '结束此重复事件系列？')),
            content: Text(
              tr(
                'End "${event.title}" before $endDate? '
                    'Earlier events will remain in the calendar.',
                '在 $endDate 之前结束“${event.title}”？早于该日期的日程仍会保留在日历中。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Keep series', '保留系列')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('End series', '结束系列')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => busy = true);
    try {
      await ref.read(appControllerProvider).endEventSeries(event);
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureMessage(error, 'Could not end series.', '无法结束系列。')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _duplicate() async {
    final event = widget.event;
    if (event == null) return;
    setState(() => busy = true);
    try {
      await ref
          .read(appControllerProvider)
          .addEvent(
            EventDraft(
              title: tr('${event.title} (copy)', '${event.title}（副本）'),
              notes: event.notes,
              startsAt: event.startsAt,
              endsAt: event.endsAt,
              location: event.location,
              details: event.details,
              allDay: event.allDay,
              categoryId: event.categoryId,
              colorValue: event.colorValue,
              iconName: event.iconName,
              reminderMinutes: event.reminderMinutes,
              repeat: event.repeat,
            ),
          );
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(error, 'Could not duplicate event.', '无法复制日程事件。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _chooseScope(_EventEditScope value) async {
    if (value != _EventEditScope.series) {
      final occurrence = widget.event!;
      setState(() {
        editScope = value;
        title.text = occurrence.title;
        notes.text = occurrence.notes;
        details = List.of(occurrence.details);
        start = occurrence.startsAt.toLocal();
        end = occurrence.endsAt.toLocal();
        allDay = occurrence.allDay;
        repeatKind = occurrence.repeat?.kind;
        weekdays = {...?occurrence.repeat?.weekdays};
        repeatUntil = occurrence.repeat?.untilDate == null
            ? null
            : DateTime.parse(occurrence.repeat!.untilDate!);
        categoryId = occurrence.categoryId;
        colorValue = occurrence.colorValue;
        iconName = occurrence.iconName;
        reminderMinutes = occurrence.reminderMinutes;
      });
      return;
    }
    final original = (await ref.read(appControllerProvider).repository.events())
        .firstWhere((event) => event.id == widget.event!.id);
    if (!mounted) return;
    setState(() {
      editScope = value;
      title.text = original.title;
      notes.text = original.notes;
      details = List.of(original.details);
      start = original.startsAt.toLocal();
      end = original.endsAt.toLocal();
      allDay = original.allDay;
      repeatKind = original.repeat?.kind;
      weekdays = {...?original.repeat?.weekdays};
      repeatUntil = original.repeat?.untilDate == null
          ? null
          : DateTime.parse(original.repeat!.untilDate!);
      categoryId = original.categoryId;
      colorValue = original.colorValue;
      iconName = original.iconName;
      reminderMinutes = original.reminderMinutes;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.event == null
                    ? tr('New calendar event', '新建日程事件')
                    : tr('Edit calendar event', '编辑日程事件'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: tr('Close', '关闭'),
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            key: const ValueKey('event-editor-form-list'),
            padding: const EdgeInsets.fromLTRB(0, 8, 14, 12),
            children: [
              if (widget.event?.nominalDate != null) ...[
                SegmentedButton<_EventEditScope>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: _EventEditScope.occurrence,
                      label: Text(tr('This date', '仅此日期')),
                    ),
                    ButtonSegment(
                      value: _EventEditScope.future,
                      label: Text(tr('This + future', '此次及将来')),
                    ),
                    ButtonSegment(
                      value: _EventEditScope.series,
                      label: Text(tr('Remaining series', '剩余整个系列')),
                    ),
                  ],
                  selected: {editScope},
                  onSelectionChanged: busy
                      ? null
                      : (value) => _chooseScope(value.first),
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: title,
                      autofocus: widget.event == null,
                      decoration: InputDecoration(
                        labelText: tr('Title *', '标题 *'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: tr('Choose event icon', '选择事件图标'),
                    icon: Icon(iconForKey(iconName, Icons.event_outlined)),
                    onPressed: () async {
                      final choice = await chooseBuiltInIcon(
                        context,
                        current: iconName,
                      );
                      if (choice.$1 && mounted) {
                        setState(() => iconName = choice.$2);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                maxLines: 3,
                decoration: InputDecoration(labelText: tr('Notes', '备注')),
              ),
              const SizedBox(height: 12),
              _detailsSection(),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) => PopupMenuButton<String>(
                  tooltip: tr('Choose category', '选择分类'),
                  position: PopupMenuPosition.under,
                  constraints: BoxConstraints(
                    minWidth: bounds.maxWidth,
                    maxWidth: bounds.maxWidth,
                    maxHeight: 240,
                  ),
                  initialValue: categoryId,
                  itemBuilder: (_) => [
                    PopupMenuItem(value: '', child: Text(tr('None', '无'))),
                    for (final category
                        in ref.watch(appControllerProvider).categories)
                      PopupMenuItem(
                        value: category.id,
                        child: Text(category.name),
                      ),
                  ],
                  onSelected: (value) =>
                      setState(() => categoryId = value == '' ? null : value),
                  child: InputDecorator(
                    isEmpty: false,
                    decoration: InputDecoration(
                      labelText: tr('Category', '分类'),
                      suffixIcon: const Icon(Icons.arrow_drop_down),
                    ),
                    child: Text(
                      ref
                              .watch(appControllerProvider)
                              .categories
                              .where((item) => item.id == categoryId)
                              .map((item) => item.name)
                              .firstOrNull ??
                          tr('None', '无'),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) => PopupMenuButton<int>(
                  tooltip: tr('Choose event color', '选择事件颜色'),
                  position: PopupMenuPosition.under,
                  constraints: BoxConstraints(
                    minWidth: bounds.maxWidth,
                    maxWidth: bounds.maxWidth,
                    maxHeight: 240,
                  ),
                  initialValue: colorValue ?? 0,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 0,
                      child: Row(
                        children: [
                          Icon(Icons.circle, color: _inheritedColor()),
                          const SizedBox(width: 10),
                          Text(eventColorLabel(null)),
                        ],
                      ),
                    ),
                    for (final color in eventColors)
                      PopupMenuItem(
                        value: color.$2,
                        child: Row(
                          children: [
                            Icon(Icons.circle, color: Color(color.$2)),
                            const SizedBox(width: 10),
                            Text(eventColorNameLabel(color.$1)),
                          ],
                        ),
                      ),
                    if (colorValue != null &&
                        !eventColors.any((item) => item.$2 == colorValue))
                      PopupMenuItem(
                        value: colorValue!,
                        child: Row(
                          children: [
                            Icon(Icons.circle, color: Color(colorValue!)),
                            const SizedBox(width: 10),
                            Text(eventColorLabel(colorValue)),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      value: -1,
                      child: Row(
                        children: [
                          const Icon(Icons.colorize_outlined),
                          const SizedBox(width: 10),
                          Text(tr('Custom Color', '自定义颜色')),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (value) async {
                    if (value == -1) {
                      final chosen = await chooseEventColor(
                        context,
                        colorValue ?? 0xFF5365B5,
                      );
                      if (chosen != null && mounted) {
                        setState(() => colorValue = chosen);
                      }
                    } else {
                      setState(() => colorValue = value == 0 ? null : value);
                    }
                  },
                  child: InputDecorator(
                    isEmpty: false,
                    decoration: InputDecoration(
                      labelText: tr('Color', '颜色'),
                      suffixIcon: const Icon(Icons.arrow_drop_down),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 18,
                          color: colorValue == null
                              ? _inheritedColor()
                              : Color(colorValue!),
                        ),
                        const SizedBox(width: 10),
                        Text(eventColorLabel(colorValue)),
                      ],
                    ),
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('All day', '全天')),
                value: allDay,
                onChanged: (value) => setState(() {
                  allDay = value;
                  if (value) {
                    start = DateTime(start.year, start.month, start.day);
                    end = DateTime(start.year, start.month, start.day + 1);
                  }
                }),
              ),
              const SizedBox(height: 14),
              Text(
                tr('Start', '开始时间'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              _dateTimeRow(start, true),
              const SizedBox(height: 12),
              Text(
                tr('End', '结束时间'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              _dateTimeRow(end, false),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${tr('Duration: ', '时长：')}${eventDurationLabel(start, end, allDay: allDay)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 14),
              AnchoredSelectField<int?>(
                initialValue: reminderMinutes,
                decoration: InputDecoration(
                  labelText: tr('Reminder notifications', '提醒通知'),
                  helperText:
                      Platform.isWindows && NativeWidgetService().isAvailable
                      ? tr(
                          'Delivered by the TodoNavi tray companion while it runs.',
                          '由运行中的 TodoNavi 托盘助手发送提醒。',
                        )
                      : tr(
                          'Requires the packaged Windows tray companion.',
                          '需要打包版 Windows 托盘助手支持。',
                        ),
                ),
                items: [
                  DropdownMenuItem(value: null, child: Text(tr('None', '无'))),
                  DropdownMenuItem(
                    value: 0,
                    child: Text(tr('At start', '事件开始时')),
                  ),
                  DropdownMenuItem(
                    value: 5,
                    child: Text(tr('5 minutes before', '提前 5 分钟')),
                  ),
                  DropdownMenuItem(
                    value: 15,
                    child: Text(tr('15 minutes before', '提前 15 分钟')),
                  ),
                  DropdownMenuItem(
                    value: 30,
                    child: Text(tr('30 minutes before', '提前 30 分钟')),
                  ),
                  DropdownMenuItem(
                    value: 60,
                    child: Text(tr('1 hour before', '提前 1 小时')),
                  ),
                ],
                onChanged:
                    Platform.isWindows && NativeWidgetService().isAvailable
                    ? (value) => setState(() => reminderMinutes = value)
                    : null,
              ),
              const SizedBox(height: 12),
              AnchoredSelectField<EventRepeatKind?>(
                initialValue: repeatKind,
                decoration: InputDecoration(labelText: tr('Repeat', '重复')),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(tr('Does not repeat', '不重复')),
                  ),
                  for (final kind in EventRepeatKind.values)
                    DropdownMenuItem(
                      value: kind,
                      child: Text(eventRepeatKindLabel(kind)),
                    ),
                ],
                onChanged:
                    widget.event?.nominalDate != null &&
                        editScope == _EventEditScope.occurrence
                    ? null
                    : (value) => setState(() {
                        repeatKind = value;
                        if (value == EventRepeatKind.weekdays &&
                            weekdays.isEmpty) {
                          weekdays = {start.weekday};
                        }
                      }),
              ),
              if (repeatKind == EventRepeatKind.weekdays) ...[
                const SizedBox(height: 8),
                WeekdayPickerRow(
                  firstWeekday: ref.watch(appControllerProvider).firstWeekday,
                  selected: weekdays,
                  onSelected:
                      widget.event?.nominalDate != null &&
                          editScope == _EventEditScope.occurrence
                      ? null
                      : (day, selected) => setState(() {
                          if (selected) {
                            weekdays.add(day);
                          } else {
                            weekdays.remove(day);
                          }
                        }),
                ),
              ],
              if (repeatKind != null) ...[
                const SizedBox(height: 8),
                AnchoredSelectField<bool>(
                  key: ValueKey('recurrence-ends-${repeatUntil != null}'),
                  initialValue: repeatUntil != null,
                  decoration: InputDecoration(
                    labelText: tr('Recurrence ends', '重复结束'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: false,
                      child: Text(tr('Never', '永不')),
                    ),
                    DropdownMenuItem(
                      value: true,
                      child: Text(tr('On date', '于指定日期')),
                    ),
                  ],
                  onChanged:
                      widget.event?.nominalDate != null &&
                          editScope == _EventEditScope.occurrence
                      ? null
                      : (value) => setState(
                          () => repeatUntil = value == true
                              ? (repeatUntil ?? start)
                              : null,
                        ),
                ),
                if (repeatUntil != null)
                  OutlinedButton(
                    onPressed:
                        widget.event?.nominalDate != null &&
                            editScope == _EventEditScope.occurrence
                        ? null
                        : () async {
                            final chosen = await showDatePicker(
                              context: context,
                              initialDate: repeatUntil ?? start,
                              firstDate: start,
                              lastDate: DateTime(2100),
                            );
                            if (chosen != null) {
                              setState(() => repeatUntil = chosen);
                            }
                          },
                    child: Text(
                      '${tr('Repeat through', '重复至')} ${MaterialLocalizations.of(context).formatShortDate(repeatUntil!)}',
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              if (widget.event?.cancelled == true)
                Text(tr('This occurrence is cancelled.', '此次日程已取消。')),
            ],
          ),
        ),
        Row(
          children: [
            if (widget.event != null)
              PopupMenuButton<String>(
                tooltip: tr('Event actions', '事件操作'),
                enabled: !busy,
                onSelected: (action) {
                  if (action == 'cancel') _toggleCancelled();
                  if (action == 'end') _endSeries();
                  if (action == 'duplicate') _duplicate();
                  if (action == 'delete') _delete();
                },
                itemBuilder: (_) => [
                  if (widget.event?.nominalDate != null)
                    PopupMenuItem(
                      value: 'cancel',
                      child: Text(
                        widget.event!.cancelled
                            ? tr('Restore this occurrence', '恢复此次日程')
                            : tr('Cancel this occurrence', '取消此次日程'),
                      ),
                    ),
                  if (widget.event?.nominalDate != null)
                    PopupMenuItem(
                      value: 'end',
                      child: Text(
                        tr('End series from this date', '从此日期起结束系列'),
                      ),
                    ),
                  PopupMenuItem(
                    value: 'duplicate',
                    child: Text(tr('Duplicate event', '复制日程事件')),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      widget.event!.repeat == null
                          ? tr('Move event to Trash', '移入回收站')
                          : tr('Move entire series to Trash', '将整个系列移入回收站'),
                    ),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.more_horiz),
                      const SizedBox(width: 4),
                      Text(tr('Actions', '操作')),
                    ],
                  ),
                ),
              ),
            const Spacer(),
            FilledButton.icon(
              onPressed: busy ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(
                busy ? tr('Saving…', '保存中…') : tr('Save event', '保存事件'),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _dateTimeRow(DateTime value, bool isStart) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => _pick(isStart, true),
            child: Text(
              MaterialLocalizations.of(context).formatShortDate(
                allDay && !isStart
                    ? value.subtract(const Duration(days: 1))
                    : value,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (!allDay)
          Expanded(
            child: OutlinedButton(
              onPressed: () => _pick(isStart, false),
              child: Text(
                TimeOfDay.fromDateTime(value).format(context),
              ),
            ),
          ),
      ],
    ),
  );
}

String eventDetailTypeLabel(String typeId, String savedLabel) => switch (typeId) {
  'location' => tr('Location', '地点'),
  'room' => tr('Room', '房间'),
  'meeting-link' => tr('Meeting link / URL', '会议链接 / URL'),
  'contact' => tr('Organizer or Contact', '组织者或联系人'),
  _ => savedLabel,
};
