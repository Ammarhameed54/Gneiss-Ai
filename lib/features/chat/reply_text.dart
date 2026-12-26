import 'package:material_ui/material_ui.dart';

/// Shows the headings, bold words and bullets that models write as Markdown.
/// Everything else stays as it was written.
TextSpan replyText(BuildContext context, String reply) {
  final theme = Theme.of(context).textTheme;
  final heading = RegExp(r'^#{1,6}[ \t]+(.+?)[ \t#]*$');
  final bullet = RegExp(r'^([ \t]*)[*-][ \t]+(?=\S)');
  final spans = <TextSpan>[];
  var inCode = false;
  final lines = reply.split('\n');
  for (final (index, line) in lines.indexed) {
    final end = index == lines.length - 1 ? '' : '\n';
    if (line.trimLeft().startsWith('```')) inCode = !inCode;
    if (inCode) {
      spans.add(TextSpan(text: '$line$end'));
    } else if (heading.firstMatch(line) case final match?) {
      spans.add(
        TextSpan(
          text: '${match[1]!.replaceAll('**', '')}$end',
          style: theme.titleMedium,
        ),
      );
    } else {
      spans
        ..addAll(
          _bold(line.replaceFirstMapped(bullet, (match) => '${match[1]}•  ')),
        )
        ..add(TextSpan(text: end));
    }
  }
  return TextSpan(style: theme.bodyLarge, children: spans);
}

Iterable<TextSpan> _bold(String line) sync* {
  var from = 0;
  for (final match in RegExp(r'\*\*(\S(?:.*?\S)?)\*\*').allMatches(line)) {
    yield TextSpan(text: line.substring(from, match.start));
    yield TextSpan(
      text: match[1],
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
    from = match.end;
  }
  yield TextSpan(text: line.substring(from));
}
