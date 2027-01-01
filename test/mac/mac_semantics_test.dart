import 'dart:ui' as ui;

import 'package:comic_reader_app/services/mac_semantics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Writes down what goes to the system.
class _Told implements ui.SemanticsUpdateBuilder {
  final nodes = <({String label, String tooltip})>[];
  final children = <int, List<int>>{};

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName != #updateNode) return super.noSuchMethod(call);
    final v = call.namedArguments;
    children[v[#id] as int] = v[#childrenInTraversalOrder] as List<int>;
    nodes.add((label: v[#label] as String, tooltip: v[#tooltip] as String));
  }
}

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  final told = _Told();

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _Both(NamedByTooltip(super.createSemanticsUpdateBuilder()),
          NamedByTooltip(told));
}

class _Both implements ui.SemanticsUpdateBuilder {
  final ui.SemanticsUpdateBuilder a, b;
  _Both(this.a, this.b);

  @override
  ui.SemanticsUpdate build() => a.build();

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName != #updateNode) return super.noSuchMethod(call);
    Function.apply(a.updateNode, const [], call.namedArguments);
    Function.apply(b.updateNode, const [], call.namedArguments);
  }
}

void main() {
  final binding = _Binding();

  testWidgets('a button that is only an icon is named by its tooltip', (t) async {
    final on = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      home: Column(children: [
        IconButton(
            tooltip: 'Options for Comics',
            icon: const Icon(Icons.more_horiz),
            onPressed: () {}),
        Tooltip(
            message: 'The address for other apps',
            child: TextButton(
                onPressed: () {}, child: const Text('Use Another App'))),
      ]),
    ));
    final labels = [for (final n in binding.told.nodes) n.label];
    expect(labels, contains('Options for Comics'));
    expect(labels, contains('Use Another App'));
    expect(labels, isNot(contains('The address for other apps')));
    on.dispose();
  });

  testWidgets('what floats is told where it is drawn, not under its opener',
      (t) async {
    binding.told.children.clear();
    final on = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      home: Material(child: Slider(value: .5, onChanged: (_) {})),
    ));
    SemanticsNode? slider;
    void look(SemanticsNode n) {
      if (n.getSemanticsData().flagsCollection.isSlider) slider = n;
      n.visitChildren((c) {
        look(c);
        return true;
      });
    }

    look(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    final told = binding.told.children;
    expect(told[slider!.id], isEmpty);
    // Each node in one place, and none told of that isn't there.
    final all = [for (final c in told.values) ...c];
    expect(all.toSet(), hasLength(all.length));
    expect(told.keys.toSet().containsAll(all), isTrue);
    expect(all, hasLength(told.length - 1));
    on.dispose();
  });
}
