import 'package:flutter/material.dart';

/// Stable, readable text for names in constrained layouts.
class OverflowMarqueeText extends StatelessWidget {
  const OverflowMarqueeText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    this.maxLines = 2,
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    softWrap: true,
    overflow: TextOverflow.ellipsis,
    semanticsLabel: text,
  );
}
