import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_excel.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_service.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_screen.dart';
import 'package:todo/gestion_documental/planillas/pp_excel_parser.dart';

final conceptos = <TesoreriaDato>[
  {
    'id': 'salida',
    'codigo': 'PROV',
    'nombre': 'Proveedores y materias primas',
    'tipo': 'salida',
    'activo': true,
  },
  {
    'id': 'entrada',
    'codigo': 'CLIENTES',
    'nombre': 'Pago de clientes',
    'tipo': 'entrada',
    'activo': true,
  },
];
TesoreriaDato datos(String nivel) => {
  'nivel': nivel,
  'puedeEditarPresupuesto': nivel == 'gerencia',
  'config': {},
  'conceptos': conceptos,
  'presupuesto': [
    {
      'conceptoId': 'salida',
      'periodo': '2026-12',
      'valorCentavos': 20000,
      'revision': 1,
    },
    {
      'conceptoId': 'entrada',
      'periodo': '2026-12',
      'valorCentavos': 30000,
      'revision': 1,
    },
  ],
  'cuentas': [
    {
      'id': 'f1',
      'nit': '001234567',
      'factura': 'FAC-001',
      'vencimiento': '2026-12-01',
      'saldoCentavos': 12500,
      'proveedorNombre':
          'Proveedor con una razón social extensa para revisión de tamaños reales',
      'conceptoId': 'salida',
      'estado': 'reservada',
    },
    {
      'id': 'f2',
      'nit': '001234567',
      'factura': 'FAC-002',
      'vencimiento': '2026-12-20',
      'saldoCentavos': 2500,
      'proveedorNombre': 'Proveedor local',
      'conceptoId': 'salida',
      'estado': 'pendiente',
    },
  ],
  'borradores': [
    {
      'id': 'b1',
      'periodo': '2026-12',
      'estado': 'borrador',
      'nombre': 'Semana 50',
      'totalCentavos': 12500,
      'banco': 'BBVA',
      'lineas': [
        {'factura': 'FAC-001', 'proveedorNombre': 'Proveedor local'},
      ],
    },
  ],
  'proveedores': [
    {
      'id': 'p1',
      'nit': '001234567',
      'razonSocial':
          'Proveedor con una razón social extensa para revisión de tamaños reales',
      'correoRut': 'contacto@example.com',
      'correoPagos': 'pagos@example.com',
      'activo': true,
    },
  ],
};

void main() {
  test(
    'formatos condicionales no remapean porcentajes y los IDs custom no colisionan',
    () {
      final libro = Excel.createExcel();
      libro['Sheet1'].cell(CellIndex.indexByString('A1'))
        ..value = DoubleCellValue(0.25)
        ..cellStyle = CellStyle(numberFormat: NumFormat.standard_9);
      final zip = ZipDecoder().decodeBytes(libro.encode()!);
      final nuevo = Archive();
      for (final entry in zip) {
        if (entry.name != 'xl/styles.xml') {
          nuevo.addFile(entry);
          continue;
        }
        var xml = utf8.decode(entry.content as List<int>);
        const defs =
            '<numFmts count="2"><numFmt numFmtId="44" formatCode="#,##0.00"/><numFmt numFmtId="500" formatCode="0.000"/></numFmts>';
        xml = xml.replaceAll(
          RegExp(r'<numFmts\b[^>]*(?:/>|>[\s\S]*?</numFmts>)'),
          defs,
        );
        xml = xml.replaceAll(
          '</styleSheet>',
          '<dxfs count="1"><dxf><numFmt numFmtId="9" formatCode="0%"/></dxf></dxfs></styleSheet>',
        );
        final datos = utf8.encode(xml);
        nuevo.addFile(ArchiveFile(entry.name, datos.length, datos));
      }
      final parsed = PpExcelParser().decodeWorkbook(
        Uint8List.fromList(ZipEncoder().encode(nuevo)!),
      );
      expect(
        (parsed['Sheet1'].cell(CellIndex.indexByString('A1')).value
                as DoubleCellValue)
            .value,
        0.25,
      );
    },
  );

  test(
    'reservar no ejecuta ni duplica cartera; Gerencia es la autoridad presupuestal',
    () {
      final d = datos('gerencia');
      final r = resumenTesoreria(
        periodo: '2026-12',
        conceptos: conceptos,
        presupuesto: filasTesoreria(d['presupuesto']),
        cuentas: filasTesoreria(d['cuentas']),
        borradores: filasTesoreria(d['borradores']),
      );
      expect(r, {
        'entradas': 30000,
        'salidas': 20000,
        'flujo': 10000,
        'reservado': 12500,
        'pendiente': 15000,
      });
      expect(tesoreriaEditaPresupuesto('gerencia'), isFalse);
      expect(
        tesoreriaEditaPresupuesto('gerencia', gerenciaAutorizada: true),
        isTrue,
      );
      expect(tesoreriaEditaPresupuesto('admin_doc'), isFalse);
      expect(tesoreriaEditaPresupuesto('tesoreria'), isFalse);
      expect(tesoreriaPreparaPagos('gerencia'), isFalse);
      expect(leerCentavosTesoreria('12500,07'), 1250007);
      expect(() => leerCentavosTesoreria('1.234'), throwsFormatException);
      expect(() => leerCentavosTesoreria('-10'), throwsFormatException);
    },
  );

  test(
    'plantilla completa de proveedor y carga por empresa con identificadores de texto',
    () {
      final bytes = plantillaProveedorTesoreria([
        {'nit': '001234567', 'numeroCuenta': '0001234'},
      ]);
      final hoja = Excel.decodeBytes(bytes).tables['PROVEEDORES']!;
      expect(
        hoja.rows.first.map((c) => c!.value.toString()),
        columnasProveedorTesoreria,
      );
      expect(hoja.rows[1][1]!.value, isA<TextCellValue>());
      expect(hoja.rows[1][1]!.value.toString(), '001234567');
      final excel = Excel.createExcel();
      excel.rename('Sheet1', 'CUENTAS_POR_PAGAR');
      final s = excel['CUENTAS_POR_PAGAR'];
      s.appendRow(
        [
          'EMPRESA_ID',
          'NIT',
          'FACTURA',
          'VENCIMIENTO',
          'SALDO_COP',
          'CONCEPTO_CODIGO',
        ].map(TextCellValue.new).toList(),
      );
      for (final row in [
        ['A', '001234567', 'F1', '2026-12-14', '123.45', 'PROV'],
        ['B', '001234567', 'F2', '2026-12-14', '50', 'PROV'],
        ['A', '001234567', 'F1', '2026-12-14', '50', 'PROV'],
        ['A', '001234567', 'F3', '2026-02-30', '50', 'PROV'],
      ]) {
        s.appendRow(row.map(TextCellValue.new).toList());
      }
      final r = leerCuentasTesoreria(
        Uint8List.fromList(excel.encode()!),
        nombresEmpresa: {'A'},
        conceptos: conceptos,
      );
      expect(r.filas.length, 1);
      expect(r.filas.single['saldoCentavos'], 12345);
      expect(r.filas.single['nit'], '001234567');
      expect(r.incidencias.length, 3);
    },
  );

  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    for (final escala in [1.0, 2.0]) {
      testWidgets(
        'seis tareas sin desbordes a $ancho y texto $escala en Android/iOS',
        (tester) async {
          tester.view.physicalSize = Size(ancho, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData(platform: platform),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(escala)),
                  child: child!,
                ),
                home: TesoreriaWorkspace(
                  empresaId: 'A',
                  data: datos('desarrollador'),
                  onOperate: (_, [datos = const {}]) async => {},
                  onReload: () async {},
                ),
              ),
            );
            await tester.pumpAndSettle();
            for (final seccion in [
              'Presupuesto',
              'Cuentas por pagar',
              'Planillas',
              'Proveedores',
              'Conceptos',
            ]) {
              final compacta = ancho < 1000 * escala;
              if (compacta) {
                await tester.ensureVisible(
                  find.byType(DropdownButtonFormField<int>),
                );
                await tester.tap(find.byType(DropdownButtonFormField<int>));
                await tester.pumpAndSettle();
                await tester.tap(find.text(seccion).last);
              } else {
                await tester.tap(find.widgetWithText(ListTile, seccion));
              }
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$platform $seccion',
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
          }
        },
      );
    }
  }

  testWidgets(
    'ajuste real con motivo, revisión y teclado en pantalla compacta',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final llamadas = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: TesoreriaWorkspace(
            empresaId: 'A',
            data: datos('gerencia'),
            onOperate: (a, [d = const {}]) async {
              llamadas.add(a);
              expect(d['valorCentavos'], 25000);
              expect(d['revision'], anyOf(0, 1));
              expect(d['motivo'], 'Ajuste aprobado');
              return {};
            },
            onReload: () async {},
          ),
        ),
      );
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Presupuesto').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ajustar presupuesto').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustar presupuesto').first);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextFormField).first, '250.00');
      await tester.enterText(
        find.byType(TextFormField).last,
        'Ajuste aprobado',
      );
      await tester.ensureVisible(find.text('Guardar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(llamadas, ['guardarPresupuesto']);
      expect(tester.takeException(), isNull);
    },
  );

  final source = Platform.environment['TESORERIA_XLSX'];
  if (source != null) {
    test(
      'archivo real DATOS: filtra empresas y anticipos sin importar a producción',
      () {
        final r = leerCuentasTesoreria(
          File(source).readAsBytesSync(),
          nombresEmpresa: {'Capital Uspec 2025'},
          conceptos: conceptos,
          conceptoDefecto: 'salida',
        );
        expect(r.filas, isNotEmpty);
        expect(
          r.filas.every(
            (f) =>
                f['empresaOrigen'] == 'Capital Uspec 2025' &&
                (f['saldoCentavos'] as int) > 0,
          ),
          isTrue,
        );
        // Solo conteos: nunca se imprimen datos de los proveedores de la fuente.
        expect(r.incidencias, isNotEmpty);
      },
    );
  }
}
