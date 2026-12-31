import 'plain_letters.dart';

/// Leading articles ignored when filing a series, as a physical longbox would.
const _articles = ['the ', 'a ', 'an '];

/// Any letter or digit, whatever the script.
final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Letters that Unicode keeps away from the rest of their alphabet.
const _neighbors = {
  'ё': 'е', 'є': 'е', 'і': 'и', 'ї': 'и', 'ў': 'у', 'ґ': 'г', 'ђ': 'д', //
  'ѓ': 'г', 'ј': 'и', 'љ': 'л', 'њ': 'н', 'ћ': 'т', 'ќ': 'к', 'џ': 'ч',
  'ά': 'α', 'έ': 'ε', 'ή': 'η', 'ί': 'ι', 'ϊ': 'ι', 'ΐ': 'ι', 'ό': 'ο', //
  'ύ': 'υ', 'ϋ': 'υ', 'ΰ': 'υ', 'ώ': 'ω', 'ς': 'σ',
};

/// Puts names in other scripts after the digits and before A, all in the `#`
/// section.
const _otherScript = ':';

/// The string a series sorts and files under: lowercased, with one leading
/// article and any leading punctuation removed, and letters without their
/// accents (Étoile is under E). Both kinds of kana sort as one, and so do the
/// wide letters and digits of Japanese names and the plain ones. Kanji and
/// Chinese go by character, not by how they are read.
///
/// Sorting and A–Z sectioning MUST both use this. If they disagree, a
/// section's members stop being contiguous in the sorted list and the index
/// rail scrolls to the wrong offset.
String sortTitle(String name) {
  var s = name.toLowerCase().trimLeft();
  for (final a in _articles) {
    if (s.startsWith(a)) {
      s = s.substring(a.length).trimLeft();
      break;
    }
  }
  s = _fold(s);
  // Drop what is neither a letter nor a digit from both ends.
  final words = _wordChar.allMatches(s);
  if (words.isEmpty) return '';
  s = s.substring(words.first.start, words.last.end);
  return s.codeUnitAt(0) > 0x7a ? '$_otherScript$s' : s;
}

/// Whether [name] starts with what was [typed] to jump to it: "bo" and "the b"
/// both find The Boys. 2 when it files under it, 1 when only the name as it is
/// written starts so, 0 when neither does.
int startsAs(String name, String typed) {
  final t = _fold(typed.toLowerCase().trimLeft());
  if (t.isEmpty) return 0;
  var s = sortTitle(name);
  if (s.startsWith(_otherScript)) s = s.substring(1);
  if (s.startsWith(t)) return 2;
  return _fold(name.toLowerCase().trimLeft()).startsWith(t) ? 1 : 0;
}

String _fold(String s) {
  if (!s.codeUnits.any((c) => c > 0x7a)) return s;
  final out = StringBuffer();
  for (final rune in s.runes) {
    var c = rune;
    if (c >= 0xff01 && c <= 0xff5e) c -= 0xfee0; // wide letters and digits
    if (c >= 0x30a1 && c <= 0x30f6) c -= 0x60; // katakana as hiragana
    // An accent or a voicing mark written apart from its letter.
    if (c >= 0x300 && c <= 0x36f || c == 0x3099 || c == 0x309a) continue;
    final letter = String.fromCharCode(c);
    out.write(plainLetter(c) ?? _neighbors[letter] ?? letter);
  }
  return out.toString();
}

/// The order of two series names. Names that file alike, such as Etoile and
/// Étoile, still have one order.
int compareTitles(String a, String b) {
  final c = sortTitle(a).compareTo(sortTitle(b));
  return c != 0 ? c : a.compareTo(b);
}

/// The section a series files under: `A`–`Z`, or `#` for digits, symbols,
/// other scripts and empty names.
String sectionKey(String name) {
  final s = sortTitle(name);
  if (s.isEmpty) return '#';
  final c = s[0].toUpperCase();
  return RegExp(r'[A-Z]').hasMatch(c) ? c : '#';
}
