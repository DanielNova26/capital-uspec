import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/gestion_documental/gd_models.dart';
import 'package:todo/gestion_documental/gd_service.dart';
import 'package:todo/gestion_documental/gd_firmas_screen.dart';
import 'package:todo/gestion_documental/widgets/gd_selector_firma.dart';
import 'package:todo/services/task_service.dart';
import '../support/memory_firestore.dart';

final pngFirma = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Storage extends Fake implements FirebaseStorage {
  final archivos = <String, Uint8List>{};
  @override
  Reference ref([String? path]) => _Reference(this, path!);
}

class _Reference extends Fake implements Reference {
  _Reference(this.storage, this.path);
  @override
  final _Storage storage;
  final String path;
  @override
  UploadTask putData(Uint8List data, [SettableMetadata? metadata]) {
    storage.archivos[path] = data;
    return _Upload();
  }

  @override
  Future<String> getDownloadURL() async => 'https://example.test/$path';
}

class _Snapshot extends Fake implements TaskSnapshot {}

class _Upload extends Fake implements UploadTask {
  @override
  Future<T> then<T>(
    FutureOr<T> Function(TaskSnapshot) onValue, {
    Function? onError,
  }) => Future<TaskSnapshot>.value(_Snapshot()).then(onValue, onError: onError);
}

FirmaUsuarioDoc perfil() => FirmaUsuarioDoc(
  empresaId: 'A',
  userId: 'persona',
  nombre: 'Persona de prueba',
  cargo: 'Auditoría',
  firmaBlob: pngFirma,
  firmas: [
    FirmaOpcionDoc(
      id: 'principal',
      nombre: 'Firma completa',
      pathFirma: 'firmas_doc/A/persona/firma.png',
      firmaBlob: pngFirma,
    ),
    FirmaOpcionDoc(
      id: 'segunda',
      nombre: 'Iniciales',
      pathFirma: 'firmas_doc/A/persona/segunda.png',
      firmaBlob: pngFirma,
    ),
  ],
);

class _Firmas extends Fake implements GdService {
  @override
  Stream<FirmaUsuarioDoc?> streamFirmaUsuario({
    required String empresaId,
    required String userId,
  }) => Stream.value(perfil());
}

void main() {
  test(
    'agregar conserva la firma principal, usa otra ruta y selecciona la alternativa sin cambiar el perfil',
    () async {
      final db = MemoryFirestore(), storage = _Storage();
      addTearDown(db.close);
      db.documents['TBL_USUARIOS/persona'] = {
        'empresaId': 'A',
        'empresas': ['A'],
        'appsPorEmpresa': true,
        'nombre': 'Persona de prueba',
        'urlFirma': 'https://example.test/anterior.png',
        'pathFirma': 'firmas_doc/A/persona/firma.png',
        'firmaBlob': pngFirma,
        'empresasDetalle': {
          'A': {
            'apps': ['planillaspagodashboard'],
            'cargo': 'Tesorería',
          },
        },
      };
      final service = GdService(
        db: db,
        storage: storage,
        taskService: TaskService(db: db, storage: storage),
      );
      await service.guardarFirmaUsuario(
        empresaId: 'A',
        userId: 'persona',
        firmaBytes: pngFirma,
        nombreFirma: 'Iniciales',
      );
      final actual = (await service.getFirmaUsuario(
        empresaId: 'A',
        userId: 'persona',
      ))!;
      expect(actual.opciones.map((f) => f.nombre), [
        'Firma principal',
        'Iniciales',
      ]);
      expect(actual.pathFirma, 'firmas_doc/A/persona/firma.png');
      final segunda = actual.opciones.last;
      expect(segunda.pathFirma, startsWith('firmas_doc/A/persona/auto_'));
      expect(storage.archivos.keys, [segunda.pathFirma]);
      final elegida = (await service.getFirmaUsuario(
        empresaId: 'A',
        userId: 'persona',
        firmaId: segunda.id,
      ))!;
      expect(elegida.pathFirma, segunda.pathFirma);
      expect(
        (await service.getFirmaUsuario(
          empresaId: 'A',
          userId: 'persona',
        ))!.pathFirma,
        actual.pathFirma,
      );
      await expectLater(
        service.getFirmaUsuario(
          empresaId: 'A',
          userId: 'persona',
          firmaId: 'ajena',
        ),
        throwsStateError,
      );
      await expectLater(
        service.guardarFirmaUsuario(
          empresaId: 'B',
          userId: 'persona',
          firmaBytes: pngFirma,
        ),
        throwsA(isA<GdException>()),
      );
      await expectLater(
        service.guardarFirmaUsuario(
          empresaId: 'A',
          userId: 'persona',
          firmaBytes: Uint8List(65537),
        ),
        throwsA(isA<GdException>()),
      );
      expect(
        db.documents['TBL_USUARIOS/persona']!['pathFirma'],
        'firmas_doc/A/persona/firma.png',
      );
    },
  );

  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    for (final escala in [1.0, 2.0]) {
      testWidgets(
        'Identidad y selector muestran varias firmas a $ancho texto $escala',
        (tester) async {
          tester.view.physicalSize = Size(ancho, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                platform: ancho == 390
                    ? TargetPlatform.android
                    : ancho == 768
                    ? TargetPlatform.iOS
                    : TargetPlatform.windows,
              ),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: TextScaler.linear(escala)),
                child: child!,
              ),
              home: GdFirmasScreen(
                empresaId: 'A',
                userId: 'persona',
                service: _Firmas(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Firma completa'), findsOneWidget);
          expect(find.text('Iniciales'), findsOneWidget);
          await tester.ensureVisible(find.text('Agregar otra firma'));
          await tester.tap(find.text('Agregar otra firma'));
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(TextField, 'Nombre de la firma'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          final ctx = tester.element(find.byType(GdFirmasScreen));
          final seleccion = mostrarSelectorFirmaDocumento(
            ctx,
            Future.value(perfil()),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Iniciales').hitTestable().last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirmar firma'));
          await tester.pumpAndSettle();
          expect(await seleccion, 'segunda');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
