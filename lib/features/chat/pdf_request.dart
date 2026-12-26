import '../../core/db/database.dart';
import '../../core/utils/pdf_document.dart';

/// What someone wants when they ask for a PDF.
enum PdfRequest {
  /// The model writes something new, as in "make a PDF about volcanoes".
  newText,

  /// The answer that is already there, as in "save that as a PDF".
  lastAnswer,

  /// Everything so far, as in "make a PDF of this chat".
  wholeChat,
}

/// Replies the app writes itself when there is nothing for the model to do.
const pdfReadyReply = 'Here is your PDF.';
const pdfTopicReply = 'What should the PDF be about?';

final _pdf = RegExp(r'\bpdfs?\b', caseSensitive: false);

/// "In PDF" at the end of a question asks for one; otherwise the question is
/// about PDFs.
final _asPdf = RegExp(
  r'\b(in|as|into)\s+(an?\s+)?pdf(\s+(file|form|format|document))?\W*$',
);
final _question = RegExp(r"^(what|what's|why|who|when|how)\b");
final _aboutPdfs = RegExp(
  r'^(how\s+(to|(do|does|can|should)\s+(i|you|we|one))|where|which|is|are|'
  r'does|do|did)\b',
);
final _existingPdf = RegExp(
  r'\b(read|open|summari[sz]e|analy[sz]e|explain|translate|check|upload|'
  r"attach|have|have got|got|uploaded|attached)\s+(a|the|this|that|my|your)\s+"
  r'pdf',
);
final _noPdf = RegExp(r"\b(no|not|without|never|don'?t|dont)\b.*\bpdf");
final _politeStart = RegExp(
  r'^((please|hey|hi|hello|and|also|now|then|ok|okay|so)\b[\s,]*)+',
);

/// Words that say nothing about the topic of a PDF.
const _fillers = {
  'a', 'above', 'all', 'an', 'and', 'answer', 'as', 'can', 'convert', //
  'could', 'create', 'document', 'download', 'entire', 'export', 'file',
  'for', 'form', 'format', 'from', 'full', 'generate', 'get', 'give', 'hey',
  'i', 'in', 'into', 'it', 'last', 'let', 'make', 'me', 'my', 'need', 'now',
  'of', 'ok', 'okay', 'our', 'out', 'pdf', 'pdfs', 'please', 'previous',
  'put', 'reply', 'save', 'send', 'so', 'text', 'thanks', 'that', 'the',
  'them', 'these', 'this', 'those', 'to', 'turn', 'us', 'want', 'whole',
  'will', 'with', 'would', 'like', 'you', 'your', 'just', 'also', 'one', //
  'then', 'response', 'message',
};
const _wholeChat = {'chat', 'conversation', 'everything'};

/// The request in [message], or null when it doesn't ask for a PDF.
PdfRequest? pdfRequestIn(String message) {
  final text = message.toLowerCase().replaceAll('’', "'");
  final asks = text.split(RegExp(r'[.?!\n]+')).any((part) {
    final sentence = part.trim().replaceFirst(_politeStart, '');
    if (!_pdf.hasMatch(sentence)) return false;
    if (_noPdf.hasMatch(sentence) || _existingPdf.hasMatch(sentence)) {
      return false;
    }
    if (_aboutPdfs.hasMatch(sentence)) return false;
    return !_question.hasMatch(sentence) || _asPdf.hasMatch(sentence);
  });
  if (!asks) return null;

  final words = RegExp(r'[\p{L}\p{N}]+', unicode: true)
      .allMatches(text)
      .map((match) => match[0]!)
      .where((word) => !_fillers.contains(word))
      .toSet();
  if (words.isEmpty) return PdfRequest.lastAnswer;
  return words.difference(_wholeChat).isEmpty
      ? PdfRequest.wholeChat
      : PdfRequest.newText;
}

/// The request made by the user's message at [index], or null. The answer to
/// [pdfTopicReply] counts as one too.
PdfRequest? pdfRequestAt(List<Message> messages, int index) {
  final message = messages[index];
  if (message.role != 'user') return null;
  if (pdfRequestIn(message.content) case final request?) {
    // A photo is always something new to write about.
    return message.photo == null ? request : PdfRequest.newText;
  }
  return index > 0 && _isAppReply(messages, index - 1, pdfTopicReply)
      ? PdfRequest.newText
      : null;
}

/// What the app itself answers to the last message, or null when the model
/// should answer.
String? appReplyTo(List<Message> messages) {
  final last = messages.length - 1;
  final request = pdfRequestAt(messages, last);
  if (request == null || request == PdfRequest.newText) return null;
  return _answerBefore(messages, last) == null ? pdfTopicReply : pdfReadyReply;
}

/// The conversation without the exchanges the app handled itself, which would
/// only confuse the model.
List<Message> withoutPdfTalk(List<Message> messages) => [
  for (final (index, message) in messages.indexed)
    if (index == messages.length - 1 ||
        !_isAppReply(messages, message.role == 'user' ? index + 1 : index))
      message,
];

/// How the model hears a request. Small models refuse to "create a PDF", but
/// they can write a document.
String asDocumentRequest(String message) => _pdf.hasMatch(message)
    ? message.replaceAll(
        RegExp(r'\bpdfs?(\s+(file|document|format))?\b', caseSensitive: false),
        'document',
      )
    : 'Write a document about $message';

/// The PDF to offer under the reply at [index], or null when nobody asked for
/// one there.
PdfDraft? pdfFor(List<Message> messages, int index) {
  if (index == 0 || messages[index].role != 'assistant') return null;
  switch (pdfRequestAt(messages, index - 1)) {
    case null:
      return null;
    case PdfRequest.newText:
      return _draft(messages, index);
    case PdfRequest.lastAnswer:
      if (!_isAppReply(messages, index, pdfReadyReply)) return null;
      final answer = _answerBefore(messages, index - 1);
      return answer == null ? null : _draft(messages, answer);
    case PdfRequest.wholeChat:
      if (!_isAppReply(messages, index, pdfReadyReply)) return null;
      final sections = <PdfSection>[];
      for (var i = 1; i < index - 1; i++) {
        if (messages[i].role != 'assistant' || _isAppReply(messages, i)) {
          continue;
        }
        final question = messages[i - 1];
        sections.add(
          PdfSection(
            _tidy(messages[i].content),
            question: question.role == 'user' ? question.content : null,
          ),
        );
      }
      if (sections.isEmpty) return null;
      final first = sections.first.question ?? 'Chat';
      return PdfDraft(_titleFrom(first), sections);
  }
}

bool _isAppReply(List<Message> messages, int index, [String? reply]) {
  if (index < 1 || index >= messages.length) return false;
  final message = messages[index];
  if (message.role != 'assistant' || messages[index - 1].role != 'user') {
    return false;
  }
  if (reply != null && message.content != reply) return false;
  // Only the app replies with exactly these words and no timing.
  return message.ttftMs == null &&
      (message.content == pdfReadyReply || message.content == pdfTopicReply);
}

/// The newest reply by the model before [index].
int? _answerBefore(List<Message> messages, int index) {
  for (var i = index - 1; i >= 0; i--) {
    if (messages[i].role == 'assistant' && !_isAppReply(messages, i)) return i;
  }
  return null;
}

PdfDraft _draft(List<Message> messages, int index) {
  final text = _tidy(messages[index].content);
  final heading = RegExp(r'^#{1,2}[ \t]+(.+?)[ \t#]*(?:\n|$)').firstMatch(text);
  if (heading != null) {
    // The first heading becomes the title rather than appearing twice.
    final title = heading[1]!.replaceAll(RegExp('[*_`]'), '').trim();
    final body = text.substring(heading.end).trim();
    if (title.isNotEmpty && body.isNotEmpty) {
      return PdfDraft(title, [PdfSection(body)]);
    }
  }
  final question = index > 0 && messages[index - 1].role == 'user'
      ? messages[index - 1].content
      : 'Document';
  return PdfDraft(_titleFrom(question), [PdfSection(text)]);
}

/// Removes what small models wrap around a document.
String _tidy(String reply) {
  var text = reply.trim();
  final fenced = RegExp(
    r'^```(?:markdown|md)[ \t]*\n(.*?)\n?```$',
    dotAll: true,
  ).firstMatch(text);
  if (fenced != null) text = fenced[1]!.trim();
  final preamble = RegExp(
    r"^(sure|certainly|of course|absolutely|here is|here's|here are)\b[^\n]*"
    r'[:!.][ \t]*\n+',
    caseSensitive: false,
  ).firstMatch(text);
  final rest = preamble == null ? '' : text.substring(preamble.end).trim();
  return rest.isEmpty ? text : rest;
}

/// "Create a PDF about the water cycle, please" becomes "The water cycle".
String _titleFrom(String request) {
  final line = request.trim().split('\n').first;
  var title = line
      .replaceFirst(
        RegExp(
          r'^.*?\bpdf(\s+(file|document))?\s+'
          r'(about|on|of|for|explaining|describing|covering|with)\s+',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(
        RegExp(
          r'[\s,.!?]*\b(in|as|into|and make|and create|and give me)?\s*'
          r'(an?\s+|the\s+)?pdf(\s+(file|form|format|document))?\W*$',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'[\s,]*\bplease\W*$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'[\s.,:;]+$'), '')
      .trim();
  if (title.isEmpty) return 'Document';
  if (title.length > 70) {
    final cut = title.lastIndexOf(' ', 70);
    title = '${title.substring(0, cut > 30 ? cut : 70)}…';
  }
  return title[0].toUpperCase() + title.substring(1);
}
