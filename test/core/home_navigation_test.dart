import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/core/home_navigation.dart';
import 'package:todo/widgets/internal_module_layout.dart';

void main() {
  test('las piezas compartidas no vuelven a importar la pantalla de inicio', () {
    for (final ruta in [
      'lib/core/guarded_module_page.dart',
      'lib/widgets/internal_module_layout.dart',
      'lib/core/home_navigation.dart',
    ]) {
      expect(File(ruta).readAsStringSync(), isNot(contains('home_screen.dart')));
    }
    expect(File('lib/main.dart').readAsStringSync(), contains('registrarHome('));
  });

  testWidgets('el inicio conserva la persona y la empresa activa', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    registrarHome((u, e) => Scaffold(body: Text('inicio $u $e')));
    await tester.pumpWidget(
      const MaterialApp(
        home: InternalModuleLayout(
          title: 'Módulo',
          accentColor: Colors.blue,
          userId: 'u1',
          empresaId: 'e1',
          child: SizedBox(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.home_rounded));
    await tester.pumpAndSettle();
    expect(find.text('inicio u1 e1'), findsOneWidget);
  });
}
