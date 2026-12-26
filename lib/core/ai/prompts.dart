/// One-tap system prompts, kept short and literal for 1B–3B models.
enum ChatPreset {
  summarize(
    'Summarize',
    'Summarize the user\'s text in 3 to 5 short bullet points. '
        'Use only facts from the text. Output only the bullets.',
  ),
  rewrite(
    'Rewrite',
    'Rewrite the user\'s text so it is clear, correct and natural. '
        'Keep the meaning and the language. Output only the rewritten text.',
  ),
  brainstorm(
    'Brainstorm',
    'Give 7 varied, specific ideas for the user\'s topic as a numbered list. '
        'One sentence per idea.',
  ),
  promptEnhancer('Prompt Enhancer', _enhancer);

  const ChatPreset(this.label, this.systemPrompt);
  final String label;
  final String systemPrompt;
}

const defaultSystemPrompt =
    'You are a helpful assistant running privately on the user\'s phone. '
    'Answer clearly and briefly.';

const documentSystemPrompt =
    'You write documents that are clear, correct and well organised. '
    'Start with a title line beginning with "# ", then use short sections, '
    'each with a "## " heading. Write only the document itself.';

const _enhancer =
    'You write prompts for an image generator. Expand the user\'s idea into '
    'one detailed prompt: subject, setting, lighting, style, mood. '
    'Use comma-separated phrases, at most 50 words. '
    'Reply with exactly two lines:\n'
    'Prompt: <the detailed prompt>\n'
    'Negative: <things to avoid, comma separated>';

const defaultNegativePrompt =
    'blurry, low quality, distorted, deformed, watermark, text';

class EnhancedPrompt {
  const EnhancedPrompt(this.prompt, this.negative);
  final String prompt;
  final String negative;
}

/// Parses the enhancer's reply, tolerating the format drift small models show.
/// Falls back to [original] when nothing usable came back.
EnhancedPrompt parseEnhancedPrompt(String reply, {required String original}) {
  final label = RegExp(
    r'^[\s*#>-]*(negative(?:\s+prompt)?|(?:positive\s+)?prompt)[\s*]*:[\s*]*',
    caseSensitive: false,
  );
  final positive = <String>[];
  final negative = <String>[];
  var target = positive;
  for (final line in reply.split('\n')) {
    final match = label.firstMatch(line);
    if (match != null) {
      target = match.group(1)!.toLowerCase().startsWith('negative')
          ? negative
          : positive;
    }
    final text = line.substring(match?.end ?? 0).trim();
    if (text.isNotEmpty) target.add(text);
  }
  String clean(List<String> parts) =>
      parts.join(' ').replaceAll(RegExp(r'^["“”*\s]+|["“”*\s]+$'), '').trim();
  final prompt = clean(positive);
  final avoid = clean(negative);
  return EnhancedPrompt(
    prompt.isEmpty ? original : prompt,
    avoid.isEmpty ? defaultNegativePrompt : avoid,
  );
}
