import 'package:atompro/data/atom_http.dart';
import 'package:atompro/design/atom_theme.dart';
import 'package:atompro/screens/account/atom_notification_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like `GET/POST api/notifications/settings`.
class _FakeHttp extends AtomHttp {
  _FakeHttp({this.failSave = false});

  /// Every save the screen sent, in order.
  final List<Map<String, dynamic>> saved = [];
  final bool failSave;

  /// The server's own state, so a save answers with what it really stored.
  final Map<String, bool> _state = {'order_status': true, 'instalment_paid': true, 'deal_closed': false};

  Map<String, dynamic> get _answer => {
        'types': [
          {'type': 'order_status', 'label': 'Order updates', 'enabled': _state['order_status']},
          {'type': 'instalment_paid', 'label': 'Payments received', 'enabled': _state['instalment_paid']},
          {'type': 'deal_closed', 'label': 'Deal settled', 'enabled': _state['deal_closed']},
        ],
      };

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      path == 'notifications/settings' ? _answer : throw StateError('unexpected GET $path');

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    if (path != 'notifications/settings') throw StateError('unexpected POST $path');
    final prefs = Map<String, dynamic>.from(body!['preferences'] as Map);
    saved.add(prefs);
    if (failSave) throw AtomApiException('Could not save.');
    prefs.forEach((k, v) => _state[k] = v as bool);
    return _answer;
  }
}

void main() {
  Future<void> open(WidgetTester tester, _FakeHttp http) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [atomHttpProvider.overrideWithValue(http)],
      child: MaterialApp(theme: AtomTheme.light(), home: const AtomNotificationSettingsScreen()),
    ));
    await tester.pumpAndSettle();
  }

  bool switchAt(WidgetTester tester, String label) {
    final row = find.ancestor(of: find.text(label), matching: find.byType(Row)).last;
    return tester.widget<Switch>(find.descendant(of: row, matching: find.byType(Switch))).value;
  }

  testWidgets('draws one switch per type, in the position the server sent', (tester) async {
    await open(tester, _FakeHttp());

    expect(find.text('Order updates'), findsOneWidget);
    expect(find.text('Payments received'), findsOneWidget);
    expect(find.text('Deal settled'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(3));

    expect(switchAt(tester, 'Order updates'), isTrue);
    expect(switchAt(tester, 'Deal settled'), isFalse);
  });

  testWidgets('turning one off sends only that switch', (tester) async {
    final http = _FakeHttp();
    await open(tester, http);

    await tester.tap(find.text('Order updates'));
    await tester.pumpAndSettle();

    expect(http.saved, [
      {'order_status': false}
    ]);
    expect(switchAt(tester, 'Order updates'), isFalse);
    // The others are untouched by a save that never mentioned them.
    expect(switchAt(tester, 'Payments received'), isTrue);
  });

  testWidgets('a refused save puts the switch back', (tester) async {
    final http = _FakeHttp(failSave: true);
    await open(tester, http);

    await tester.tap(find.text('Payments received'));
    await tester.pumpAndSettle();

    expect(http.saved, [
      {'instalment_paid': false}
    ]);
    expect(switchAt(tester, 'Payments received'), isTrue);
  });
}
