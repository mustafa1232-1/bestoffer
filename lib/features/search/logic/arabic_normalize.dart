/// Arabic-aware text folding for catalog search, mirroring the backend's
/// `search.normalize.js` `normalizeArabic` so the client highlights the same
/// matches the server ranked.
///
/// Folds: أإآٱ→ا, ى→ي, ؤ→و, ئ→ي, ة→ه; drops tashkeel (U+064B–U+065F,
/// U+0670) and tatweel (U+0640); maps Arabic-Indic / Persian digits to ASCII;
/// lowercases Latin; turns punctuation into spaces; collapses spaces.
library;

/// Folds one character. Returns '' when the character is dropped and ' ' when
/// it is punctuation / whitespace.
String foldArabicChar(String ch) {
  if (ch.isEmpty) return '';
  final code = ch.codeUnitAt(0);
  // Tashkeel, superscript alef, tatweel.
  if ((code >= 0x064B && code <= 0x065F) || code == 0x0670 || code == 0x0640) {
    return '';
  }
  // Arabic-Indic digits ٠-٩.
  if (code >= 0x0660 && code <= 0x0669) {
    return String.fromCharCode(0x30 + (code - 0x0660));
  }
  // Persian digits ۰-۹.
  if (code >= 0x06F0 && code <= 0x06F9) {
    return String.fromCharCode(0x30 + (code - 0x06F0));
  }
  switch (ch) {
    case 'أ':
    case 'إ':
    case 'آ':
    case 'ٱ':
      return 'ا';
    case 'ى':
    case 'ئ':
      return 'ي';
    case 'ؤ':
      return 'و';
    case 'ة':
      return 'ه';
    // Iraqi / Persian / Kurdish keyboard letters (mirrors the backend).
    case 'چ':
      return 'ج';
    case 'پ':
      return 'ب';
    case 'ڤ':
    case 'ڨ':
      return 'ف';
    case 'گ':
    case 'ک':
      return 'ك';
    case 'ژ':
      return 'ز';
    case 'ی':
    case 'ێ':
      return 'ي';
    case 'ھ':
    case 'ہ':
    case 'ە':
    case 'ۃ':
      return 'ه';
    case 'ۆ':
      return 'و';
  }
  // Latin letters and digits.
  if ((code >= 0x30 && code <= 0x39) || (code >= 0x61 && code <= 0x7A)) {
    return ch;
  }
  if (code >= 0x41 && code <= 0x5A) return ch.toLowerCase();
  // Other Arabic letters (U+0621–U+064A, plus extended letters like گ چ پ ڤ).
  if ((code >= 0x0621 && code <= 0x064A) ||
      (code >= 0x0671 && code <= 0x06D3)) {
    return ch;
  }
  // Latin-1 / extended letters: keep, lowercased.
  if (code >= 0x00C0 && code <= 0x024F) return ch.toLowerCase();
  return ' ';
}

/// Normalizes [text] for matching (see library doc).
String normalizeArabic(String? text) {
  if (text == null || text.isEmpty) return '';
  final out = StringBuffer();
  var lastWasSpace = true;
  for (final rune in text.runes) {
    final folded = foldArabicChar(String.fromCharCode(rune));
    if (folded.isEmpty) continue;
    if (folded == ' ') {
      if (!lastWasSpace) out.write(' ');
      lastWasSpace = true;
      continue;
    }
    out.write(folded);
    lastWasSpace = false;
  }
  return out.toString().trim();
}

/// Normalized whitespace-separated tokens of [text].
List<String> tokenizeArabic(String? text) {
  final normalized = normalizeArabic(text);
  if (normalized.isEmpty) return const <String>[];
  return normalized.split(' ').where((t) => t.isNotEmpty).toList();
}

/// Strips a leading definite article ("ال", "وال", "بال", "لل") from tokens of
/// length >= 4, matching the backend's tokenizer variant.
String stripArabicArticle(String token) {
  if (token.length < 4) return token;
  for (final prefix in const ['وال', 'بال', 'ال', 'لل']) {
    if (token.startsWith(prefix) && token.length - prefix.length >= 2) {
      return token.substring(prefix.length);
    }
  }
  return token;
}

/// A [start, end) character range in an original string.
class TextMatchRange {
  final int start;
  final int end;

  const TextMatchRange(this.start, this.end);

  @override
  bool operator ==(Object other) =>
      other is TextMatchRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'TextMatchRange($start, $end)';
}

/// Ranges of [text] (in original UTF-16 offsets) that match the tokens of
/// [query] after Arabic normalization. Prefers matches at the start of a word
/// (or right after an "ال" article), falling back to any substring match.
/// Returned ranges are sorted and merged.
List<TextMatchRange> arabicMatchRanges(String text, String query) {
  if (text.isEmpty) return const <TextMatchRange>[];
  final queryTokens = tokenizeArabic(query);
  if (queryTokens.isEmpty) return const <TextMatchRange>[];

  // Build the per-character folded string with a map back to original offsets.
  final folded = StringBuffer();
  final origStart = <int>[];
  final origEnd = <int>[];
  var offset = 0;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    final f = foldArabicChar(ch);
    final len = ch.length;
    if (f.isNotEmpty) {
      for (var i = 0; i < f.length; i++) {
        folded.write(f[i]);
        origStart.add(offset);
        origEnd.add(offset + len);
      }
    } else if (origEnd.isNotEmpty) {
      // Dropped mark (tashkeel): extend the previous char so highlights keep it.
      origEnd[origEnd.length - 1] = offset + len;
    }
    offset += len;
  }
  final hay = folded.toString();
  if (hay.isEmpty) return const <TextMatchRange>[];

  bool isWordStart(int index) => index == 0 || hay[index - 1] == ' ';
  bool isAfterArticle(int index) {
    for (final prefix in const ['ال', 'وال', 'بال', 'لل']) {
      final s = index - prefix.length;
      if (s >= 0 && hay.substring(s, index) == prefix && isWordStart(s)) {
        return true;
      }
    }
    return false;
  }

  final ranges = <TextMatchRange>[];
  for (final rawToken in queryTokens) {
    final candidates = <String>{rawToken, stripArabicArticle(rawToken)};
    int? bestIndex;
    var bestLen = 0;
    var bestRank = 99;
    for (final token in candidates) {
      if (token.isEmpty) continue;
      var from = 0;
      while (true) {
        final index = hay.indexOf(token, from);
        if (index < 0) break;
        final rank = isWordStart(index)
            ? 0
            : isAfterArticle(index)
            ? 1
            : 2;
        if (rank < bestRank || (rank == bestRank && token.length > bestLen)) {
          bestRank = rank;
          bestIndex = index;
          bestLen = token.length;
        }
        if (rank == 0) break;
        from = index + 1;
      }
    }
    if (bestIndex == null) continue;
    final endIndex = bestIndex + bestLen - 1;
    ranges.add(TextMatchRange(origStart[bestIndex], origEnd[endIndex]));
  }
  if (ranges.isEmpty) return const <TextMatchRange>[];
  ranges.sort((a, b) => a.start.compareTo(b.start));
  final merged = <TextMatchRange>[ranges.first];
  for (final range in ranges.skip(1)) {
    final last = merged.last;
    if (range.start <= last.end) {
      merged[merged.length - 1] = TextMatchRange(
        last.start,
        range.end > last.end ? range.end : last.end,
      );
    } else {
      merged.add(range);
    }
  }
  return merged;
}
