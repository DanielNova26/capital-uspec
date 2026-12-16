import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/talento_humano/disciplinary_service.dart';
import 'package:todo/talento_humano/pedagogical_attention_dialog.dart';

const _person = DisciplinaryPerson(cedula: '123', name: 'Ana Pérez');

Future<void> openDialog(
  WidgetTester tester,
  Future<void> Function(DateTime, String, String) save, {
  double scale = 1,
  TargetPlatform platform = TargetPlatform.windows,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) =>
                  PedagogicalAttentionDialog(person: _person, onSave: save),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('exige motivo y llamado y guarda los valores escritos', (
    tester,
  ) async {
    final saved = <Object>[];
    await openDialog(tester, (date, reason, attention) async {
      saved.addAll([date, reason, attention]);
    });
    await tester.tap(find.text('Guardar llamado'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el motivo.'), findsOneWidget);
    expect(find.text('Escribe el llamado pedagógico.'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.enterText(find.byType(TextFormField).at(0), '  Puntualidad  ');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      '  Acordar horario.  ',
    );
    await tester.ensureVisible(find.text('Guardar llamado'));
    await tester.tap(find.text('Guardar llamado'));
    await tester.pumpAndSettle();
    expect(saved.skip(1).toList(), ['Puntualidad', 'Acordar horario.']);
    expect(find.byType(PedagogicalAttentionDialog), findsNothing);
  });

  testWidgets(
    'conserva el contenido si el guardado falla y permite reintentar',
    (tester) async {
      var calls = 0;
      await openDialog(tester, (_, reason, attention) async {
        calls++;
        if (calls == 1) throw StateError('Sin conexión');
      });
      await tester.enterText(find.byType(TextFormField).at(0), 'Motivo');
      await tester.enterText(find.byType(TextFormField).at(1), 'Orientación');
      await tester.tap(find.text('Guardar llamado'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No fue posible guardar.'), findsOneWidget);
      expect(find.text('Orientación'), findsOneWidget);
      await tester.tap(find.text('Guardar llamado'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byType(PedagogicalAttentionDialog), findsNothing);
    },
  );

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0]) {
      testWidgets(
        'formulario $platform a $width px con texto al 200 % y teclado',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await openDialog(
            tester,
            (_, reason, attention) async {},
            scale: 2,
            platform: platform,
          );
          expect(tester.takeException(), isNull);
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byType(TextFormField).at(1));
          await tester.enterText(
            find.byType(TextFormField).at(1),
            'Se orienta a la persona y se acuerdan compromisos de mejora.',
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Guardar llamado').hitTestable(), findsOneWidget);
          expect(find.text('Cancelar').hitTestable(), findsOneWidget);
        },
      );
    }
  }
}
