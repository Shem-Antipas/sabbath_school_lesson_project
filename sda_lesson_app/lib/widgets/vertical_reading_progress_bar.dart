import 'package:flutter/material.dart';

class VerticalReadingProgressBar extends StatelessWidget {
  final double progress;
  final Color color;
  final Color? trackColor;
  final double width;
  final EdgeInsetsGeometry margin;

  const VerticalReadingProgressBar({
    super.key,
    required this.progress,
    required this.color,
    this.trackColor,
    this.width = 6,
    this.margin = const EdgeInsets.symmetric(vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final Color resolvedTrack =
        trackColor ??
        (Theme.of(context).brightness == Brightness.dark
            ? Colors.grey.shade800
            : Colors.grey.shade300);
    final double clamped = progress.clamp(0.0, 1.0);
    final double visible = clamped <= 0.03 ? 0.03 : clamped;

    return IgnorePointer(
      child: Container(
        width: width,
        margin: margin,
        decoration: BoxDecoration(
          color: resolvedTrack,
          borderRadius: BorderRadius.circular(width),
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: FractionallySizedBox(
            widthFactor: 1.0,
            heightFactor: visible,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(width),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
