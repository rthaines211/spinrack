/// Letters with an accent or a joined form, as plain ones. For names people
/// type and look for: "Asterix" is Astérix.
const _plain = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', //
  'ă': 'a', 'ą': 'a', 'ǎ': 'a', 'æ': 'ae', 'ç': 'c', 'ć': 'c', 'ĉ': 'c',
  'ċ': 'c', 'č': 'c', 'ď': 'd', 'đ': 'd', 'ð': 'd', 'è': 'e', 'é': 'e',
  'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e',
  'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g', 'ĥ': 'h', 'ħ': 'h', 'ì': 'i',
  'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'į': 'i', 'ı': 'i',
  'ĵ': 'j', 'ķ': 'k', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ł': 'l', 'ñ': 'n',
  'ń': 'n', 'ņ': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
  'ö': 'o', 'ø': 'o', 'ō': 'o', 'ő': 'o', 'ơ': 'o', 'œ': 'oe', 'ŕ': 'r',
  'ř': 'r', 'ś': 's', 'ŝ': 's', 'š': 's', 'ş': 's', 'ș': 's', 'ß': 'ss',
  'ť': 't', 'ţ': 't', 'ț': 't', 'þ': 'th', 'ù': 'u', 'ú': 'u', 'û': 'u',
  'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u',
  'ư': 'u', 'ŵ': 'w', 'ý': 'y', 'ÿ': 'y', 'ŷ': 'y', 'ź': 'z', 'ż': 'z',
  'ž': 'z',
};
final _plainCodes = {
  for (final e in _plain.entries) e.key.codeUnitAt(0): e.value,
};

/// The plain form of the lower case letter [code]; null when it has none.
String? plainLetter(int code) {
  if (code < 0xdf) return null;
  final known = _plainCodes[code];
  if (known != null) return known;
  // Vietnamese: a run of forms for each vowel.
  if (code < 0x1ea0 || code > 0x1ef9) return null;
  return code < 0x1eb8
      ? 'a'
      : code < 0x1ec8
          ? 'e'
          : code < 0x1ecc
              ? 'i'
              : code < 0x1ee4
                  ? 'o'
                  : code < 0x1ef2
                      ? 'u'
                      : 'y';
}
