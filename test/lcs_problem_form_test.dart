import 'dart:io';

import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:flutter_test/flutter_test.dart';

/// GitHub shows a plain, empty issue when the form isn't there or isn't right,
/// and says nothing. So the link and the form are kept together here.
void main() {
  final name = Uri.parse(macProblemUrl).queryParameters['template'];
  final form = File('.github/ISSUE_TEMPLATE/$name').readAsStringSync();
  final fields = form.split(RegExp(r'^  - type: ', multiLine: true)).skip(1);

  test('LCS opens a form that is there, and GitHub can show it', () {
    expect(form, isNot(contains('\t')));
    for (final key in ['name', 'description', 'body']) {
      expect(form, matches(RegExp('^$key:', multiLine: true)));
    }
    final ids = <String>{};
    for (final field in fields) {
      final type = field.split('\n').first;
      expect(['markdown', 'textarea', 'input', 'dropdown'], contains(type));
      if (type == 'markdown') continue;
      expect(field, contains('      label: '));
      final id = RegExp(r'^    id: (.+)$', multiLine: true).firstMatch(field)!;
      expect(ids.add(id[1]!), isTrue, reason: 'two fields ${id[1]}');
      if (type == 'dropdown') expect(field, contains('      options:\n'));
    }
  });

  test('it asks for what a problem needs, and says that it is public', () {
    String needed(String id) => fields.singleWhere(
        (f) => f.contains('    id: $id\n') && f.contains('required: true'));
    needed('what');
    needed('mac');
    expect(needed('folder'), contains('network drive or NAS'));
    expect(needed('diagnostics'), contains('copied already'));
    expect(form, contains('Everyone can read this page'));
    expect(form, contains('/security/advisories/new'));
  });
}
