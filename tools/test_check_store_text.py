"""python3 -m unittest tools/test_check_store_text.py"""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_store_text as store  # noqa: E402

GOOD = {
    'name': 'SpinRack: CBZ Comic Reader\n', 'subtitle': 'PDF, Komga & Kavita',
    'keywords': 'opds,manga,graphic,novel', 'description': 'Read comics.',
}


class StoreText(unittest.TestCase):
    def run_check(self, **changes):
        with tempfile.TemporaryDirectory() as d:
            for field, value in {**GOOD, **changes}.items():
                if value is not None:
                    (Path(d) / f'{field}.txt').write_text(value, 'utf-8')
            return store.check(Path(d))

    def fails(self, part, **changes):
        errors, _ = self.run_check(**changes)
        self.assertTrue(any(part in e for e in errors), f'{part!r} in {errors}')

    def test_good_text_passes(self):
        self.assertEqual(self.run_check(), ([], []))

    def test_the_repo_passes(self):
        self.assertEqual(store.main(['x']), 0)

    def test_limits(self):
        self.fails('31 of 30', name='x' * 31)
        self.fails('31 of 30', subtitle='x' * 31)
        self.fails('101 of 100', keywords='x' * 101)
        self.fails('171 of 170', promotional_text='x' * 171)
        self.fails('4001 of 4000', description='x' * 4001)

    def test_the_last_line_end_is_not_counted(self):
        self.assertEqual(self.run_check(subtitle='x' * 30 + '\n')[0], [])

    def test_repeats_and_plurals(self):
        self.fails('twice', keywords='manga,opds,manga')
        self.fails('count as one word', keywords='novel,novels')
        self.fails('count as one word', keywords='vinetas,viñeta')
        self.fails('already in the name', keywords='comics,opds')
        self.fails('already in the subtitle', keywords='komga,opds')

    def test_commas(self):
        self.fails('space beside a comma', keywords='opds, manga')
        self.fails('empty word', keywords='opds,,manga')
        self.fails('empty word', keywords='opds,manga,')

    def test_missing_file(self):
        self.fails('missing', subtitle=None)

    def test_other_companies(self):
        self.fails("another company's name", keywords='opds,dropbox')
        self.fails("another company's name", name='SpinRack for Marvel')

    def test_price(self):
        self.fails('has a price', subtitle='Only $12.99')

    def test_warnings_do_not_fail(self):
        errors, warnings = self.run_check(keywords='bd,free', subtitle='CBZ, PDF')
        self.assertEqual(errors, [])
        self.assertEqual(len(warnings), 3)

    def test_english_copies_match_the_us_text(self):
        with tempfile.TemporaryDirectory() as d:
            for name in ('en-US', 'en-GB', 'fr-FR'):
                (Path(d) / name).mkdir()
                (Path(d) / name / 'name.txt').write_text(name, 'utf-8')
            us = Path(d) / 'en-US'
            self.assertEqual(store.unlike_us(Path(d) / 'en-GB', us),
                             ['name: differs from en-US'])
            self.assertEqual(store.unlike_us(Path(d) / 'fr-FR', us), [])
            self.assertEqual(store.unlike_us(us, us), [])

    def test_bytes_only_warn(self):
        errors, warnings = self.run_check(keywords='漫' * 40)
        self.assertEqual(errors, [])
        self.assertIn('120 bytes', warnings[0])


if __name__ == '__main__':
    unittest.main()
