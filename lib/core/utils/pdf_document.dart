import 'dart:typed_data';

import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Part of a PDF: Markdown text, under the [question] it answers if any.
class PdfSection {
  const PdfSection(this.markdown, {this.question});
  final String markdown;
  final String? question;
}

class PdfDraft {
  const PdfDraft(this.title, this.sections);
  final String title;
  final List<PdfSection> sections;

  String get fileName {
    final name = title
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f…]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
    return '${name.isEmpty ? 'Document' : name}.pdf';
  }
}

/// Font files. A PDF must carry its own.
class PdfFonts {
  const PdfFonts({
    required this.regular,
    required this.bold,
    required this.italic,
    required this.boldItalic,
    required this.symbols,
  });

  final ByteData regular;
  final ByteData bold;
  final ByteData italic;
  final ByteData boldItalic;

  /// Used for what the others lack, such as arrows and small digits.
  final ByteData symbols;
}

/// The text needs letters that the PDF's fonts can't show properly.
class PdfAlphabetException implements Exception {
  const PdfAlphabetException();
}

/// Lays [draft] out on A4 pages.
Future<Uint8List> buildPdf(PdfDraft draft, PdfFonts fonts) {
  final texts = [
    draft.title,
    for (final section in draft.sections) ...[
      section.markdown,
      ?section.question,
    ],
  ].join('\n');
  final letters = RegExp(r'\p{L}', unicode: true).allMatches(texts).length;
  final known = _knownLetter.allMatches(texts).length;
  // One stray letter becomes "?", but a text of them would be unreadable.
  if (letters - known > letters * 0.02) throw const PdfAlphabetException();

  final writer = _Writer(fonts);
  final document = pw.Document(
    title: draft.title,
    theme: pw.ThemeData.withFont(
      base: writer.regular,
      bold: pw.Font.ttf(fonts.bold),
      italic: pw.Font.ttf(fonts.italic),
      boldItalic: pw.Font.ttf(fonts.boldItalic),
      fontFallback: [writer.symbols],
    ),
  );
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(60, 56, 60, 44),
      footer: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            for (final text in [
              'Written with AI. Check the facts.',
              'Page ${context.pageNumber} of ${context.pagesCount}',
            ])
              pw.Text(
                text,
                style: const pw.TextStyle(fontSize: 9, color: _muted),
              ),
          ],
        ),
      ),
      build: (_) => [
        pw.Text(
          writer.printable(draft.title),
          style: pw.TextStyle(
            fontSize: 24,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
            lineSpacing: 2,
          ),
        ),
        pw.SizedBox(height: 14),
        for (final section in draft.sections) ...[
          if (section.question case final question?)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 10, bottom: 8),
              child: pw.Text(
                writer.printable(question),
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: _question,
                ),
              ),
            ),
          ...writer.blocks(section.markdown),
        ],
      ],
    ),
  );
  return document.save();
}

const _ink = PdfColor.fromInt(0xFF14191B);
const _muted = PdfColor.fromInt(0xFF56625F);
const _question = PdfColor.fromInt(0xFF2C5C9A);
const _line = PdfColor.fromInt(0xFFCBD3CF);

final _knownLetter = RegExp(
  r'(?=\p{L})[\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}'
  r'\p{Script=Common}]',
  unicode: true,
);

/// Turns Markdown into PDF widgets.
class _Writer {
  _Writer(PdfFonts fonts)
    : regular = pw.Font.ttf(fonts.regular),
      symbols = pw.Font.ttf(fonts.symbols),
      _drawable = {
        ...TtfParser(fonts.regular).charToGlyphIndexMap.keys,
        ...TtfParser(fonts.symbols).charToGlyphIndexMap.keys,
      };

  final pw.Font regular;
  final pw.Font symbols;
  final Set<int> _drawable;

  static const _body = pw.TextStyle(fontSize: 11, color: _ink, lineSpacing: 3);

  /// Leaves out emoji and shows other unknown characters as "?".
  String printable(String text) {
    final result = StringBuffer();
    for (final rune in text.runes) {
      final character = String.fromCharCode(rune);
      if (character == '\n') {
        result.write(character);
      } else if (character.trim().isEmpty) {
        // Unusual spaces have no glyph.
        result.write(' ');
      } else if (rune == 0x2011) {
        result.write('-');
      } else if (_drawable.contains(rune) && _isDrawnWell(character)) {
        result.write(character);
      } else if (_letterOrDigit.hasMatch(character)) {
        result.write('?');
      }
    }
    return result.toString();
  }

  static final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// The symbol font has some letters that need shaping it doesn't get here.
  static bool _isDrawnWell(String character) =>
      !RegExp(r'\p{L}', unicode: true).hasMatch(character) ||
      _knownLetter.hasMatch(character);

  List<pw.Widget> blocks(String markdown) => _blocks(
    md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(markdown),
  );

  /// List items are drawn [inRow]s, which can't continue on the next page, so
  /// their long paragraphs are cut into pieces.
  List<pw.Widget> _blocks(List<md.Node> nodes, {bool inRow = false}) {
    final result = <pw.Widget>[];
    var loose = <md.Node>[];
    void addParagraph(List<md.Node> nodes) => result.addAll([
      for (final piece in inRow ? _pieces(nodes) : [nodes]) _paragraph(piece),
    ]);
    void flush() {
      if (loose.isEmpty) return;
      addParagraph(loose);
      loose = [];
    }

    for (final node in nodes) {
      if (node is md.Element && _blockTags.contains(node.tag)) {
        flush();
        if (node.tag == 'p') {
          addParagraph(node.children ?? const []);
        } else {
          result.addAll(_block(node));
        }
      } else {
        // A short list item holds its words directly.
        loose.add(node);
      }
    }
    flush();
    return result;
  }

  static const _blockTags = {
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'p', 'ul', 'ol', 'blockquote', 'pre', //
    'table', 'hr',
  };

  Iterable<pw.Widget> _block(md.Element element) {
    final children = element.children ?? const <md.Node>[];
    switch (element.tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final size = switch (element.tag) {
          'h1' => 18.0,
          'h2' => 15.0,
          _ => 12.5,
        };
        return [
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
            child: _text(
              children,
              _body.copyWith(fontSize: size, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ];
      case 'ul' || 'ol':
        return _list(element);
      case 'blockquote':
        return [
          for (final block in _blocks(children))
            pw.Padding(
              padding: const pw.EdgeInsets.only(left: 18),
              child: block,
            ),
        ];
      case 'pre':
        return [_code(element.textContent)];
      case 'table':
        return [_table(element), pw.SizedBox(height: 10)];
      case 'hr':
        return [pw.Divider(color: _line, thickness: 0.7, height: 18)];
      default:
        throw ArgumentError.value(element.tag, 'tag');
    }
  }

  static List<List<md.Node>> _pieces(List<md.Node> nodes) {
    const limit = 1200;
    final pieces = [<md.Node>[]];
    var length = 0;
    void add(md.Node node) {
      final size = node.textContent.length;
      if (length > 0 && length + size > limit) {
        pieces.add([]);
        length = 0;
      }
      pieces.last.add(node);
      length += size;
    }

    for (final node in nodes) {
      if (node is! md.Text) {
        add(node);
        continue;
      }
      var text = node.text;
      while (text.length > limit ~/ 3) {
        var cut = text.lastIndexOf('. ', limit ~/ 3) + 2;
        if (cut < 100) cut = text.lastIndexOf(' ', limit ~/ 3) + 1;
        if (cut < 1) cut = limit ~/ 3;
        add(md.Text(text.substring(0, cut)));
        text = text.substring(cut);
      }
      add(md.Text(text));
    }
    return pieces;
  }

  pw.Widget _paragraph(List<md.Node> nodes) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 8),
    child: _text(nodes, _body),
  );

  Iterable<pw.Widget> _list(md.Element list) sync* {
    var number = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    for (final item in list.children!.whereType<md.Element>()) {
      final children = item.children ?? const <md.Node>[];
      final isTask = switch (children.firstOrNull) {
        md.Element(tag: 'input') => true,
        md.Element(:final children?) =>
          children.firstOrNull is md.Element &&
              (children.first as md.Element).tag == 'input',
        _ => false,
      };
      final marker = switch (list.tag) {
        'ol' => '${number++}.',
        _ => isTask ? '' : '•',
      };
      final blocks = _blocks(children, inRow: true);
      for (final (index, block) in blocks.indexed) {
        yield pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 22,
              child: pw.Text(index == 0 ? marker : '', style: _body),
            ),
            pw.Expanded(child: block),
          ],
        );
      }
    }
  }

  pw.Widget _code(String code) => pw.Padding(
    padding: const pw.EdgeInsets.only(left: 12, top: 2, bottom: 10),
    child: pw.Text(
      // Ordinary spaces at the start of a line would be dropped.
      printable(code.trimRight().replaceAll('\t', '    ')).replaceAllMapped(
        RegExp(r'^ +', multiLine: true),
        (match) => '\u00a0' * match[0]!.length,
      ),
      style: _codeStyle(_body),
      overflow: pw.TextOverflow.span,
    ),
  );

  pw.TextStyle _codeStyle(pw.TextStyle style) => style.copyWith(
    font: pw.Font.courier(),
    fontNormal: pw.Font.courier(),
    fontBold: pw.Font.courierBold(),
    fontFallback: [regular, symbols],
    fontSize: (style.fontSize ?? 11) - 1,
  );

  pw.Widget _table(md.Element table) {
    final rows = [
      for (final part in table.children!.whereType<md.Element>())
        for (final row in part.children!.whereType<md.Element>())
          (part.tag == 'thead', row.children!.whereType<md.Element>().toList()),
    ];
    return pw.Table(
      border: pw.TableBorder.all(color: _line, width: 0.7),
      children: [
        for (final (isHeader, cells) in rows)
          pw.TableRow(
            repeat: isHeader,
            children: [
              for (final cell in cells)
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: _text(
                    cell.children ?? const [],
                    _body.copyWith(
                      fontSize: 10,
                      fontWeight: isHeader ? pw.FontWeight.bold : null,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  pw.Widget _text(List<md.Node> nodes, pw.TextStyle style) => pw.RichText(
    text: pw.TextSpan(style: style, children: _spans(nodes, style)),
    overflow: pw.TextOverflow.span,
  );

  List<pw.InlineSpan> _spans(List<md.Node> nodes, pw.TextStyle style) => [
    for (final node in nodes)
      if (node is md.Element)
        switch (node.tag) {
          'br' => pw.TextSpan(text: '\n', style: style),
          'input' => pw.TextSpan(
            text: node.attributes['checked'] == null ? '☐ ' : '☑ ',
            style: style,
          ),
          _ => pw.TextSpan(
            children: _spans(node.children ?? const [], switch (node.tag) {
              'strong' => style.copyWith(fontWeight: pw.FontWeight.bold),
              'em' => style.copyWith(fontStyle: pw.FontStyle.italic),
              'del' => style.copyWith(
                decoration: pw.TextDecoration.lineThrough,
              ),
              'code' => _codeStyle(style),
              _ => style,
            }),
          ),
        }
      else
        pw.TextSpan(text: printable(node.textContent), style: style),
  ];
}
