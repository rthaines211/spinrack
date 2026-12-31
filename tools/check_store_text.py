#!/usr/bin/env python3
"""Checks the App Store text in fastlane/metadata before anyone pastes it.

    python3 tools/check_store_text.py            # every language
    python3 tools/check_store_text.py some/dir   # another metadata folder

Exits 1 when something breaks a rule. Warnings don't fail: they are choices to
look at. Why each search word is safe or risky: docs/app-store/keyword-risk.md
"""
import re
import sys
import unicodedata
from pathlib import Path

LIMITS = {
    'name': 30, 'subtitle': 30, 'keywords': 100, 'promotional_text': 170,
    'description': 4000, 'release_notes': 4000,
}
REQUIRED = ('name', 'subtitle', 'keywords', 'description')

# Never in the search words or the name: companies, characters and rival apps
# (App Review Guidelines 2.3.7 and 4.1(c), "Competing app names").
BANNED = {
    'marvel', 'dc', 'batman', 'superman', 'spiderman', 'xmen', 'avengers',
    'image', 'idw', 'viz', 'shonen', 'naruto', 'comixology', 'kindle',
    'amazon', 'dropbox', 'google', 'onedrive', 'icloud', 'apple', 'android',
    'panels', 'icomics', 'yacreader', 'chunky', 'comicrack', 'komic',
    'paperback', 'tachimanga', 'tachiyomi', 'mihon', 'globalcomix', 'tapas',
    'calibre', 'plex', 'jellyfin', 'bookorbit',
}
# Too broad to help (Apple's search advice), and the category is Books.
BROAD = {'app', 'game', 'free'}


def words(text):
    return re.findall(r'\w+', text.lower())


def stem(word):
    """A word without accents or a plural s, so repeats show up as equal."""
    plain = ''.join(c for c in unicodedata.normalize('NFD', word.lower())
                    if not unicodedata.combining(c))
    return plain[:-1] if len(plain) > 3 and plain.endswith('s') else plain


def check(folder):
    """(errors, warnings) for one language's folder."""
    errors, warnings, text = [], [], {}
    for field, limit in LIMITS.items():
        path = folder / f'{field}.txt'
        if not path.exists():
            if field in REQUIRED:
                errors.append(f'{field}: file is missing')
            continue
        # The line end that closes the file is not part of the text.
        value = unicodedata.normalize('NFC', path.read_text('utf-8')).strip()
        text[field] = value
        if not value and field in REQUIRED:
            errors.append(f'{field}: empty')
        if len(value) > limit:
            errors.append(f'{field}: {len(value)} of {limit} characters')
        if field in ('name', 'subtitle', 'keywords') and '\n' in value:
            errors.append(f'{field}: more than one line')

    raw = text.get('keywords', '')
    if re.search(r'\s,|,\s', raw):
        errors.append('keywords: space beside a comma')
    terms = raw.split(',') if raw else []
    if any(not t.strip() for t in terms):
        errors.append('keywords: empty word (two commas, or one at an end)')
    terms = [t.strip() for t in terms if t.strip()]
    if len(raw) <= LIMITS['keywords'] < len(raw.encode()):
        warnings.append(f'keywords: {len(raw.encode())} bytes. One Apple page '
                        'says 100 bytes, another 100 characters')

    shown = {}
    for field in ('name', 'subtitle'):
        for w in words(text.get(field, '')):
            if stem(w) in shown and shown[stem(w)][0] != field:
                warnings.append(f'{field}: "{w}" is already in the name')
            shown.setdefault(stem(w), (field, w))
    seen = {}
    for term in terms:
        for w in words(term):
            s = stem(w)
            if s in seen:
                same = seen[s] == w
                errors.append(f'keywords: "{w}" ' + ('twice' if same else
                              f'and "{seen[s]}" count as one word'))
            elif s in shown:
                errors.append(f'keywords: "{w}" is already in the {shown[s][0]}')
            seen.setdefault(s, w)
            if w in BROAD:
                warnings.append(f'keywords: "{w}" is too broad to help')
        if len(term) < 3 and term.isascii():
            warnings.append(f'keywords: "{term}" is short. Apple asks for more '
                            'than two characters')
    for field in ('name', 'keywords'):
        for w in words(text.get(field, '')):
            if w in BANNED:
                errors.append(f'{field}: "{w}" is another company\'s name')
    for field in ('name', 'subtitle'):
        if re.search(r'[$€£¥]\s*\d|\d\s*[$€£¥]', text.get(field, '')):
            errors.append(f'{field}: has a price')
    return errors, warnings


def unlike_us(folder, us):
    """Britain, Canada and Australia are meant to be copies of the US text."""
    if folder == us or not folder.name.startswith('en-') or not us.is_dir():
        return []
    names = {p.name for d in (folder, us) for p in d.glob('*.txt')}

    def read(d, name):
        return (d / name).read_text('utf-8').strip() if (d / name).exists() else None
    return [f'{n[:-4]}: differs from en-US' for n in sorted(names)
            if read(folder, n) != read(us, n)]


def main(argv):
    root = Path(argv[1]) if len(argv) > 1 else (
        Path(__file__).resolve().parent.parent / 'fastlane' / 'metadata')
    folders = sorted(p.parent for p in root.glob('*/name.txt'))
    if not folders:
        print(f'No store text in {root}')
        return 1
    failed = False
    for folder in folders:
        errors, warnings = check(folder)
        warnings += unlike_us(folder, root / 'en-US')
        failed |= bool(errors)
        print(f'{folder.name}: {"FAIL" if errors else "ok"}')
        for line in errors:
            print(f'  error    {line}')
        for line in warnings:
            print(f'  warning  {line}')
    return int(failed)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
