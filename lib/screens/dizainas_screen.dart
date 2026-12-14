import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/design_canvas_painter.dart';

class DizainasScreen extends StatefulWidget {
  const DizainasScreen({super.key});

  @override
  State<DizainasScreen> createState() => _DizainasScreenState();
}

class _DizainasScreenState extends State<DizainasScreen> {
  final TransformationController _transformationController =
      TransformationController();

  DesignConfig _config = const DesignConfig();
  bool _controlsExpanded = true;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _resetView() {
    _transformationController.value = Matrix4.identity();
  }

  void _selectTemplate(DesignTemplate template) {
    setState(() {
      _config = _config.selectTemplate(template);
    });
    _resetView();
  }

  void _updateWidth(double value) {
    final clamped = value.clamp(
      DesignConfig.minWidthMeters,
      DesignConfig.maxWidthMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      _config = _config.copyWith(widthMeters: rounded);
    });
  }

  void _updateHeight(double value) {
    final clamped = value.clamp(
      DesignConfig.minHeightMeters,
      DesignConfig.maxHeightMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      _config = _config.copyWith(heightMeters: rounded);
    });
  }

  void _updateSpacing(double value) {
    final clamped = value.clamp(
      DesignConfig.minSpacingCm,
      DesignConfig.maxSpacingCm,
    );
    final rounded = (clamped * 2).round() / 2.0;
    setState(() {
      _config = _config.copyWith(barSpacingCm: rounded);
    });
  }

  Future<void> _openExactNumberDialog({
    required String title,
    required String unitLabel,
    required double currentValue,
    required double minValue,
    required double maxValue,
    required ValueChanged<double> onSubmitted,
  }) async {
    final controller = TextEditingController(
      text: formatCompactNumber(currentValue),
    );

    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '$title ($unitLabel)',
            helperText:
                'Intervalas: ${formatCompactNumber(minValue)} – ${formatCompactNumber(maxValue)} $unitLabel',
            suffixText: unitLabel,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Atšaukti'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = parseNonNegativeDouble(
                controller.text,
                fallback: -1,
              );
              if (parsed < minValue || parsed > maxValue) {
                return;
              }
              Navigator.of(context).pop(parsed);
            },
            child: const Text('Taikyti'),
          ),
        ],
      ),
    );

    controller.dispose();
    if (result != null) {
      onSubmitted(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _config.calculateSummary();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dizainas'),
        actions: [
          IconButton(
            onPressed: _resetView,
            tooltip: 'Centruoti brėžinį',
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
          const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Gaminio šablonų pasirinkimas viršuje
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                children: [
                  for (final template in DesignTemplate.values) ...[
                    _TemplateChip(
                      label: template.label,
                      selected: _config.template == template,
                      onTap: () => _selectTemplate(template),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),

            // 2. Interaktyvi 2D drobė (Canvas)
            Expanded(
              flex: _controlsExpanded ? 11 : 20,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E131A),
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            transformationController: _transformationController,
                            minScale: 0.6,
                            maxScale: 5.0,
                            boundaryMargin: const EdgeInsets.all(200),
                            child: CustomPaint(
                              painter: DesignCanvasPainter(
                                config: _config,
                                summary: summary,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          top: 10,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xCC181C22),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                '${_config.template.label} · Tarpas ${formatCompactNumber(_config.barSpacingCm)} cm',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Material(
                            color: const Color(0xCC181C22),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _controlsExpanded = !_controlsExpanded;
                                });
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _controlsExpanded
                                          ? Icons.fullscreen_rounded
                                          : Icons.tune_rounded,
                                      size: 15,
                                      color: AppColors.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _controlsExpanded
                                          ? 'Drobė'
                                          : 'Valdikliai',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 3. Matmenų ir strypų valdymas
            if (_controlsExpanded) ...[
              const SizedBox(height: 8),
              Flexible(
                flex: 10,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Rėmo viršaus forma
                        const Text(
                          'Rėmo viršaus forma',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            for (int i = 0; i < TopShape.values.length; i++) ...[
                              Expanded(
                                child: _ShapeOptionButton(
                                  label: TopShape.values[i].label,
                                  selected:
                                      _config.topShape == TopShape.values[i],
                                  onTap: () {
                                    setState(() {
                                      _config = _config.copyWith(
                                        topShape: TopShape.values[i],
                                      );
                                    });
                                  },
                                ),
                              ),
                              if (i < TopShape.values.length - 1)
                                const SizedBox(width: 6),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Plotis (m)
                        _DimensionSliderRow(
                          label: 'Plotis (m)',
                          valueText: '${formatDecimal(_config.widthMeters)} m',
                          value: _config.widthMeters,
                          min: DesignConfig.minWidthMeters,
                          max: DesignConfig.maxWidthMeters,
                          divisions: 108,
                          onChanged: _updateWidth,
                          onDecrement: () =>
                              _updateWidth(_config.widthMeters - 0.1),
                          onIncrement: () =>
                              _updateWidth(_config.widthMeters + 0.1),
                          onValueTap: () => _openExactNumberDialog(
                            title: 'Plotis',
                            unitLabel: 'm',
                            currentValue: _config.widthMeters,
                            minValue: DesignConfig.minWidthMeters,
                            maxValue: DesignConfig.maxWidthMeters,
                            onSubmitted: _updateWidth,
                          ),
                        ),

                        // Aukštis (m)
                        _DimensionSliderRow(
                          label: 'Aukštis (m)',
                          valueText: '${formatDecimal(_config.heightMeters)} m',
                          value: _config.heightMeters,
                          min: DesignConfig.minHeightMeters,
                          max: DesignConfig.maxHeightMeters,
                          divisions: 38,
                          onChanged: _updateHeight,
                          onDecrement: () =>
                              _updateHeight(_config.heightMeters - 0.1),
                          onIncrement: () =>
                              _updateHeight(_config.heightMeters + 0.1),
                          onValueTap: () => _openExactNumberDialog(
                            title: 'Aukštis',
                            unitLabel: 'm',
                            currentValue: _config.heightMeters,
                            minValue: DesignConfig.minHeightMeters,
                            maxValue: DesignConfig.maxHeightMeters,
                            onSubmitted: _updateHeight,
                          ),
                        ),

                        // Tarpas tarp vertikalių strypų (cm)
                        _DimensionSliderRow(
                          label: 'Tarpas tarp strypų (cm)',
                          valueText:
                              '${formatCompactNumber(_config.barSpacingCm)} cm',
                          value: _config.barSpacingCm,
                          min: DesignConfig.minSpacingCm,
                          max: DesignConfig.maxSpacingCm,
                          divisions: 24,
                          onChanged: _updateSpacing,
                          onDecrement: () =>
                              _updateSpacing(_config.barSpacingCm - 1.0),
                          onIncrement: () =>
                              _updateSpacing(_config.barSpacingCm + 1.0),
                          onValueTap: () => _openExactNumberDialog(
                            title: 'Tarpas tarp strypų',
                            unitLabel: 'cm',
                            currentValue: _config.barSpacingCm,
                            minValue: DesignConfig.minSpacingCm,
                            maxValue: DesignConfig.maxSpacingCm,
                            onSubmitted: _updateSpacing,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            // 4. Gyva suvestinė apačioje
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.accentSoft, width: 1.4),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SummaryMetric(
                        label: 'Rėmo vamzdis',
                        value:
                            '${formatDecimal(summary.frameLengthMeters)} m',
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: AppColors.border,
                    ),
                    Expanded(
                      child: _SummaryMetric(
                        label: 'Strypai',
                        value: '${summary.verticalBarCount} vnt.',
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: AppColors.border,
                    ),
                    Expanded(
                      child: _SummaryMetric(
                        label: 'Strypų ilgis',
                        value:
                            '${formatDecimal(summary.verticalBarsTotalLengthMeters)} m',
                        highlight: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? const Color(0xFF111317)
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShapeOptionButton extends StatelessWidget {
  const _ShapeOptionButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DimensionSliderRow extends StatelessWidget {
  const _DimensionSliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onDecrement,
    required this.onIncrement,
    required this.onValueTap,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onValueTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            _SmallStepButton(
              icon: Icons.remove_rounded,
              onTap: onDecrement,
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: onValueTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  valueText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _SmallStepButton(
              icon: Icons.add_rounded,
              onTap: onIncrement,
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.0,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15.0),
            activeTrackColor: AppColors.accent,
            inactiveTrackColor: AppColors.border,
            thumbColor: AppColors.accent,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _SmallStepButton extends StatelessWidget {
  const _SmallStepButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: AppColors.border),
        ),
        child: Icon(
          icon,
          size: 16,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: highlight ? AppColors.accent : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
