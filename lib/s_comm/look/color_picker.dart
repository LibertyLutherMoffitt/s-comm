// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:material_ui/material_ui.dart';

/// Picks any colour: presets, hue/saturation/brightness sliders and a hex
/// field. Returns null on cancel; `Colors.transparent` means "reset".
Future<Color?> showSCommColorPicker(
  BuildContext context, {
  required String title,
  Color? initial,
  bool allowReset = true,
}) => showDialog<Color>(
  context: context,
  builder: (_) => _ColorPickerDialog(
    title: title,
    initial: initial ?? Theme.of(context).colorScheme.primary,
    allowReset: allowReset,
  ),
);

class _ColorPickerDialog extends StatefulWidget {
  final String title;
  final Color initial;
  final bool allowReset;

  const _ColorPickerDialog({
    required this.title,
    required this.initial,
    required this.allowReset,
  });

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: _hexOf(widget.initial));

  static String _hexOf(Color c) =>
      (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  void _set(HSVColor hsv, {bool updateHex = true}) {
    setState(() => _hsv = hsv);
    if (updateHex) _hex.text = _hexOf(hsv.toColor());
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (name, preset) in SCommLook.colorPresets)
                    Tooltip(
                      message: name,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _set(HSVColor.fromColor(preset)),
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: preset,
                          child: preset.toARGB32() == color.toARGB32()
                              ? const Icon(Icons.check, size: 16)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _GradientSlider('Hue', _hsv.hue, 360, _hsv.toColor(), [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
              ], (v) => _set(_hsv.withHue(v))),
              _GradientSlider(
                'Saturation',
                _hsv.saturation,
                1,
                _hsv.toColor(),
                [
                  _hsv.withSaturation(0).toColor(),
                  _hsv.withSaturation(1).toColor(),
                ],
                (v) => _set(_hsv.withSaturation(v)),
              ),
              _GradientSlider('Brightness', _hsv.value, 1, _hsv.toColor(), [
                Colors.black,
                _hsv.withValue(1).toColor(),
              ], (v) => _set(_hsv.withValue(v))),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _hex,
                      maxLength: 7,
                      decoration: const InputDecoration(
                        prefixText: '#',
                        labelText: 'Hex',
                        counterText: '',
                      ),
                      onChanged: (text) {
                        final value = int.tryParse(
                          text.replaceAll('#', ''),
                          radix: 16,
                        );
                        if (value == null ||
                            text.replaceAll('#', '').length != 6) {
                          return;
                        }
                        _set(
                          HSVColor.fromColor(Color(0xFF000000 | value)),
                          updateHex: false,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.allowReset)
          TextButton(
            onPressed: () => Navigator.of(context).pop(Colors.transparent),
            child: const Text('Reset'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: const Text('Use colour'),
        ),
      ],
    );
  }
}

class _GradientSlider extends StatelessWidget {
  final String label;
  final double value;
  final double max;
  final Color thumb;
  final List<Color> gradient;
  final ValueChanged<double> onChanged;

  const _GradientSlider(
    this.label,
    this.value,
    this.max,
    this.thumb,
    this.gradient,
    this.onChanged,
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 88, child: Text(label)),
      Expanded(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                gradient: LinearGradient(colors: gradient),
              ),
            ),
            Slider(
              value: value,
              max: max,
              activeColor: Colors.transparent,
              inactiveColor: Colors.transparent,
              thumbColor: thumb,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    ],
  );
}
