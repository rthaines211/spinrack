import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

// A comic ePUB is a zip of small web pages with one picture each. Nothing is
// laid out here: the book's own reading order (the "spine" of its package
// file) is followed, and each web page stands for the pictures in it. A book
// of text can't be shown that way and is refused, as is a copy-locked one.
//
// LCS does the same (archive/epub.go in local-comic-server): keep the rules
// and limits of the two alike. Both are tested on test/fixtures/epub.

enum EpubProblem { locked, textBook, noPictures, damaged }

class EpubException implements Exception {
  final EpubProblem problem;
  const EpubException(this.problem);
  @override
  String toString() => 'EpubException(${problem.name})';
}

/// What a comic ePUB says about itself. Plain values, so it crosses isolates.
typedef EpubDetails = ({
  /// Its pages turn right to left.
  bool rightToLeft,

  /// The series it says it belongs to, and its number there.
  String? series,
  String? number,

  /// Its title, for a file whose name doesn't have one.
  String? title,

  /// The rest, as `parseComicInfo` gives it for a ComicInfo.xml.
  Map<String, dynamic> info,
});

/// A page of the book: [entry]'s bytes, to be saved with [extension] (".jpg").
typedef EpubPage = ({ArchiveFile entry, String extension});

const _maxFile = 16 << 20; // one package file or web page
const _maxMarkup = 128 << 20; // all of them

/// A web page with more letters per picture than this isn't only pictures:
/// they may be the words of its balloons.
const _pageLetters = 100;

/// Text-only pages (credits, a translator's note) are left out of a comic.
/// Past this much text for the number of pictures, it's a novel.
const _freeLetters = 3000;
const _lettersPerPicture = 1000;

const _maxCoverPixels = 50000000;

const _pictureTypes = {
  'image/jpeg': '.jpg',
  'image/jpg': '.jpg',
  'image/png': '.png',
  'image/gif': '.gif',
  'image/webp': '.webp',
};
const _pictureExtensions = {'.jpg', '.jpeg', '.png', '.gif', '.webp'};

/// The pages of the comic ePUB in [archive], in its reading order, and what it
/// says about itself. Null when the zip is no ePUB. Throws [EpubException] for
/// one that can't be shown. Synchronous: run it in an isolate.
({List<EpubPage> pages, EpubDetails details})? readEpub(Archive archive) {
  final book = _Epub(archive);
  if (!book.open()) return null;
  book.readPages();
  book.addCover();
  return (
    pages: [
      for (final f in book.pages) (entry: f, extension: book.extensionOf(f)!)
    ],
    details: book.details(),
  );
}

typedef _Item = ({String href, String type, String properties});

class _Epub {
  _Epub(this.archive) {
    for (final f in archive.files) {
      if (!f.isFile || f.isSymbolicLink) continue;
      final name = _plain(f.name);
      _byName.putIfAbsent(name.toLowerCase(), () => f);
      _byName[name] = f;
    }
  }

  final Archive archive;

  /// And by lower-case name, for sloppy links.
  final _byName = <String, ArchiveFile>{};
  final _items = <String, _Item>{};

  /// What the manifest says each file is.
  final _mime = <ArchiveFile, String>{};
  late final XmlElement _package;
  late final String _base;
  final pages = <ArchiveFile>[];
  int _budget = _maxMarkup;

  static String _plain(String name) =>
      name.replaceAll('\\', '/').replaceFirst(RegExp('^/+'), '');

  /// Finds the package file and reads its manifest; false when there is none.
  bool open() {
    _checkLock();
    final opf = _packageFile();
    if (opf == null) return false;
    _base = p.posix.dirname(_plain(opf.name));
    try {
      _package = _parse(markup(opf));
    } on XmlException {
      throw const EpubException(EpubProblem.damaged);
    }
    for (final e in _children(_child(_package, 'manifest'), 'item')) {
      final item = (
        href: e.getAttribute('href') ?? '',
        type: (e.getAttribute('media-type') ?? '').trim().toLowerCase(),
        properties: e.getAttribute('properties') ?? '',
      );
      _items[e.getAttribute('id') ?? ''] = item;
      final f = find(_base, item.href);
      if (f != null) _mime[f] = item.type;
    }
    return true;
  }

  static XmlElement _parse(String xml) => XmlDocument.parse(
          xml.replaceFirst('\u{FEFF}', '').trimLeft(),
          entityMapping: const XmlDefaultEntityMapping.html5())
      .rootElement;

  static Iterable<XmlElement> _children(XmlElement? e, String local) =>
      e?.childElements.where((c) => c.localName == local) ?? const [];

  static XmlElement? _child(XmlElement? e, String local) =>
      _children(e, local).firstOrNull;

  /// Scrambling fonts isn't a copy lock.
  static const _fontScrambling = {
    'http://www.idpf.org/2008/embedding',
    'http://ns.adobe.com/pdf/enc#RC',
    'http://ns.adobe.com/pdf/enc/fonts#RC',
  };

  /// Looks for a store's copy lock: the files of Apple's and Readium's, and
  /// anything but fonts in the list of encrypted files.
  void _checkLock() {
    const locked = EpubException(EpubProblem.locked);
    if (_byName['meta-inf/sinf.xml'] != null ||
        _byName['meta-inf/license.lcpl'] != null) {
      throw locked;
    }
    final f = _byName['meta-inf/encryption.xml'];
    if (f == null) return;
    final text = markup(f);
    if (text.trim().isEmpty) return;
    final XmlElement root;
    try {
      root = _parse(text);
    } on XmlException {
      throw locked;
    }
    for (final d in _children(root, 'EncryptedData')) {
      final how = _child(d, 'EncryptionMethod')?.getAttribute('Algorithm');
      if (!_fontScrambling.contains(how?.trim())) throw locked;
    }
  }

  ArchiveFile? _packageFile() {
    final container = _byName['meta-inf/container.xml'];
    if (container != null) {
      try {
        final roots = _child(_parse(markup(container)), 'rootfiles');
        for (final r in _children(roots, 'rootfile')) {
          final opf = find('.', r.getAttribute('full-path') ?? '');
          if (opf != null) return opf;
        }
      } on XmlException {
        // Look for the package file by its name.
      }
    }
    return archive.files
        .where((f) =>
            f.isFile && p.posix.extension(f.name).toLowerCase() == '.opf')
        .firstOrNull;
  }

  /// A package file or web page as text. Counted, so a zip made to unpack to
  /// gigabytes isn't.
  String markup(ArchiveFile f) {
    if (f.size > min(_maxFile, _budget)) {
      throw const EpubException(EpubProblem.textBook); // no comic has this much
    }
    final Uint8List bytes;
    try {
      bytes = f.readBytes() ?? Uint8List(0);
    } catch (_) {
      throw const EpubException(EpubProblem.damaged);
    } finally {
      f.clear();
    }
    _budget -= bytes.length;
    if (_budget < 0) throw const EpubException(EpubProblem.textBook);
    return utf8.decode(bytes, allowMalformed: true);
  }

  static final _scheme = RegExp('^[A-Za-z][A-Za-z0-9+.-]*:');

  /// The file a link in folder [dir] points to, null when there is none.
  ArchiveFile? find(String dir, String href) {
    href = href.trim();
    if (href.isEmpty || _scheme.hasMatch(href)) return null;
    final raw = href.split('#').first;
    var plain = raw.split('?').first;
    try {
      plain = Uri.decodeComponent(plain);
    } catch (_) {} // a real % in the name
    for (final h in [plain, raw]) {
      if (h.isEmpty) continue;
      final name = p.posix
          .normalize(p.posix.join('/', dir, h))
          .replaceFirst(RegExp('^/+'), '');
      final f = _byName[name] ?? _byName[name.toLowerCase()];
      if (f != null) return f;
    }
    return null;
  }

  /// The extension picture [f] is saved with, null when it can't be a page.
  String? extensionOf(ArchiveFile f) {
    final ext = p.posix.extension(f.name).toLowerCase();
    return _pictureExtensions.contains(ext) ? ext : _pictureTypes[_mime[f]];
  }

  bool _isMarkup(ArchiveFile f) {
    final type = _mime[f] ?? '';
    return const {'.xhtml', '.html', '.htm', '.xml', '.svg'}
            .contains(p.posix.extension(f.name).toLowerCase()) ||
        type.contains('html') ||
        type.contains('svg');
  }

  void readPages() {
    const text = EpubException(EpubProblem.textBook);
    final pictures =
        _byName.values.toSet().where((f) => extensionOf(f) != null).length;
    var left = 0; // letters on pages left out
    var mixed = 0;
    for (final ref in _children(_child(_package, 'spine'), 'itemref')) {
      final item = _items[ref.getAttribute('idref')];
      final f = item == null ? null : find(_base, item.href);
      if (f == null) continue;
      final (:pics, :letters) = _picturesOn(f, 0);
      if (letters > _pageLetters * max(1, pics.length)) {
        left += letters;
        if (pics.isNotEmpty) mixed++;
        // Enough to tell, however many pictures are still to come.
        if (left > _freeLetters + _lettersPerPicture * pictures) throw text;
        continue;
      }
      for (final pic in pics) {
        // A cover page and then the same picture as page 1.
        if (pages.isEmpty || !identical(pages.last, pic)) pages.add(pic);
      }
    }
    final n = pages.length;
    if (left > _freeLetters + _lettersPerPicture * n ||
        // Its words lie over the pictures: without them the story is lost.
        mixed > max(4, n ~/ 10) ||
        n == 0 && left > 0) {
      throw text;
    }
    if (n == 0) throw const EpubException(EpubProblem.noPictures);
  }

  static final _link = RegExp(
      r'''\s(?:[\w-]+:)?(?:src|href|data)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
      caseSensitive: false);
  static final _url = RegExp(r'''url\(\s*['"]?([^'")]+)['"]?\s*\)''',
      caseSensitive: false);

  /// The pictures on one page of the book, each once, and how many letters a
  /// reader would see on it.
  ({List<ArchiveFile> pics, int letters}) _picturesOn(ArchiveFile f, int depth) {
    if (extensionOf(f) != null) return (pics: [f], letters: 0);
    if (!_isMarkup(f) || depth > 2) return (pics: const [], letters: 0);
    final text = markup(f);
    final dir = p.posix.dirname(_plain(f.name));
    final seen = <ArchiveFile>{};
    final pics = <ArchiveFile>[];
    var letters = 0;
    void add(ArchiveFile? to) {
      if (to == null || identical(to, f) || !seen.add(to)) return;
      final more = _picturesOn(to, depth + 1);
      pics.addAll(more.pics);
      letters += more.letters;
    }

    letters += scanMarkup(text, (name, tag) {
      if (const {'img', 'image', 'object', 'embed', 'iframe'}.contains(name)) {
        final m = _link.firstMatch(tag);
        if (m != null) add(find(dir, _unescape(m[1] ?? m[2]!)));
      }
    });
    if (pics.isEmpty) {
      // Some books paint the page as a background.
      for (final m in _url.allMatches(text)) {
        final to = find(dir, _unescape(m[1]!));
        if (to != null && extensionOf(to) != null) add(to);
      }
    }
    return (pics: pics, letters: letters);
  }

  static String _unescape(String s) => s
      .replaceAll('&#38;', '&')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&');

  Iterable<XmlElement> get _metadata =>
      _child(_package, 'metadata')?.childElements ?? const [];
  Iterable<XmlElement> get _metas =>
      _metadata.where((e) => e.localName == 'meta');

  /// The picture the book names as its cover.
  ArchiveFile? _cover() {
    final hrefs = [
      for (final i in _items.values)
        if (i.properties.split(RegExp(r'\s+')).contains('cover-image')) i.href,
      for (final m in _metas)
        if (m.getAttribute('name')?.toLowerCase() == 'cover')
          if (m.getAttribute('content') case final content?) ...[
            _items[content]?.href ?? '',
            content,
          ],
      for (final g in _children(_child(_package, 'guide'), 'reference'))
        if (g.getAttribute('type')?.toLowerCase() == 'cover')
          g.getAttribute('href') ?? '',
    ];
    for (final h in hrefs) {
      final f = find(_base, h);
      if (f == null) continue;
      final pic = _picturesOn(f, 1).pics.firstOrNull;
      if (pic != null) return pic;
    }
    return null;
  }

  /// Puts the cover first when no page of the book shows it. Converters (KCC)
  /// keep a smaller copy of page 1 as the cover, which would show twice.
  void addCover() {
    final cover = _cover();
    if (cover == null || pages.any((f) => identical(f, cover))) return;
    final a = _thumb(cover);
    final b = a == null ? null : _thumb(pages.first);
    if (a == null || b == null || sameArt(a, b)) return;
    pages.insert(0, cover);
  }

  static const _side = 16;

  /// A picture's gray values at 16x16, null when it can't be decoded.
  static List<double>? _thumb(ArchiveFile f) {
    try {
      final bytes = f.readBytes();
      if (bytes == null) return null;
      final decoder = img.findDecoderForData(bytes);
      final size = decoder?.startDecode(bytes);
      if (size == null || size.width * size.height > _maxCoverPixels) {
        return null;
      }
      final picture = decoder!.decode(bytes, frame: 0);
      if (picture == null) return null;
      final small = img.copyResize(picture,
          width: _side,
          height: _side,
          interpolation: img.Interpolation.average);
      return [for (final px in small) px.luminance.toDouble()];
    } catch (_) {
      return null;
    } finally {
      f.clear();
    }
  }

  bool get _rightToLeft {
    final said = (_child(_package, 'spine')
                ?.getAttribute('page-progression-direction') ??
            '')
        .trim()
        .toLowerCase();
    if (said.isNotEmpty && said != 'default') return said == 'rtl';
    // Kindle's way to say it.
    return _metas.any((m) =>
        m.getAttribute('name')?.toLowerCase() == 'primary-writing-mode' &&
        (m.getAttribute('content') ?? '').toLowerCase().endsWith('-rl'));
  }

  /// The series the book says it belongs to, and its number there: calibre's
  /// way (also common in stores' files), then ePUB 3's.
  ({String? series, String? number}) _series() {
    String? calibre(String name) => _metas
        .where((m) => m.getAttribute('name') == 'calibre:$name')
        .firstOrNull
        ?.getAttribute('content');
    final name = _clean(calibre('series'));
    if (name != null) {
      return (series: name, number: _number(calibre('series_index')));
    }
    for (final m in _metas) {
      if (m.getAttribute('property') != 'belongs-to-collection' ||
          m.getAttribute('refines') != null) {
        continue;
      }
      final name = _clean(m.innerText);
      final id = m.getAttribute('id');
      if (name == null || _refined(id, 'collection-type')?.trim() == 'set') {
        continue;
      }
      return (series: name, number: _number(_refined(id, 'group-position')));
    }
    return (series: null, number: null);
  }

  /// What a `meta` says about the element called [id].
  String? _refined(String? id, String property) => id == null
      ? null
      : _metas
          .where((m) =>
              m.getAttribute('refines') == '#$id' &&
              m.getAttribute('property') == property)
          .lastOrNull
          ?.innerText;

  /// "1.0" is 1; null for what isn't a number.
  static String? _number(String? s) {
    final n = double.tryParse(s?.trim() ?? '');
    if (n == null || !(n >= 0 && n <= 1e6)) return null;
    return n == n.roundToDouble() ? '${n.round()}' : '$n';
  }

  static final _tags = RegExp('<[^>]*>');

  /// Without markup (descriptions often have some) and line breaks; null when
  /// nothing is left.
  static String? _clean(String? s) {
    final t = (s ?? '')
        .replaceAll(_tags, ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(_tags, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t.isEmpty ? null : t;
  }

  static const _roles = {
    'aut': 'writer', 'art': 'penciller', 'ill': 'penciller', //
    'pbd': 'penciller', 'clr': 'colorist', 'cov': 'cover', 'edt': 'editor',
    'trl': 'translator',
  };

  EpubDetails details() {
    Iterable<XmlElement> dc(String name) =>
        _metadata.where((e) => e.localName == name);
    final (:series, :number) = _series();
    final title =
        dc('title').map((e) => _clean(e.innerText)).nonNulls.firstOrNull;

    final creators = <Map<String, String>>[];
    for (final e in [...dc('creator'), ...dc('contributor')]) {
      final code = (_refined(e.getAttribute('id'), 'role') ??
              e.attributes
                  .where((a) => a.localName == 'role')
                  .firstOrNull
                  ?.value ??
              '')
          .trim()
          .toLowerCase();
      final role =
          _roles[code] ?? (e.localName == 'creator' ? 'writer' : null);
      final name = _clean(e.innerText);
      if (role != null && name != null) {
        creators.add({'name': name, 'role': role});
      }
    }
    String? names(String role) {
      final all = [
        for (final c in creators)
          if (c['role'] == role) c['name']!.replaceAll(',', '')
      ];
      return all.isEmpty ? null : all.join(', ');
    }

    final genres = <String>[];
    for (final e in dc('subject')) {
      // "COMICS & GRAPHIC NOVELS / Manga / Fantasy" is about Fantasy.
      final g = _clean(e.innerText)?.split(' / ').last.trim() ?? '';
      if (g.isNotEmpty &&
          g.toLowerCase() != 'general' &&
          !RegExp(r'^[A-Z]{3}\d{6}$').hasMatch(g)) {
        genres.add(g);
      }
    }

    String? date;
    for (final e in dc('date')) {
      final m = RegExp(r'^\s*(\d{4})(?:-(\d{2}))?').firstMatch(e.innerText);
      if (m == null ||
          e.attributes.any((a) =>
              a.localName == 'event' &&
              a.value.toLowerCase() == 'modification')) {
        continue;
      }
      final year = int.parse(m[1]!);
      final month = int.tryParse(m[2] ?? '') ?? 0;
      // calibre writes the year 101 for "unknown".
      if (year > 1800 && year < 2200) {
        date = month >= 1 && month <= 12 ? '${m[1]}-${m[2]}' : m[1];
        break;
      }
    }

    return (
      rightToLeft: _rightToLeft,
      series: series,
      number: number,
      title: title,
      info: {
        // "Saga, Vol. 2" says nothing that series and number don't.
        if (title != null &&
            !(series != null &&
                title.toLowerCase().startsWith(series.toLowerCase())))
          'title': title,
        'summary': ?dc('description')
            .map((e) => _clean(e.innerText))
            .nonNulls
            .firstOrNull,
        'writer': ?names('writer'),
        'penciller': ?names('penciller'),
        'publisher': ?dc('publisher')
            .map((e) => _clean(e.innerText))
            .nonNulls
            .firstOrNull,
        'cover_date': ?date,
        if (genres.isNotEmpty) 'genres': genres,
        if (creators.isNotEmpty) 'creators': creators,
      },
    );
  }
}

/// Elements whose text isn't part of the page.
const _unseen = {'head', 'script', 'style', 'title', 'desc', 'nav'};

/// Calls [onTag] for every opening tag in [s] and returns how many letters
/// stand between tags. It takes markup as it comes, well-formed or not.
int scanMarkup(String s, void Function(String name, String tag) onTag) {
  var letters = 0, at = 0;
  while (true) {
    final lt = s.indexOf('<', at);
    if (lt < 0) return letters + _countLetters(s, at, s.length);
    letters += _countLetters(s, at, lt);
    if (s.startsWith('<!--', lt)) {
      final end = s.indexOf('-->', lt);
      if (end < 0) return letters;
      at = end + 3;
      continue;
    }
    final end = _tagEnd(s, lt);
    if (end < 0) return letters;
    at = end + 1;
    final tag = s.substring(lt, at);
    if (tag.length < 3 || const {'/', '!', '?'}.contains(tag[1])) continue;
    final stop = tag.indexOf(RegExp(r'[\s/>]'), 1);
    final name = tag.substring(1, stop);
    final local = name.substring(name.lastIndexOf(':') + 1).toLowerCase();
    if (!_unseen.contains(local)) {
      onTag(local, tag);
    } else if (!tag.endsWith('/>')) {
      at = _afterClosing(s, at, name);
      if (at < 0) return letters;
    }
  }
}

/// Where the tag that starts at [from] ends; a > inside quotes doesn't end it.
int _tagEnd(String s, int from) {
  var quote = 0;
  for (var i = from + 1; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (quote != 0) {
      if (c == quote) quote = 0;
    } else if (c == 0x3e) {
      return i;
    } else if (c == 0x22 || c == 0x27) {
      quote = c;
    }
  }
  return -1;
}

/// Where the text after element [name]'s closing tag starts, or -1.
int _afterClosing(String s, int from, String name) {
  final close = name.toLowerCase();
  while (true) {
    final i = s.indexOf('</', from);
    if (i < 0) return -1;
    from = i + 2;
    final end = from + name.length;
    if (end < s.length &&
        s.substring(from, end).toLowerCase() == close &&
        ' \t\r\n>'.contains(s[end])) {
      final gt = s.indexOf('>', end);
      return gt < 0 ? -1 : gt + 1;
    }
  }
}

int _countLetters(String s, int from, int to) {
  var n = 0;
  for (var i = from; i < to; i++) {
    final c = s.codeUnitAt(i);
    if (c == 0x26) {
      // An entity, most often a space.
      final end = s.substring(i, min(to, i + 10)).indexOf(';');
      if (end > 0) {
        i += end;
        continue;
      }
    }
    if (c > 0x20 && c != 0xa0 && c != 0x3000) n++;
  }
  return n;
}

/// Whether two small gray pictures show the same art, whatever their
/// brightness and contrast: how well they correlate.
bool sameArt(List<double> a, List<double> b) {
  double mean(List<double> v) => v.reduce((x, y) => x + y) / v.length;
  final ma = mean(a), mb = mean(b);
  var ab = 0.0, aa = 0.0, bb = 0.0;
  for (var i = 0; i < a.length; i++) {
    final x = a[i] - ma, y = b[i] - mb;
    ab += x * y;
    aa += x * x;
    bb += y * y;
  }
  final flat = a.length; // less than one gray level of spread
  if (aa < flat || bb < flat) return aa < flat && bb < flat;
  return ab / sqrt(aa * bb) > 0.8;
}
