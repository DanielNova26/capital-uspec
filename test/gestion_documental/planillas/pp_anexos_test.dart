import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/gestion_documental/planillas/pp_anexos_models.dart';
import 'package:todo/gestion_documental/planillas/pp_models.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_anexos.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_planillas.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_service.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_widgets.dart';

final imagen = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Picker extends FilePicker {
  _Picker(this.files);
  final List<PlatformFile> files;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(allowMultiple, isTrue);
    expect(withData, isTrue);
    return FilePickerResult(files);
  }
}

void main() {
  test('validación de anexos y modelos conserva los metadatos históricos', () {
    expect(
      AnexoLocalPlanilla(nombre: 'Recibo.png', contenido: imagen).tipo,
      'image/png',
    );
    expect(
      () => AnexoLocalPlanilla(nombre: 'Recibo.pdf', contenido: imagen),
      throwsFormatException,
    );
    expect(
      () => AnexoLocalPlanilla(
        nombre: 'Recibo.png',
        contenido: Uint8List(maxBytesAnexoPlanilla + 1),
      ),
      throwsFormatException,
    );
    expect(
      () => AnexoLocalPlanilla(nombre: '../Recibo.png', contenido: imagen),
      throwsFormatException,
    );
    final a = {
      'id': 'uno',
      'nombre': 'Recibo.png',
      'tipo': 'image/png',
      'bytes': imagen.length,
      'path': 'tesoreria_anexos/A/p/uno',
      'creadoPor': 'tesoreria',
    };
    final p = PpPlanilla.fromMap('p', {
      'anexosTesoreria': [a],
    });
    expect(p.copyWith(estado: PpEstado.firmada).toMap()['anexosTesoreria'], [
      a,
    ]);
    expect(PpPlanilla.fromMap('anterior', {}).anexosTesoreria, isEmpty);
  });

  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    for (final escala in [1.0, 2.0]) {
      testWidgets(
        'anexos compactos y vista previa bajo demanda a $ancho texto $escala',
        (tester) async {
          tester.view.reset();
          tester.view.physicalSize = Size(ancho, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          var llamadas = 0;
          const nombre =
              'Recibo del proveedor con nombre largo para revisar antes de pagar.png';
          final a = AnexoPlanilla(
            id: 'a',
            nombre: nombre,
            tipo: 'image/png',
            bytes: imagen.length,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                platform: ancho == 390
                    ? TargetPlatform.android
                    : ancho == 768
                    ? TargetPlatform.iOS
                    : TargetPlatform.windows,
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(escala)),
                child: child!,
              ),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ListaAnexosPlanilla(
                    anexos: [a],
                    cargar: (_) async {
                      llamadas++;
                      return imagen;
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(llamadas, 0);
          expect(find.byType(Image), findsNothing);
          await tester.tap(find.byTooltip('Vista previa de $nombre'));
          await tester.pumpAndSettle();
          expect(llamadas, 1);
          expect(find.byType(Image), findsOneWidget);
          expect(
            find.byTooltip('Cerrar vista previa').hitTestable(),
            findsOneWidget,
          );
          await tester.tap(find.byTooltip('Cerrar vista previa'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'seleccionar varios archivos permite quitar uno antes de guardar',
    (tester) async {
      FilePicker.platform = _Picker([
        for (final n in ['Uno.png', 'Dos.png'])
          PlatformFile(name: n, size: imagen.length, bytes: imagen),
      ]);
      var archivos = <AnexoLocalPlanilla>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SeleccionAnexosPlanilla(
                archivos: archivos,
                onChanged: (v) => setState(() => archivos = v),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Adjuntar'));
      await tester.pumpAndSettle();
      expect(archivos, hasLength(2));
      expect(find.text('Dos.png'), findsOneWidget);
      await tester.tap(find.byTooltip('Quitar Uno.png'));
      await tester.pumpAndSettle();
      expect(archivos.single.nombre, 'Dos.png');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'un fallo al adjuntar no envía y el reintento conserva un solo borrador',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FilePicker.platform = _Picker([
        for (final n in ['Uno.png', 'Dos.png'])
          PlatformFile(name: n, size: imagen.length, bytes: imagen),
      ]);
      final llamadas = <String>[];
      var fallo = true;
      final subidos = <TesoreriaDato>[];
      final data = <String, dynamic>{
        'nivel': 'tesoreria',
        'puedeOperar': true,
        'hoy': '2026-12-28',
        'conceptos': [
          {
            'id': 's',
            'codigo': 'S01',
            'nombre': 'PROVEEDORES',
            'tipo': 'salida',
            'activo': true,
          },
        ],
        'terceros': [
          {
            'documento': '900123456',
            'razonSocial': 'Proveedor',
            'faltantesPago': <String>[],
          },
        ],
      };
      final p = <String, dynamic>{'id': 'p', 'numero': 1};
      final ctx = TesoreriaCtx(
        empresaId: 'A',
        data: data,
        recargar: () async {},
        operar: (a, [d = const {}]) async {
          llamadas.add(a == 'subirAnexoPlanilla' ? '$a:${d['nombre']}' : a);
          if (a == 'crearPlanilla') {
            p.addAll(d);
            return p;
          }
          if (a == 'subirAnexoPlanilla') {
            if (d['nombre'] == 'Dos.png' && fallo) {
              fallo = false;
              throw StateError('Sin conexión');
            }
            subidos.add({
              'id': d['nombre'],
              'nombre': d['nombre'],
              'bytes': imagen.length,
              'tipo': 'image/png',
            });
            return {'anexos': subidos};
          }
          if (a == 'prepararFirma')
            return {'planilla': p, 'terceros': data['terceros']};
          return {};
        },
        generarPdfFirma: (_) async {
          llamadas.add('PDF');
          return 'firma';
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  final r = await dialogoPlanillaTesoreria(
                    context,
                    ctx,
                    cuentas: [
                      {
                        'id': 'c',
                        'nit': '900123456',
                        'proveedorNombre': 'Proveedor',
                        'factura': 'F1',
                        'conceptoId': 's',
                        'saldoCentavos': 10000,
                      },
                    ],
                  );
                  if (r != null)
                    await enviarPlanillaAuditoriaTesoreria(ctx, '${r['id']}');
                },
                child: const Text('Crear'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Crear'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre de la planilla'),
        'PAGO CON ANEXOS',
      );
      await tester.ensureVisible(find.text('Adjuntar'));
      await tester.tap(find.text('Adjuntar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar planilla'));
      await tester.pumpAndSettle();
      expect(llamadas, [
        'crearPlanilla',
        'subirAnexoPlanilla:Uno.png',
        'subirAnexoPlanilla:Dos.png',
      ]);
      expect(find.textContaining('No se envió a Auditoría'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(llamadas, [
        'crearPlanilla',
        'subirAnexoPlanilla:Uno.png',
        'subirAnexoPlanilla:Dos.png',
        'subirAnexoPlanilla:Dos.png',
        'prepararFirma',
        'PDF',
        'vincularFirma',
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
