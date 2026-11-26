import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';

const eventColors = <(String, int)>[
  ('Indigo', 0xFF5365B5),
  ('Purple', 0xFF7E57C2),
  ('Teal', 0xFF00897B),
  ('Amber', 0xFFD17A22),
  ('Rose', 0xFFB65372),
  ('Ocean', 0xFF3376A3),
  ('Olive', 0xFF6A8A43),
  ('Coral', 0xFFB45A44),
];

String eventColorNameLabel(String name) => switch (name) {
  'Indigo' => tr('Indigo', '靛蓝'),
  'Purple' => tr('Purple', '紫罗兰'),
  'Teal' => tr('Teal', '青绿'),
  'Amber' => tr('Amber', '琥珀'),
  'Rose' => tr('Rose', '玫红'),
  'Ocean' => tr('Ocean', '海蓝'),
  'Olive' => tr('Olive', '橄榄绿'),
  'Coral' => tr('Coral', '珊瑚橙'),
  _ => name,
};

String eventColorLabel(int? value) {
  if (value == null) return tr('Inherited default', '继承默认');
  for (final color in eventColors) {
    if (color.$2 == value) return eventColorNameLabel(color.$1);
  }
  return '#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

Future<int?> chooseEventColor(BuildContext context, int initial) =>
    showDialog<int>(
      context: context,
      builder: (_) => _EventColorDialog(initial: initial),
    );

class _EventColorDialog extends StatefulWidget {
  const _EventColorDialog({required this.initial});

  final int initial;

  @override
  State<_EventColorDialog> createState() => _EventColorDialogState();
}

class _EventColorDialogState extends State<_EventColorDialog> {
  late Color preview;
  late final TextEditingController hex;
  var valid = true;
  var picker = ColorPickerType.primary;

  @override
  void initState() {
    super.initState();
    preview = Color(widget.initial);
    hex = TextEditingController(
      text:
          '#${(widget.initial & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    );
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Custom event color', '自定义事件颜色')),
    content: SizedBox(
      width: 350,
      height: 385,
      child: Column(
        children: [
          Container(
            height: 38,
            width: double.infinity,
            decoration: BoxDecoration(
              color: preview,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<ColorPickerType>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ColorPickerType.primary,
                label: SizedBox(
                  width: 65,
                  child: Center(child: Text(tr('Primary', '主色'))),
                ),
              ),
              ButtonSegment(
                value: ColorPickerType.accent,
                label: SizedBox(
                  width: 65,
                  child: Center(child: Text(tr('Accent', '强调色'))),
                ),
              ),
              ButtonSegment(
                value: ColorPickerType.wheel,
                label: SizedBox(
                  width: 65,
                  child: Center(child: Text(tr('Wheel', '色轮'))),
                ),
              ),
            ],
            selected: {picker},
            onSelectionChanged: (value) => setState(() => picker = value.first),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: ColorPicker(
                key: ValueKey(picker),
                color: preview,
                onColorChanged: (color) => setState(() {
                  preview = color;
                  valid = true;
                  hex.text =
                      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
                }),
                pickersEnabled: {
                  ColorPickerType.both: false,
                  ColorPickerType.primary: picker == ColorPickerType.primary,
                  ColorPickerType.accent: picker == ColorPickerType.accent,
                  ColorPickerType.bw: false,
                  ColorPickerType.custom: false,
                  ColorPickerType.customSecondary: false,
                  ColorPickerType.wheel: picker == ColorPickerType.wheel,
                },
                enableShadesSelection: false,
                wheelDiameter: 190,
                wheelWidth: 18,
                showColorCode: false,
              ),
            ),
          ),
          TextField(
            controller: hex,
            maxLength: 7,
            decoration: InputDecoration(
              labelText: tr('HEX color', 'HEX 颜色值'),
              hintText: '#RRGGBB',
              errorText: valid
                  ? null
                  : tr('Enter a six-digit HEX color', '请输入 6 位十六进制颜色代码'),
            ),
            onChanged: (value) => setState(() {
              valid = RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value);
              if (valid) {
                preview = Color(
                  int.parse('FF${value.substring(1)}', radix: 16),
                );
              }
            }),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', '取消')),
      ),
      FilledButton(
        onPressed: valid
            ? () => Navigator.pop(context, preview.toARGB32())
            : null,
        child: Text(tr('Use color', '使用此颜色')),
      ),
    ],
  );
}
