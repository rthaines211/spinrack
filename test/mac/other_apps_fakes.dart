/// What LCS answers about another app's library (server/other_apps.go).
final broughtJson = {
  'imports': [
    {'id': 1, 'app': 'ComicRack', 'at': 1767225600000, 'comics': 12, 'undone': true},
    {'id': 2, 'app': 'YACReader', 'at': 1767225600000, 'comics': 1, 'undone': false},
  ],
  'yacreader_folders': ['/Users/me/Comics'],
};

final placesJson = {
  'id': 'abc',
  'app': 'YACReader',
  'comics': 20,
  'marked': 9,
  'bring': [
    {'comic_id': 's1-1', 'series': 'Saga', 'number': '1', 'file': 'Saga 001.cbz',
      'read': true, 'page': 23, 'pages': 24, 'was_page': 3, 'was_pages': 24},
    {'comic_id': 's1-2', 'series': 'Saga', 'number': '2', 'file': 'Saga 002.cbz',
      'read': false, 'page': 4, 'pages': 24, 'at': 1767225600000},
  ],
  'kept_newer': 2,
  'kept_ahead': 1,
  'hidden': 1,
  'not_found': [
    {'file': 'Old/A Comic That Was Sold a Long Time Ago and Has a Long Name 001.cbz'},
  ],
  'unclear': [
    {'file': r'Bone\Bone 001.cbz', 'series': 'Bone', 'number': '1'},
  ],
};

final comicListJson = {
  'name': 'Civil War, and Everything Around It in the Order It Came Out',
  'have': 1,
  'missing': 1,
  'unclear': 1,
  'books': [
    {'series': 'Saga', 'number': '1', 'year': 2012, 'state': 'have',
      'comic_id': 's1-1', 'comic_file': 'Saga 001.cbz', 'comic_series': 'Saga'},
    {'series': 'Civil War', 'number': '2', 'year': 2006, 'state': 'missing'},
    {'series': 'Bone', 'number': '1', 'state': 'unclear'},
  ],
};
