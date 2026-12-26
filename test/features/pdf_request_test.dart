import 'package:flutter_test/flutter_test.dart';
import 'package:gneissai/core/db/database.dart';
import 'package:gneissai/features/chat/pdf_request.dart';

/// Lines starting with ">" are the user's; app replies have no timing.
List<Message> _chat(List<String> lines) => [
  for (final (index, line) in lines.indexed)
    Message(
      id: index,
      conversationId: 1,
      role: line.startsWith('>') ? 'user' : 'assistant',
      content: line.startsWith('>') ? line.substring(1) : line,
      createdAt: DateTime(2026),
      ttftMs:
          line.startsWith('>') || line == pdfReadyReply || line == pdfTopicReply
          ? null
          : 900,
    ),
];

void main() {
  test('only asking for a PDF counts as a request', () {
    const expected = {
      'Create a PDF about photosynthesis': PdfRequest.newText,
      'can you make me a pdf on World War 2?': PdfRequest.newText,
      'explain gravity in pdf': PdfRequest.newText,
      'What is photosynthesis? Give me a pdf.': PdfRequest.newText,
      'How does photosynthesis work, in PDF format?': PdfRequest.newText,
      'photosynthesis notes pdf': PdfRequest.newText,
      'make the pdf shorter': PdfRequest.newText,
      'Save that as a PDF please': PdfRequest.lastAnswer,
      'create a pdf': PdfRequest.lastAnswer,
      'pdf': PdfRequest.lastAnswer,
      'Make a PDF of this chat': PdfRequest.wholeChat,
      'export the whole conversation as pdf': PdfRequest.wholeChat,
      'Explain photosynthesis': null,
      'What is a PDF?': null,
      'How do I open a pdf?': null,
      'how to convert word to pdf': null,
      'Can you read my pdf and tell me about it': null,
      'Is PDF better than Word?': null,
      "Explain gravity, but don't make a pdf": null,
    };
    for (final MapEntry(key: message, value: request) in expected.entries) {
      expect(pdfRequestIn(message), request, reason: message);
    }
  });

  test('a new document is offered under its own reply only', () {
    final chat = _chat([
      '>Hello',
      'Hi!',
      '>Create a PDF about the water cycle, please',
      'Sure! Here is a document:\n\n# The Water Cycle\n\nWater **moves**.',
      '>Thanks',
      'You are welcome.',
    ]);
    expect(pdfFor(chat, 1), isNull);
    expect(pdfFor(chat, 5), isNull);
    final draft = pdfFor(chat, 3)!;
    expect(draft.title, 'The Water Cycle');
    expect(draft.fileName, 'The Water Cycle.pdf');
    expect(draft.sections.single.markdown, 'Water **moves**.');
  });

  test('without a heading the request becomes the title', () {
    String title(String request) =>
        pdfFor(_chat(['>$request', 'Some text.']), 1)!.title;
    expect(title('create a pdf about black holes, please'), 'Black holes');
    expect(title('Explain gravity in pdf format'), 'Explain gravity');
    expect(title('Give me a PDF file on: 5/6 is < 1'), isNotEmpty);
    expect(
      pdfFor(_chat(['>pdf about a/b: "c"?', 'Text']), 1)!.fileName,
      isNot(matches(RegExp(r'[/:"?]'))),
    );
  });

  test('"save that" uses the answer that is already there', () {
    final chat = _chat([
      '>Why is the sky blue?',
      'Scattering.',
      '>Save as pdf',
    ]);
    expect(appReplyTo(chat), pdfReadyReply);
    final done = _chat([
      '>Why is the sky blue?',
      'Scattering.',
      '>Save as pdf',
      pdfReadyReply,
      '>pdf again?',
      'x',
    ]);
    final draft = pdfFor(done, 3)!;
    expect(draft.title, 'Why is the sky blue?');
    expect(draft.sections.single.markdown, 'Scattering.');
    expect(pdfFor(done, 1), isNull);
    expect(withoutPdfTalk(done).map((m) => m.content), [
      'Why is the sky blue?',
      'Scattering.',
      'pdf again?',
      'x',
    ]);
  });

  test('with nothing to save the app asks for a topic', () {
    expect(appReplyTo(_chat(['>create a pdf'])), pdfTopicReply);
    final chat = _chat(['>create a pdf', pdfTopicReply, '>Volcanoes']);
    expect(appReplyTo(chat), isNull);
    expect(withoutPdfTalk(chat).single.content, 'Volcanoes');
    expect(asDocumentRequest('Volcanoes'), 'Write a document about Volcanoes');
    expect(
      pdfFor(
        _chat([
          ...['>create a pdf', pdfTopicReply, '>Volcanoes'],
          'Hot.',
        ]),
        3,
      )!.title,
      'Volcanoes',
    );
  });

  test('a whole chat keeps every question and answer', () {
    final draft = pdfFor(
      _chat([
        '>What is a cell?',
        'A small unit.',
        '>save as pdf',
        pdfReadyReply,
        '>And DNA?',
        'A molecule.',
        '>make a pdf of this chat',
        pdfReadyReply,
      ]),
      7,
    )!;
    expect(draft.title, 'What is a cell?');
    expect(draft.sections.map((s) => s.question), [
      'What is a cell?',
      'And DNA?',
    ]);
    expect(draft.sections.map((s) => s.markdown), [
      'A small unit.',
      'A molecule.',
    ]);
  });

  test('the model is asked for a document, not a file', () {
    expect(
      asDocumentRequest('Create a PDF file about volcanoes'),
      'Create a document about volcanoes',
    );
  });
}
