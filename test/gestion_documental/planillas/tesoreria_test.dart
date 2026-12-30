import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_avisos_firma.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_reportes_pdf.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_excel.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_logic.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_presupuesto.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_revision_cuentas.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_service.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_screen.dart';
import 'package:todo/gestion_documental/planillas/pp_excel_parser.dart';
import 'package:todo/gestion_documental/planillas/pp_archivo_plano.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_widgets.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_movimientos.dart';
import 'package:todo/gestion_documental/planillas/tesoreria/tesoreria_resumen_detalle.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

final conceptos = <TesoreriaDato>[
  {
    'id': 'salida',
    'codigo': 'S01',
    'nombre': 'PROVEEDORES',
    'tipo': 'salida',
    'activo': true,
  },
  {
    'id': 'entrada',
    'codigo': 'E01',
    'nombre': 'PAGO CLIENTES',
    'tipo': 'entrada',
    'activo': true,
  },
];

TesoreriaDato tercero(String doc, String nombre, {bool completo = true}) => {
  'id': doc,
  'documento': doc,
  'tipoDocumento': 'NIT',
  'dv': digitoVerificacionNit(doc),
  'razonSocial': nombre,
  'correoPagos': 'pagos@example.com',
  'bancoCodigo': '0007',
  'tipoCuenta': '2',
  'numeroCuenta': '12345678',
  'tieneNumero': true,
  'direccion': 'CALLE 1',
  'telefono': '6011234567',
  'categoria': 'Abarrotes',
  'pendienteCategoria': false,
  'tieneRut': true,
  'conDatosPago': true,
  'faltantes': completo ? <String>[] : ['Dirección'],
  'faltantesPago': <String>[],
};

TesoreriaDato datos(String nivel) {
  final opera = ['tesoreria', 'admin_doc', 'desarrollador'].contains(nivel);
  return {
    'nivel': nivel,
    'empresaNombre': 'Unión Temporal de Prueba',
    'puedeEditarPresupuesto': nivel == 'gerencia' || nivel == 'desarrollador',
    'puedeRegistrarEjecutado': opera || nivel == 'gerencia',
    'puedeOperar': opera,
    'puedeEliminar': nivel == 'desarrollador',
    'verNumeroCuenta': opera,
    'config': {'correoConfigurado': true},
    'hoy': '2026-12-16',
    'siguienteNumeroPlanilla': 3,
    'siguientesCodigos': {'entrada': 'E02', 'salida': 'S02'},
    'bancosEmisores': ['Bancolombia', 'Bogotá', 'BBVA', 'Davivienda'],
    'conceptos': conceptos,
    'presupuesto': [
      {
        'conceptoId': 'salida',
        'periodo': '2026-12',
        'valorCentavos': 2000000,
        'ejecutadoCentavos': 100000,
        'revision': 1,
      },
      {
        'conceptoId': 'entrada',
        'periodo': '2026-12',
        'valorCentavos': 3000000,
        'revision': 1,
      },
      {
        'conceptoId': 'salida',
        'periodo': '2026-11',
        'valorCentavos': 1500000,
        'revision': 2,
      },
    ],
    'cuentas': [
      {
        'id': 'f1',
        'nit': '900123456',
        'factura': 'FAC-001',
        'fechaFactura': '2026-10-01',
        'vencimiento': '2026-10-20',
        'saldoCentavos': 12500,
        'valorFacturaCentavos': 12500,
        'proveedorNombre':
            'Proveedor con una razón social extensa para revisión de tamaños reales',
        'deudor': 'Unión Temporal de Prueba',
        'estado': 'reservada',
      },
      {
        'id': 'f2',
        'nit': '901368212',
        'factura': 'FAC-002',
        'vencimiento': '2026-12-20',
        'saldoCentavos': 2500,
        'valorFacturaCentavos': 4000,
        'proveedorNombre': 'Proveedor local',
        'estado': 'pendiente',
        'abonos': [
          {'tipo': 'planilla', 'brutoCentavos': 1500, 'netoCentavos': 1500},
        ],
      },
      {
        'id': 'f3',
        'nit': '901368212',
        'factura': 'FAC-003',
        'vencimiento': '2026-12-01',
        'saldoCentavos': 9900,
        'proveedorNombre': 'Proveedor local',
        'estado': 'pagada',
      },
    ],
    'borradores': [
      {
        'id': 'b1',
        'numero': 2,
        'periodo': '2026-12',
        'fecha': '2026-12-15',
        'estado': 'borrador',
        'estadoVisible': 'borrador',
        'nombre': 'SEMANA 50',
        'totalCentavos': 12500,
        'banco': 'BBVA',
        'lineas': [
          {
            'id': 'f1',
            'cuentaId': 'f1',
            'nit': '900123456',
            'terceroNombre': 'PROVEEDOR EXTENSO',
            'factura': 'FAC-001',
            'conceptoId': 'salida',
            'valorCentavos': 12500,
          },
        ],
        'avisos': {},
      },
      {
        'id': 'b2',
        'numero': 1,
        'periodo': '2026-12',
        'fecha': '2026-12-10',
        'fechaPago': '2026-12-11',
        'estado': 'pagada',
        'estadoVisible': 'pagada',
        'nombre': 'SEMANA 49',
        'totalCentavos': 9900,
        'banco': 'Bancolombia',
        'lineas': [
          {
            'id': 'f3',
            'cuentaId': 'f3',
            'nit': '901368212',
            'terceroNombre': 'PROVEEDOR LOCAL',
            'factura': 'FAC-003',
            'conceptoId': 'salida',
            'valorCentavos': 9900,
          },
        ],
        'avisos': {
          '901368212': {'estado': 'enviado', 'correo': 'pagos@example.com'},
        },
      },
    ],
    'terceros': [
      tercero('900123456', 'PROVEEDOR EXTENSO DE PRUEBA S.A.S.'),
      tercero('901368212', 'PROVEEDOR LOCAL', completo: false),
    ],
    'anticipos': [
      {
        'id': 'a1',
        'nit': '901368212',
        'terceroNombre': 'PROVEEDOR LOCAL CON UNA RAZÓN SOCIAL MUY LARGA PARA PANTALLAS ESTRECHAS',
        'fecha': '2026-11-02',
        'valorCentavos': 5000,
        'saldoCentavos': 3000,
        'disponibleCentavos': 2000,
        'estado': 'abierto',
        'origen': 'excel',
        'descripcion': 'Saldo a favor del Excel · SALDO-A-FAVOR-1',
      },
    ],
  };
}

Uint8List libroCuentas(List<List<String>> filas, {String hoja = 'CUENTAS_POR_PAGAR'}) {
  final excel = Excel.createExcel();
  excel.rename('Sheet1', hoja);
  final s = excel[hoja];
  s.appendRow(columnasPlantillaCuentas.map(TextCellValue.new).toList());
  for (final row in filas) {
    s.appendRow(row.map(TextCellValue.new).toList());
  }
  return Uint8List.fromList(excel.encode()!);
}

Future<void> montar(
  WidgetTester tester,
  TesoreriaDato data, {
  double ancho = 1366,
  double alto = 900,
  double escala = 1,
  TargetPlatform platform = TargetPlatform.android,
  OperarTesoreriaPrueba? operar,
  Future<String> Function(TesoreriaDato)? generarPdfFirma,
}) async {
  tester.view.physicalSize = Size(ancho, alto);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: TesoreriaWorkspace(
        empresaId: 'A',
        data: data,
        onOperate: operar ?? (_, [d = const {}]) async => {},
        onReload: () async {},
        generarPdfFirma: generarPdfFirma,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

typedef OperarTesoreriaPrueba =
    Future<TesoreriaDato> Function(String accion, [TesoreriaDato datos]);

Future<void> abrirPestana(WidgetTester tester, String titulo) async {
  final tab = find.descendant(of: find.byType(TabBar), matching: find.text(titulo));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> abrirMaestro(WidgetTester tester, String clave) async {
  await abrirPestana(tester, 'Maestros');
  await tester.tap(find.byKey(ValueKey('maestro_$clave')));
  await tester.pumpAndSettle();
}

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

  group('reglas de Tesorería', () {
    test('pesos con el signo adelante y lectura de valores escritos', () {
      expect(copTesoreria(9648591000), r'$ 96.485.910');
      expect(copTesoreria(1250007), r'$ 12.500,07');
      expect(copTesoreria(-50000), r'-$ 500');
      expect(copTesoreria(0), r'$ 0');
      expect(centavosDesdeTexto('1.250.000'), 125000000);
      expect(centavosDesdeTexto(r'$ 1.250.000,5'), 125000050);
      expect(centavosDesdeTexto('2500'), 250000);
      expect(centavosDesdeTexto('abc'), isNull);
    });

    test('dígito de verificación: NIT calculado y cédula en 0', () {
      expect(digitoVerificacionNit('900123456'), '8');
      expect(digitoVerificacionNit('901368212'), '3');
      expect(digitoVerificacionNit('8909039388'), '6');
      expect(digitoTercero('CC', '1020304050'), '0');
      expect(digitoTercero('NIT', '900123456'), '8');
      expect(digitoVerificacionNit('90A'), '');
    });

    test('conceptos: E/S consecutivo, nombre en mayúscula sin espacios sobrantes', () {
      expect(siguienteCodigoConcepto('salida', ['S01', 'S07', 'E03', 'PROV']), 'S02');
      expect(siguienteCodigoConcepto('entrada', ['S01', 'E03']), 'E01');
      expect(siguienteCodigoConcepto('entrada', []), 'E01');
      expect(nombreConceptoNormalizado('  pago   de nómina '), 'PAGO DE NÓMINA');
    });

    test('estados siempre con mayúscula inicial', () {
      expect(estadoEtiqueta('aprobada_pago'), 'Aprobada para pago');
      expect(estadoEtiqueta('reservada'), 'En planilla');
      expect(estadoEtiqueta('pendiente'), 'Pendiente');
      expect(estadoEtiqueta('en_firma'), 'En firma');
      expect(mesLargo('2026-12'), 'Diciembre 2026');
      expect(fechaCorta('2026-12-05'), '05/12/2026');
      expect(periodoAnterior('2026-01'), '2025-12');
      expect(porcentajeTesoreria(1, 6), '16,7 %');
      expect(porcentajeTesoreria(5, 0, espacio: false), '0,0%');
    });

    test('edades de cartera como en la hoja de Tesorería', () {
      final hoy = DateTime(2026, 12, 16);
      expect(edadCartera('2026-12-20', hoy), 'CORRIENTE');
      expect(edadCartera('2026-12-16', hoy), 'CORRIENTE');
      expect(edadCartera('2026-12-15', hoy), '1-10 DÍAS');
      expect(edadCartera('2026-12-06', hoy), '1-10 DÍAS');
      expect(edadCartera('2026-12-05', hoy), '11-20 DÍAS');
      expect(edadCartera('2026-11-16', hoy), '21-30 DÍAS');
      expect(edadCartera('2026-10-17', hoy), '31-60 DÍAS');
      expect(edadCartera('2026-10-16', hoy), 'MÁS DE 60 DÍAS');
    });

    test('cartera agrupada de mayor a menor y sin facturas pagadas', () {
      final d = datos('tesoreria');
      final hoy = DateTime(2026, 12, 16);
      final cuentas = [
        ...filasTesoreria(d['cuentas']),
        {
          'id': 'f4',
          'nit': '800000001',
          'proveedorNombre': 'GRANDE',
          'vencimiento': '2026-12-01',
          'saldoCentavos': 900000,
          'estado': 'pendiente',
        },
      ];
      final porTercero = agruparCartera(
        cuentas,
        hoy: hoy,
        por: AgrupacionCartera.tercero,
        categoriasPorNit: {'900123456': ['ABARROTES', 'LIMPIEZA']},
      );
      expect(porTercero.map((f) => f.clave).first, 'GRANDE');
      expect(porTercero.map((f) => f.total), [900000, 12500, 2500]);
      final porCategoria = agruparCartera(
        cuentas,
        hoy: hoy,
        por: AgrupacionCartera.categoria,
        categoriasPorNit: {'900123456': ['ABARROTES', 'LIMPIEZA']},
      );
      expect(porCategoria.first.clave, 'SIN CATEGORÍA');
      expect(porCategoria.where((f) => f.clave != sinCategoriaCartera).map((f) => f.clave),
          unorderedEquals(['ABARROTES', 'LIMPIEZA']));
      expect(porCategoria.singleWhere((f) => f.clave == 'LIMPIEZA').total, 12500);
      final porEdad = agruparCartera(cuentas, hoy: hoy, por: AgrupacionCartera.edad);
      final totales = totalesPorEdad(porEdad);
      expect(totales['CORRIENTE'], 2500);
      expect(totales['11-20 DÍAS'], 900000);
      expect(totales['31-60 DÍAS'], 12500);
      expect(totales.values.fold<int>(0, (a, b) => a + b), 915000);
    });

    test('presupuesto: entrada registrada, firma de Gerencia y pago histórico', () {
      final d = datos('gerencia');
      final originales = filasTesoreria(d['borradores']);
      final aprobada = {
        ...originales.first,
        'id': 'b3',
        'fecha': '2026-11-28',
        'estado': 'en_firma',
        'estadoVisible': 'aprobada_pago',
        'fechaFirmaGerencia': '2026-12-12',
      };
      final enFirma = {
        ...originales.first,
        'id': 'b4',
        'estado': 'en_firma',
        'estadoVisible': 'en_firma',
      };
      final planillas = [...originales, enFirma, aprobada, {
        ...enFirma, 'id': 'b5', 'estadoVisible': 'rechazada',
      }];
      final entradas = [
        {'conceptoId': 'entrada', 'fecha': '2026-12-13', 'valorCentavos': 24000},
      ];
      ResumenPresupuesto resumen(List<TesoreriaDato> planillas, String corte) =>
          resumenPresupuestoMes(
            periodo: '2026-12',
            conceptos: conceptos,
            presupuesto: filasTesoreria(d['presupuesto']),
            planillas: planillas,
            entradas: entradas,
            corte: corte,
          );
      final r = resumen(planillas, '2026-12-16');
      expect(r.salidasPresupuesto, 2000000);
      expect(r.salidasEjecutado, 100000 + 9900 + 12500);
      expect(r.salidasReservado, 12500);
      expect(r.entradasPresupuesto, 3000000);
      expect(r.entradasEjecutado, 24000);
      expect(r.resultadoPresupuestado, 1000000);
      expect(r.resultadoEjecutado, 24000 - 122400);
      expect(r.salidas.single.falta, 2000000 - 122400 - 12500);
      final antes = resumen(planillas, '2026-12-10');
      expect(antes.salidasEjecutado, 100000);
      expect(antes.entradasEjecutado, 0);
      final pagada = {...aprobada, 'estadoVisible': 'pagada', 'fechaPago': '2027-01-02'};
      expect(resumen([...originales, enFirma, pagada], '2026-12-16').salidasEjecutado,
          r.salidasEjecutado);
      expect(
        periodosConDatos(filasTesoreria(d['presupuesto']), planillas, entradas),
        ['2026-12', '2026-11'],
      );
      expect(tesoreriaEditaPresupuesto('gerencia'), isFalse);
      expect(tesoreriaEditaPresupuesto('gerencia', gerenciaAutorizada: true), isTrue);
      expect(tesoreriaPreparaPagos('gerencia'), isFalse);
      expect(tesoreriaPreparaPagos('tesoreria'), isTrue);
    });
  });

  group('Excel de Tesorería', () {
    test('plantilla con DEUDOR y fechas, sin código de concepto', () {
      final hoja = Excel.decodeBytes(plantillaCuentasTesoreria('UT PRUEBA')).tables['CUENTAS_POR_PAGAR']!;
      final columnas = hoja.rows.first.map((c) => c!.value.toString()).toList();
      expect(columnas, columnasPlantillaCuentas);
      expect(columnas.any((c) => c.contains('CONCEPTO')), isFalse);
      expect(columnas, containsAll(['EMPRESA (DEUDOR)', 'FECHA FACTURA', 'FECHA VENCIMIENTO', 'VALOR FACTURA']));
    });

    test('carga solo la empresa activa, saldo por defecto y fechas DD/MM/AAAA', () {
      final r = leerCuentasTesoreria(
        libroCuentas([
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'F1', '01/12/2026', '15/12/2026', '1.500.000', '', 'CC1'],
          ['OTRA', '001234567', 'Tercero Uno', 'F2', '01/12/2026', '15/12/2026', '50', '50', ''],
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'F1', '01/12/2026', '15/12/2026', '50', '50', ''],
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'F3', '01/12/2026', '30/02/2026', '50', '50', ''],
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'F4', '', '2026-12-20', '200', '0', ''],
        ]),
        nombresEmpresa: {'UT Prueba'},
      );
      expect(r.filas.length, 1);
      final f = r.filas.single;
      expect(f['saldoCentavos'], 150000000);
      expect(f['valorFacturaCentavos'], 150000000);
      expect(f['fechaFactura'], '2026-12-01');
      expect(f['vencimiento'], '2026-12-15');
      expect(f['tercero'], 'Tercero Uno');
      expect(f['nit'], '001234567');
      expect(f.containsKey('conceptoId'), isFalse);
      expect(r.incidencias.length, 4);
    });

    test('informe de terceros con las columnas pedidas', () {
      final libro = Excel.decodeBytes(
        informeTercerosTesoreria([tercero('900123456', 'UNO')]),
      );
      final hoja = libro.tables['TERCEROS']!;
      expect(
        hoja.rows.first.take(6).map((c) => c!.value.toString()),
        ['NIT', 'RAZÓN SOCIAL', 'CORREO PAGOS', 'BANCO', 'TIPO CUENTA', 'No CUENTA'],
      );
      expect(hoja.rows[1][0]!.value.toString(), '900123456');
      expect(hoja.rows[1][3]!.value.toString(), '0007 · BANCOLOMBIA');
      expect(hoja.rows[1][4]!.value.toString(), 'Ahorros');
    });

    test('informe por edades con hojas por edad, categoría, tercero y detalle', () {
      final d = datos('tesoreria');
      final libro = Excel.decodeBytes(
        informeCarteraTesoreria(
          filasTesoreria(d['cuentas']),
          hoy: DateTime(2026, 12, 16),
          categoriasPorNit: const {},
        ),
      );
      expect(libro.tables.keys, containsAll(['POR EDAD', 'POR CATEGORIA', 'POR CENTRO DE COSTO', 'POR TERCERO', 'DETALLE']));
      // La factura pagada no aparece en el detalle.
      expect(libro.tables['DETALLE']!.rows.length, 3);
      final detalle = libro.tables['DETALLE']!.rows[1];
      expect(detalle[1]!.value, isA<TextCellValue>());
      expect(detalle[9]!.value, anyOf(isA<DoubleCellValue>(), isA<IntCellValue>()));
      expect(detalle[10]!.value, anyOf(isA<DoubleCellValue>(), isA<IntCellValue>()));
      expect(num.parse(detalle[10]!.value.toString()), 25);
      expect(libro.tables['POR EDAD']!.rows[1][1]!.value, anyOf(isA<DoubleCellValue>(), isA<IntCellValue>()));
    });

    test('detalle presupuestal separa firmas y concilia ingresos y egresos exportados', () {
      final d = datos('tesoreria');
      final entradas = <TesoreriaDato>[
        {'conceptoId': 'entrada', 'fecha': '2026-12-12', 'numeroRecibo': 'RC-01', 'valorCentavos': 12345},
        {'conceptoId': 'entrada', 'fecha': '2026-12-17', 'valorCentavos': 999},
      ];
      final planillas = [
        ...filasTesoreria(d['borradores']),
        {'id': 'firma', 'fecha': '2026-12-14', 'estado': 'en_firma', 'lineas': [
          {'conceptoId': 'salida', 'valorCentavos': 5000},
        ]},
      ];
      final movimientos = movimientosPresupuesto(periodos: ['2026-12'], conceptos: conceptos,
        presupuesto: filasTesoreria(d['presupuesto']), entradas: entradas,
        planillas: planillas, corte: '2026-12-16');
      expect(movimientos.where((m) => m.tipo == 'entrada').single.referencia, 'RC-01');
      expect(movimientos.where((m) => m.reservado).single.valorCentavos, 5000);
      expect(movimientos.where((m) => m.tipo == 'salida' && !m.reservado)
        .fold<int>(0, (s, m) => s + m.valorCentavos), 109900);
      final resumen = resumenPresupuestoMes(periodo: '2026-12', conceptos: conceptos,
        presupuesto: filasTesoreria(d['presupuesto']), entradas: entradas, planillas: planillas,
        corte: '2026-12-16');
      final libro = Excel.decodeBytes(informePresupuestoTesoreria(
        resumen: resumen, movimientos: movimientos, periodos: ['2026-12']));
      expect(libro.tables.keys, containsAll(['RESUMEN', 'INGRESOS', 'EGRESOS', 'EN FIRMA']));
      expect(libro.tables['INGRESOS']!.rows[1].any((c) => c?.value.toString() == 'RC-01'), isTrue);
      expect(libro.tables['EGRESOS']!.rows.length, 3);
      expect(libro.tables['EN FIRMA']!.rows.length, 2);
    });
  });

  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    for (final escala in [1.0, 2.0]) {
      testWidgets(
        'todas las pestañas sin desbordes a $ancho y texto $escala en Web/Android/iOS',
        (tester) async {
          for (final platform in [TargetPlatform.windows, TargetPlatform.android, TargetPlatform.iOS]) {
            await montar(
              tester,
              datos('desarrollador'),
              ancho: ancho,
              // Alto amplio: la lista construye todo su contenido y el
              // barrido alcanza gráficos y tablas del final.
              alto: 4000,
              escala: escala,
              platform: platform,
            );
            expect(find.text('UNIÓN TEMPORAL DE PRUEBA'), findsOneWidget);
            for (final pestana in [
              'Maestros',
              'Presupuesto',
              'Recibos de caja',
              'Cuentas por pagar',
              'Planillas',
              'Resumen',
            ]) {
              final tab = find.descendant(of: find.byType(TabBar), matching: find.text(pestana));
              await tester.ensureVisible(tab);
              await tester.pumpAndSettle();
              await tester.tap(tab);
              await tester.pumpAndSettle();
              if (pestana == 'Maestros') {
                await tester.tap(find.byKey(const ValueKey('maestro_conceptos')));
                await tester.pumpAndSettle();
                await tester.tap(find.byKey(const ValueKey('maestro_bancos')));
                await tester.pumpAndSettle();
              }
              if (pestana == 'Cuentas por pagar') {
                await tester.tap(find.text('Por edades'));
                await tester.pumpAndSettle();
                await tester.tap(find.text('Por centro de costo'));
                await tester.pumpAndSettle();
              }
              final error = tester.takeException();

              expect(
                error,
                isNull,
                reason: '$platform $pestana ${error is FlutterError ? error.toStringDeep() : ''}',
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
          }
        },
      );
    }
  }

  for (final cantidad in [2, 25]) {
    testWidgets('tablas ocupan el ancho también al paginar $cantidad registros', (tester) async {
      final d = datos('tesoreria');
      d['terceros'] = [for (var i = 0; i < cantidad; i++) tercero('90012345$i', 'PROVEEDOR $i')];
      await montar(tester, d, ancho: 1920);
      await abrirMaestro(tester, 'terceros');
      final tabla = find.byType(DataTable).last;
      expect(tester.getSize(tabla).width, greaterThanOrEqualTo(1868));
      if (cantidad > 20) {
        expect(find.byTooltip('Página siguiente').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Página siguiente'));
        await tester.pumpAndSettle();
        expect(tester.getSize(tabla).width, greaterThanOrEqualTo(1868));
        expect(find.text('PROVEEDOR 24'), findsOneWidget);
      }
      final cuentas = find.descendant(of: find.byType(TabBar), matching: find.text('Cuentas por pagar'));
      await tester.ensureVisible(cuentas);
      await tester.tap(cuentas);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(DataTable).last).width, greaterThanOrEqualTo(1868));
      expect(tester.takeException(), isNull);
    });
  }

  // Lo que el servidor entrega a un socio (`proyectarSocio`), con 22 egresos.
  TesoreriaDato datosSocio() => {
    'nivel': 'socio',
    'empresaNombre': 'Unión Temporal de Prueba',
    'hoy': '2026-12-16',
    'config': <String, dynamic>{},
    'conceptos': [
      conceptos[1],
      for (var i = 1; i <= 22; i++)
        {
          'id': 's$i',
          'codigo': 'S${'$i'.padLeft(2, '0')}',
          'nombre': i == 7 ? 'SERVICIOS PÚBLICOS Y ARRENDAMIENTOS DE SEDES' : 'RUBRO $i',
          'tipo': 'salida',
        },
    ],
    'presupuesto': [
      {'conceptoId': 'entrada', 'periodo': '2026-12', 'valorCentavos': 9000000000000},
      for (var i = 1; i <= 17; i++)
        {
          'conceptoId': 's$i',
          'periodo': '2026-12',
          'valorCentavos': 125000000000 * i,
          'ejecutadoCentavos': 61000000000 * i,
        },
    ],
    'entradas': [
      {'conceptoId': 'entrada', 'fecha': '2026-12-10', 'valorCentavos': 6100000000000},
    ],
    'cuentas': [
      {'estado': 'pendiente', 'saldoCentavos': 2500, 'vencimiento': '2026-12-20'},
    ],
    'borradores': <TesoreriaDato>[],
  };

  for (final (ancho, escala) in [
    for (final a in [390.0, 768.0, 1024.0, 1366.0])
      for (final e in [1.0, 2.0]) (a, e),
  ]) {
    testWidgets('socio ve solo Resumen con todos los rubros $ancho x$escala', (tester) async {
      await montar(tester, datosSocio(), ancho: ancho, alto: 9000, escala: escala);
      expect(tester.takeException(), isNull);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Ver detalle'), findsNothing);
      expect(find.text('Ver presupuesto'), findsNothing);
      expect(find.text('Resumen PDF'), findsOneWidget);
      expect(find.text('Terceros con mayor saldo'), findsNothing);
      expect(find.text('22 rubros'), findsOneWidget);
      // Los últimos no tienen valores y también se ven.
      final tablas = find.byType(DetalleResumenPresupuesto);
      for (var i = 1; i <= 22; i++) {
        expect(
          find.descendant(of: tablas, matching: find.textContaining('S${'$i'.padLeft(2, '0')} · ')),
          findsOneWidget,
        );
      }
      expect(find.byTooltip('Página siguiente'), findsNothing);
    });
  }

  testWidgets('Tesorería abre Resumen con porcentajes y fecha; Terceros conserva su filtro', (tester) async {
    final d = datos('tesoreria');
    d['cuentasActualizadasEn'] = '2026-12-18T02:15:00Z';
    (d['terceros'] as List).add({
      ...tercero('800111222', 'SIN BANCO'),
      'conDatosPago': false,
      'bancoCodigo': '',
    });
    await montar(tester, d);
    expect(find.text('Entradas del mes'), findsOneWidget);
    expect(find.text('Egresos ejecutados'), findsOneWidget);
    expect(find.textContaining('% ejecutado'), findsNWidgets(2));
    expect(find.text('17/12/2026 · 21:15 (Colombia)'), findsOneWidget);
    await abrirPestana(tester, 'Cuentas por pagar');
    expect(find.text('Cargar desde Excel'), findsOneWidget);
    expect(find.text('17/12/2026 · 21:15 (Colombia)'), findsOneWidget);
    await abrirMaestro(tester, 'terceros');
    expect(find.text('PROVEEDOR LOCAL'), findsOneWidget);
    expect(find.text('SIN BANCO'), findsNothing);
    await tester.tap(find.textContaining('Por completar'));
    await tester.pumpAndSettle();
    expect(find.text('PROVEEDOR LOCAL'), findsOneWidget);
    expect(find.text('PROVEEDOR EXTENSO DE PRUEBA S.A.S.'), findsNothing);
    await tester.tap(find.textContaining('Todos'));
    await tester.pumpAndSettle();
    expect(find.text('SIN BANCO'), findsOneWidget);
  });

  testWidgets('cartera filtra por edades, ordena saldos y mantiene la paginación visible', (tester) async {
    final d = datos('tesoreria');
    final base = (d['cuentas'] as List<TesoreriaDato>)[1];
    d['cuentas'] = [
      for (var i = 0; i < 21; i++) {
        ...base, 'id': 'fv$i', 'factura': 'VENCIDA-$i', 'vencimiento': '2026-12-12',
        'saldoCentavos': (i + 1) * 100 + 25,
      },
      {...base, 'id': 'fc', 'factura': 'CORRIENTE-1', 'vencimiento': '2026-12-20', 'saldoCentavos': 50050},
      {...base, 'id': 'fa', 'factura': 'MORA-45', 'vencimiento': '2026-11-01', 'saldoCentavos': 100},
    ];
    await montar(tester, d, ancho: 1366, alto: 768, platform: TargetPlatform.windows);
    await abrirPestana(tester, 'Cuentas por pagar');
    final pagina = find.byTooltip('Página siguiente');
    final centro = tester.getCenter(pagina);
    expect(pagina.hitTestable(), findsOneWidget);
    expect(find.text(r'$ 738'), findsOneWidget);
    await tester.tap(find.text('Todas las edades'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1-10 DÍAS').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('31-60 DÍAS').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar edades'));
    await tester.pumpAndSettle();
    expect(find.text('CORRIENTE-1'), findsNothing);
    expect(find.text('1-20 de 22 facturas'), findsOneWidget);
    final saldo = find.text('Saldo').hitTestable();
    await tester.tap(saldo);
    await tester.pumpAndSettle();
    expect(find.text('VENCIDA-20'), findsNothing);
    await tester.tap(saldo);
    await tester.pumpAndSettle();
    expect(find.text('VENCIDA-20'), findsOneWidget);
    await tester.drag(find.text('VENCIDA-20').hitTestable(), const Offset(0, -490));
    await tester.pumpAndSettle();
    expect(saldo, findsOneWidget);
    expect(tester.getCenter(pagina), centro);
    await tester.tap(pagina);
    await tester.pumpAndSettle();
    expect(find.text('VENCIDA-0'), findsOneWidget);
    expect(find.text('21-22 de 22 facturas'), findsOneWidget);
    await tester.tap(find.text('Por edades').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Total por pagar'), findsOneWidget);
    expect(find.text(r'$ 237'), findsWidgets);
    final grupo = find.text('Seleccionar cartera pendiente (22 facturas)');
    await tester.ensureVisible(grupo);
    await tester.tap(grupo.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text(r'22 facturas · $ 237').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('los reportes de cartera y anticipos generan PDF con sus filas, tramos y totales', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final corte = DateTime(2026, 12, 18);
    final facturas = List.generate(65, (i) => <String, dynamic>{
      'proveedorNombre': 'PROVEEDOR DE PRUEBA CON RAZÓN SOCIAL EXTENSA $i',
      'nit': '900123456', 'factura': 'DOC-$i', 'estado': 'pendiente',
      'vencimiento': i.isEven ? '2026-10-25' : '2026-12-13',
      'saldoCentavos': 236825, 'valorFacturaCentavos': 735125,
    });
    final anticipos = [
      {'terceroNombre': 'ANTICIPO TREINTA Y UNO', 'nit': '101234567', 'fecha': '2026-11-17',
        'valorCentavos': 500000, 'saldoCentavos': 330000, 'disponibleCentavos': 230500},
      {'terceroNombre': 'ANTICIPO SIN FECHA', 'nit': '111234567', 'saldoCentavos': 123500},
    ];
    final cartera = await informeCarteraPdf(
      empresa: 'Empresa de prueba', corte: corte, facturas: facturas,
      filtros: ['Edades: 1-10 y 31-60 días'], agrupacion: AgrupacionCartera.edad,
      grupos: agruparCartera(facturas, hoy: corte, por: AgrupacionCartera.edad),
    );
    final anticiposPdf = await informeAnticiposPdf(
      empresa: 'Empresa de prueba', corte: corte, anticipos: anticipos,
      filtros: ['Con saldo', '31-60 días y sin fecha'],
    );
    expect(diasAnticipo(anticipos.first, corte), 31);
    expect(edadAnticipo(anticipos.first, corte), '31-60 DÍAS');
    expect(edadAnticipo(anticipos.last, corte), 'SIN FECHA');
    for (final pdf in [cartera, anticiposPdf]) {
      expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
      expect(pdf.length, greaterThan(1000));
    }
    if (Platform.environment['TESORERIA_PDF_PRUEBA'] case final String salida) {
      await File('$salida/cartera.pdf').writeAsBytes(cartera);
      await File('$salida/anticipos.pdf').writeAsBytes(anticiposPdf);
    }
  });

  test('campos numéricos: pesos y porcentajes admitidos', () {
    for (final v in ['', '1', '1.250.000', '1250000,5', '0,01']) {
      expect(pesosEscribibles(v), isTrue, reason: v);
    }
    for (final v in ['a', '&&', '-5', ',5', '1,234', '1,2,3', '1 000']) {
      expect(pesosEscribibles(v), isFalse, reason: v);
    }
    expect(porcentajeEscribible('0,966'), isTrue);
    expect(porcentajeEscribible('12.5'), isTrue);
    expect(porcentajeEscribible('1.234,5'), isFalse);
  });

  test('texto de uno o varios meses', () {
    expect(periodosTexto(['2026-12']), 'Diciembre 2026');
    expect(periodosTexto(['2026-03', '2026-01', '2026-02']), 'Enero – Marzo 2026');
    expect(periodosTexto(['2025-12', '2026-01']), 'Diciembre 2025 – Enero 2026');
    expect(periodosTexto(['2026-01', '2026-03', '2026-06']), 'Ene, Mar y Jun 2026');
    expect(periodosTexto(['2025-01', '2026-03']), '2 meses');
    expect(
      periodosTexto([for (var m = 1; m <= 12; m++) '2026-${'$m'.padLeft(2, '0')}']),
      'Año 2026',
    );
  });

  test('distribución de erogaciones: orden, OTROS y color estable', () {
    List<FilaPresupuesto> filas(int n) => [
      for (var i = 0; i < n; i++)
        FilaPresupuesto({'id': '$i', 'codigo': 'S${'$i'.padLeft(2, '0')}', 'nombre': 'C$i', 'tipo': 'salida'})
          ..presupuesto = (i + 1) * 100
          ..ejecutadoManual = i == 0 ? 900 : 0,
    ];
    final cuatro = distribucionEgresos(filas(4), (f) => f.presupuesto);
    expect(cuatro.map((p) => p.nombre), ['C3', 'C2', 'C1', 'C0']);
    expect(cuatro.last.color, 0);
    expect(distribucionEgresos(filas(4), (f) => f.ejecutado).single.color, 0);
    final diez = distribucionEgresos(filas(10), (f) => f.presupuesto);
    expect(diez, hasLength(8));
    expect(diez.last, (nombre: 'OTROS', valor: 600, color: null));
    expect(diez.fold<int>(0, (s, p) => s + p.valor), 5500);
  });

  test('cartera por centro de costo une nombres iguales y marca los vacíos', () {
    TesoreriaDato f(String centro, int saldo) => {
      'nit': '1', 'estado': 'pendiente', 'vencimiento': '2026-12-01',
      'saldoCentavos': saldo, 'centroCosto': centro,
    };
    final filas = agruparCartera(
      [f('Cómbita', 100), f('CÓMBITA', 50), f('', 20)],
      hoy: DateTime(2026, 12, 16),
      por: AgrupacionCartera.centro,
    );
    expect(filas.map((x) => (x.clave, x.total)), [('CÓMBITA', 150), (sinCentroCartera, 20)]);
  });

  testWidgets('presupuesto suma varios meses, sin edición, y muestra la caja neta', (tester) async {
    await montar(tester, datos('desarrollador'), alto: 3000);
    await abrirPestana(tester, 'Presupuesto');
    expect(find.text('Caja neta ejecutada'), findsOneWidget);
    // Entradas 0 − (ajuste 1.000 + planilla pagada 99).
    expect(find.text(r'-$ 1.099'), findsWidgets);
    expect(find.textContaining('éficit'), findsNothing);
    expect(find.textContaining('uperávit'), findsNothing);
    expect(find.byType(BorrarTesoreria), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Diciembre 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Varios meses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NOV'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar 2 meses'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Noviembre – Diciembre 2026'), findsOneWidget);
    // 20.000 de diciembre y 15.000 de noviembre.
    expect(
      find.descendant(of: find.byType(CeldaMonedaTesoreria), matching: find.text(r'$ 35.000')),
      findsWidgets,
    );
    expect(
      tester.widgetList<CeldaMonedaTesoreria>(find.byType(CeldaMonedaTesoreria)).any((c) => c.editable),
      isFalse,
    );
    expect(find.byType(BorrarTesoreria), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('presupuesto compacto: todas las filas comparten columnas', (tester) async {
    for (final ancho in [390.0, 768.0]) {
      await montar(tester, datos('tesoreria'), ancho: ancho, alto: 4000);
      await abrirPestana(tester, 'Presupuesto');
      for (final etiqueta in ['Ejecutado', 'Falta', 'En planillas']) {
        final x = tester
            .widgetList<Text>(find.text(etiqueta))
            .where((t) => t.style == Theme.of(tester.element(find.byType(PresupuestoTab))).textTheme.labelSmall)
            .length;
        expect(x, 4, reason: etiqueta);
      }
      final posiciones = {
        for (final e in find.text('Falta').evaluate())
          (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
      };
      expect(posiciones, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('volver recorre las pestañas antes de salir del módulo', (tester) async {
    for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
      await montar(tester, datos('tesoreria'), platform: platform);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(
        builder: (_) => TesoreriaWorkspace(
          empresaId: 'A',
          data: datos('tesoreria'),
          onOperate: (_, [d = const {}]) async => {},
          onReload: () async {},
        ),
      ));
      await tester.pumpAndSettle();
      final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
      final inicial = tabs.index;
      await abrirPestana(tester, 'Presupuesto');
      await abrirPestana(tester, 'Cuentas por pagar');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tabs.index, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tabs.index, inicial);
      expect(nav.canPop(), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(nav.canPop(), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('la flecha del encabezado sale del módulo y el resumen abre su maestro', (tester) async {
    await montar(tester, datos('tesoreria'), alto: 3000);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
      builder: (_) => TesoreriaWorkspace(
        empresaId: 'A',
        data: datos('tesoreria'),
        onOperate: (_, [d = const {}]) async => {},
        onReload: () async {},
      ),
    ));
    await tester.pumpAndSettle();
    await abrirMaestro(tester, 'conceptos');
    await abrirPestana(tester, 'Resumen');
    await tester.tap(find.textContaining('por completar'));
    await tester.pumpAndSettle();
    expect(find.text('PROVEEDOR LOCAL'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(nav.canPop(), isFalse);
  });

  for (final ancho in [390.0, 1366.0]) {
    testWidgets('centro de costo: filtro y asignación a $ancho', (tester) async {
      final llamadas = <(String, TesoreriaDato)>[];
      final d = datos('tesoreria');
      d['centros'] = [
        {'id': 'A_1', 'codigo': '10', 'nombre': 'Cómbita', 'activo': true},
        {'id': 'A_2', 'codigo': '20', 'nombre': 'Cerrado', 'activo': false},
      ];
      final base = (d['cuentas'] as List<TesoreriaDato>)[1];
      d['cuentas'] = [
        {...base, 'centroCosto': 'Cómbita', 'centroCostoId': 'A_1'},
        {...base, 'id': 'f9', 'factura': 'FAC-009'},
      ];
      await montar(
        tester, d, ancho: ancho, alto: 1600,
        operar: (a, [x = const {}]) async {
          llamadas.add((a, x));
          return {};
        },
      );
      await abrirPestana(tester, 'Cuentas por pagar');
      expect(find.textContaining('FAC-002'), findsOneWidget);
      await tester.tap(find.text('Todos los centros').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text(sinCentroCartera).hitTestable().last);
      await tester.pumpAndSettle();
      expect(find.textContaining('FAC-002'), findsNothing);
      expect(find.textContaining('FAC-009'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Centro de costo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sin centro de costo').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('20 · Cerrado'), findsNothing);
      await tester.tap(find.text('10 · Cómbita').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pumpAndSettle();
      expect(llamadas.single.$1, 'asignarCentroCosto');
      expect(llamadas.single.$2, {'ids': ['f9'], 'centroCostoId': 'A_1'});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Firmas confirma el pago y el correo se envía con una acción aparte', (tester) async {
    var pagada = false;
    var recargas = 0;
    final operaciones = <(String, TesoreriaDato)>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      const Expanded(child: SizedBox()),
      SizedBox(height: 345, width: double.infinity, child: AvisosFirmaTesoreria(
        empresaId: 'A', firmaId: 'firma1', abiertoInicialmente: true,
        onPagoConfirmado: () async => recargas++,
        operar: (a, [d = const {}]) async {
          operaciones.add((a, d));
          if (a == 'confirmarPago') {
            pagada = true;
            return {'id': 'b1'};
          }
          if (a == 'enviarAvisosPago') return {'enviados': 1, 'fallidos': 0, 'omitidos': 0};
          return {'numero': 2, 'hoy': '2026-12-18', 'solicitud': {'id': 'b1'},
            'estadoVisible': pagada ? 'pagada' : 'aprobada_pago',
            'fechaPago': pagada ? '2026-12-18' : '',
            'puedeConfirmarPago': !pagada, 'puedeEnviar': true, 'correoConfigurado': true,
            'correos': {'12345': 'pagos@example.com'}, 'lineas': [
              {'nit': '12345', 'terceroNombre': 'Proveedor de prueba', 'factura': 'X1', 'valorCentavos': 5000},
            ],
          };
        },
      )),
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar pago'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.ancestor(of: find.widgetWithText(FilledButton, 'Confirmar pago'),
      matching: find.byType(PointerInterceptor)), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar pago').hitTestable());
    await tester.pumpAndSettle();
    expect(operaciones.singleWhere((o) => o.$1 == 'confirmarPago').$2,
        {'id': 'b1', 'fechaPago': '2026-12-18'});
    expect(operaciones.where((o) => o.$1 == 'enviarAvisosPago'), isEmpty);
    expect(recargas, 1);
    expect(find.textContaining('Pago confirmado · 18/12/2026'), findsOneWidget);
    await tester.tap(find.text('Seleccionar avisos pendientes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar correo (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar correo').hitTestable());
    await tester.pumpAndSettle();
    expect(operaciones.singleWhere((o) => o.$1 == 'enviarAvisosPago').$2['estadoEsperado'], 'pagada');
    expect(tester.takeException(), isNull);
  });

  testWidgets('el encabezado de pagos queda fijo con texto ampliado y sin permiso de operar', (tester) async {
    tester.view.physicalSize = const Size(390, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context)
        .copyWith(textScaler: const TextScaler.linear(2)), child: child!),
      home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: SizedBox(
        height: 240, width: double.infinity,
        child: AvisosFirmaTesoreria(empresaId: 'A', firmaId: 'solo-lectura',
          operar: (_, [d = const {}]) async => {
            'estadoVisible': 'aprobada_pago', 'puedeEnviar': false, 'puedeConfirmarPago': false,
            'lineas': [for (var i = 0; i < 12; i++)
              {'nit': '$i', 'terceroNombre': 'Proveedor $i', 'valorCentavos': 75000}],
          },
        ),
      ))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mostrar verificación de pagos'));
    await tester.pumpAndSettle();
    final titulo = find.text('Verificación de pagos');
    final posicion = tester.getTopLeft(titulo);
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(titulo), posicion);
    expect(find.text('Confirmar pago'), findsNothing);
    expect(find.textContaining('Enviar correo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('presupuesto se edita en la celda con revisión', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    await montar(
      tester,
      datos('gerencia'),
      operar: (a, [d = const {}]) async {
        llamadas.add((a, d));
        return {'revision': 2};
      },
    );
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Presupuesto')));
    await tester.pumpAndSettle();
    // Presupuesto de la salida S01: $ 20.000.
    final celda = find
        .descendant(
          of: find.byType(CeldaMonedaTesoreria),
          matching: find.text(r'$ 20.000'),
        )
        .first;
    await tester.ensureVisible(celda);
    await tester.pumpAndSettle();
    await tester.tap(celda);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '250.000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(llamadas.single.$1, 'guardarPresupuesto');
    expect(llamadas.single.$2['valorCentavos'], 25000000);
    expect(llamadas.single.$2['revision'], 1);
    expect(llamadas.single.$2['periodo'], '2026-12');
    expect(find.text(r'$ 250.000'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('concepto nuevo: tipo primero, código sugerido y nombre en mayúscula', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    await montar(
      tester,
      datos('desarrollador'),
      ancho: 390,
      alto: 844,
      operar: (a, [d = const {}]) async {
        llamadas.add((a, d));
        return {'id': 'x', 'codigo': 'S02'};
      },
    );
    await abrirMaestro(tester, 'conceptos');
    await tester.tap(find.widgetWithText(FilledButton, 'Salida'));
    await tester.pumpAndSettle();
    expect(find.text('S02'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'pago  de nómina');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(llamadas.first.$1, 'guardarConcepto');
    expect(llamadas.first.$2['tipo'], 'salida');
    expect(llamadas.first.$2['nombre'], 'PAGO DE NÓMINA');
    expect(llamadas.first.$2.containsKey('codigo'), isFalse);
  });

  testWidgets('planilla desplegable muestra terceros y avisos solo cuando aplica', (tester) async {
    await montar(tester, datos('tesoreria'));
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Planillas')));
    await tester.pumpAndSettle();
    expect(find.textContaining('N.º 2 · SEMANA 50'), findsOneWidget);
    await tester.tap(find.textContaining('N.º 2 · SEMANA 50'));
    await tester.pumpAndSettle();
    expect(find.text('PROVEEDOR EXTENSO'), findsOneWidget);
    expect(find.text('Agregar líneas'), findsOneWidget);
    expect(find.text('Enviar avisos de pago'), findsNothing);
    await tester.tap(find.textContaining('Pagadas'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('N.º 1 · SEMANA 49'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar avisos de pago'), findsOneWidget);
    expect(find.text('Anular'), findsNothing);
  });

  testWidgets('Planillas abre aprobadas al recibir la firma de Gerencia', (tester) async {
    final datosPrevios = datos('tesoreria');
    final planillas = filasTesoreria(datosPrevios['borradores']);
    datosPrevios['borradores'] = [
      {...planillas.first, 'estado': 'en_firma', 'estadoVisible': 'en_firma'},
      planillas.last,
    ];
    await montar(tester, datosPrevios);
    final tab = find.descendant(of: find.byType(TabBar), matching: find.text('Planillas'));
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await montar(tester, {
      ...datosPrevios,
      'borradores': [
        {...planillas.first, 'estado': 'en_firma', 'estadoVisible': 'aprobada_pago'},
        planillas.last,
      ],
    });
    expect(find.textContaining('N.º 2 · SEMANA 50'), findsOneWidget);
    await tester.tap(find.textContaining('N.º 2 · SEMANA 50'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar pago'), findsOneWidget);
    expect(find.text('Enviar avisos para pago'), findsOneWidget);
  });

  testWidgets('Planillas prepara un borrador histórico antes de crear el PDF', (tester) async {
    final d = datos('tesoreria');
    final inicial = filasTesoreria(d['borradores']).first;
    final historico = {...inicial}..remove('numero');
    d['borradores'] = [historico];
    final llamadas = <String>[];
    TesoreriaDato? enviado;
    var datosCompletos = false;
    await montar(
      tester,
      d,
      operar: (accion, [datos = const {}]) async {
        llamadas.add(accion);
        if (accion == 'prepararFirma') {
          if (!datosCompletos) throw StateError('Completa los datos de pago.');
          return {
            'planilla': {...historico, 'numero': 7},
            'terceros': d['terceros'],
          };
        }
        expect(datos['planillaFirmaId'], 'pdf-prueba');
        return {};
      },
      generarPdfFirma: (p) async {
        enviado = p;
        return 'pdf-prueba';
      },
    );
    final tab = find.descendant(of: find.byType(TabBar), matching: find.text('Planillas'));
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin número · SEMANA 50'));
    await tester.pumpAndSettle();
    Future<void> generar() async {
      await tester.tap(find.text('Generar PDF para firma'));
      await tester.pumpAndSettle();
      expect(find.text('Generar y enviar'), findsNothing);
    }
    await generar();
    expect(llamadas, ['prepararFirma']);
    expect(enviado, isNull);
    expect(find.textContaining('Completa los datos de pago'), findsOneWidget);
    datosCompletos = true;
    await generar();
    expect(llamadas, ['prepararFirma', 'prepararFirma', 'vincularFirma']);
    expect(enviado?['numero'], 7);
    expect(enviado?['tercerosFirma'], d['terceros']);
  });

  testWidgets('Recibo de caja registra concepto, valor y observación del ingreso', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    await montar(tester, datos('tesoreria'), ancho: 390, alto: 844, operar: (a, [d = const {}]) async {
      llamadas.add((a, d));
      return {'id': 'entrada-1'};
    });
    final tab = find.descendant(of: find.byType(TabBar), matching: find.text('Recibos de caja'));
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('E01 ·').last);
    await tester.pumpAndSettle();
    expect(find.text('Recibo de caja'), findsOneWidget);
    final valor = find.widgetWithText(TextFormField, 'Valor recibido');
    await tester.enterText(valor, '&&&&fffff');
    expect(tester.widget<TextFormField>(valor).controller!.text, isEmpty);
    await tester.enterText(valor, r'$ 1.234,56');
    expect(tester.widget<TextFormField>(valor).controller!.text, '1.234,56');
    await tester.enterText(valor, '1.234,56a');
    expect(tester.widget<TextFormField>(valor).controller!.text, '1.234,56');
    await tester.enterText(find.widgetWithText(TextField, 'Observación (opcional)'), 'Consignación de cliente');
    await tester.enterText(find.widgetWithText(TextField, 'Número de recibo'), 'RC-008');
    await tester.ensureVisible(find.text('Registrar recibo'));
    await tester.tap(find.text('Registrar recibo'));
    await tester.pumpAndSettle();
    expect(llamadas.single.$1, 'registrarEntrada');
    expect(llamadas.single.$2['conceptoId'], 'entrada');
    expect(llamadas.single.$2['valorCentavos'], 123456);
    expect(llamadas.single.$2['observacion'], 'Consignación de cliente');
    expect(llamadas.single.$2['numeroRecibo'], 'RC-008');
    await tester.drag(find.byType(ListView).last, const Offset(0, 1200));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Nuevo'));
    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Número de recibo')).controller!.text, isEmpty);
    expect(llamadas.length, 1);
  });

  for (final ancho in [390.0, 1366.0]) {
    testWidgets('banco emisor se registra con cuenta y ceros iniciales a $ancho', (tester) async {
      final llamadas = <(String, TesoreriaDato)>[];
      await montar(tester, datos('tesoreria'), ancho: ancho, alto: 844, escala: 2,
        operar: (a, [d = const {}]) async { llamadas.add((a, d)); return {'id': 'banco-1'}; });
      await abrirMaestro(tester, 'bancos');
      await tester.tap(find.text('Nuevo banco'));
      await tester.pumpAndSettle();
      for (final (campo, valor) in const [
        ('Código interno', 'PAGOS-01'), ('Código Superfinanciera', '0007'),
        ('Nombre del banco', 'Banco de prueba'), ('Nombre interno de la cuenta', 'Pagos proveedores'),
        ('Número de cuenta', '00123456789'),
      ]) {
        final finder = find.widgetWithText(TextFormField, campo);
        await tester.ensureVisible(finder);
        await tester.enterText(finder, valor);
      }
      await tester.tap(find.text('Guardar banco'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(llamadas.single.$1, 'guardarBanco');
      expect(llamadas.single.$2['numeroCuenta'], '00123456789');
      expect(llamadas.single.$2['codigoSuperfinanciera'], '0007');
    });
  }

  testWidgets('Revisar facturas permite corregir un importe con observación antes de guardar', (tester) async {
    await montar(tester, datos('tesoreria'), ancho: 390, alto: 844);
    final r = leerCuentasTesoreria(
      libroCuentas([
        ['UT PRUEBA', '900123456', 'UNO', 'F-1', '', '2026-12-20', 'concepto', '300', ''],
        ['UT PRUEBA', '900123456', 'UNO', 'FAC-001', '', '2026-12-20', '200', '200', ''],
      ]),
      nombresEmpresa: {'UT PRUEBA'},
    );
    final ctx = tester.element(find.byType(TesoreriaWorkspace));
    final revision = revisarFacturasTesoreria(
      ctx,
      r,
      cuentas: filasTesoreria(datos('tesoreria')['cuentas']),
      terceros: filasTesoreria(datos('tesoreria')['terceros']),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('0 facturas listas'), findsOneWidget);
    expect(find.textContaining('Valor registrado'), findsOneWidget);
    await tester.tap(find.byTooltip('Corregir valor y registrar observación'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor de la factura (COP)'), '400');
    await tester.enterText(find.widgetWithText(TextFormField, 'Saldo por pagar (COP)'), '300');
    await tester.enterText(find.widgetWithText(TextFormField, 'Observación del cambio'), 'Valor corregido contra soporte');
    await tester.tap(find.text('Aplicar corrección'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 facturas listas'), findsOneWidget);
    await tester.tap(find.text('Cargar revisadas'));
    await tester.pumpAndSettle();
    final filas = (await revision)!;
    expect(filas.single['valorFacturaCentavos'], 40000);
    expect(filas.single['saldoCentavos'], 30000);
    expect(filas.single['observacion'], contains('Valor corregido contra soporte'));
  });

  testWidgets('La revisión de Excel muestra ambas acciones completas en una ventana Web', (tester) async {
    final d = datos('tesoreria');
    await montar(tester, d, ancho: 1024, alto: 768, platform: TargetPlatform.windows);
    final importacion = leerCuentasTesoreria(
      libroCuentas([
        ['UT PRUEBA', '900123456', 'Tercero Uno', 'FAC-NUEVA', '', '2026-12-20', '115000000', '115000000', ''],
      ]),
      nombresEmpresa: {'UT PRUEBA'},
    );
    final context = tester.element(find.byType(TesoreriaWorkspace));
    final dialogo = revisarFacturasTesoreria(context, importacion, cuentas: [], terceros: []);
    await tester.pumpAndSettle();
    final editar = find.byTooltip('Corregir valor y registrar observación');
    expect(editar.hitTestable(), findsOneWidget);
    final omitir = find.byTooltip('Omitir factura');
    expect(omitir.hitTestable(), findsOneWidget);
    expect(find.text('Cargar revisadas').hitTestable(), findsOneWidget);
    await tester.tap(omitir);
    await tester.pumpAndSettle();
    expect(find.textContaining('0 facturas listas'), findsOneWidget);
    expect(find.byTooltip('Incluir factura').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(await dialogo, isNull);
  });

  group('abonos, retenciones, anticipos y archivo plano', () {
    test('neto de la línea, retención por porcentaje y abonos de la factura', () {
      expect(netoLinea(bruto: 100000, retenciones: 2500, anticipo: 10000), 87500);
      expect(retencionPorPorcentaje(1000000, 2.5), 25000);
      expect(retencionPorPorcentaje(123456, 1), 1200);
      expect(abonadoCuenta(filasTesoreria(datos('tesoreria')['cuentas'])[1]), 1500);
      expect(estadoEtiqueta('abierto'), 'Con saldo');
      expect(estadoEtiqueta('cruzado'), 'Cruzado');
    });

    test('saldo negativo del Excel se carga como anticipo, no como factura', () {
      final r = leerCuentasTesoreria(
        libroCuentas([
          ['UT PRUEBA', '001234567', 'Tercero Uno', '', '01/12/2026', '', '', '-1.500', ''],
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'NC-9', '', '', '', '(200)', ''],
          ['UT PRUEBA', '001234567', 'Tercero Uno', 'F1', '', '15/12/2026', '', '300', ''],
        ]),
        nombresEmpresa: {'UT Prueba'},
      );
      expect(r.filas.single['factura'], 'F1');
      expect(r.anticipos, hasLength(2));
      expect(r.anticipos.first['valorCentavos'], 150000);
      expect(r.anticipos.first['referencia'], 'SALDO-A-FAVOR-2026-12-01');
      expect(r.anticipos.last['referencia'], 'NC-9');
      expect(r.anticipos.last['valorCentavos'], 20000);
    });

    test('depósito electrónico sale con el código que admite el banco', () {
      expect(tipoCuentaBancoPlano('3'), kPlanoCodigoDepositoElectronico);
      expect(tipoCuentaBancoPlano('03'), '2');
      expect(tipoCuentaBancoPlano('1'), '1');
      expect(
        tipoCuentaDesdePlanilla(marcaCorriente: '', marcaAhorros: '', valorDirecto: 'DEPÓSITO ELECTRÓNICO'),
        kTipoCuentaDepositoElectronico,
      );
      final fila = PlanoPagoFila(
        identificacion: '900123456',
        tipoId: '2',
        nombre: 'UNO',
        banco: '507',
        tipoCuenta: '3',
        numeroCuenta: '3001234567',
        importeCentavos: 100,
        fechaLimite: DateTime(2026, 12, 16),
      );
      expect(validarPlanoPagos([fila]), isEmpty);
      expect(fila.celdas[6], '0002');
    });

    test('planilla de Tesorería: una transferencia por cuenta con código de banco y tipo de documento', () {
      Map<String, dynamic> fila(String factura, num valor, {String origen = 'tesoreria'}) => {
        'valor': valor,
        'extras': {
          'nit': '900123456',
          'proveedor': 'UNO',
          'no_factura_orden_de_compra': factura,
          'tipo_de_cuenta': 'DEPÓSITO ELECTRÓNICO',
          'no_cuenta': '3001234567',
          'banco': 'NEQUI',
          'codigo_banco': '0507',
          'tipo_id': '2',
          'dv': '8',
          'origen': origen,
        },
      };
      final filas = filasPlanoDesdePlanilla(
        [fila('F1', 1000), fila('F2', 250.5)],
        fechaLimite: DateTime(2026, 12, 16),
      );
      expect(filas, hasLength(1));
      expect(filas.single.importeCentavos, 125050);
      expect(filas.single.banco, '0507');
      expect(filas.single.tipoId, '2');
      expect(filas.single.celdas[2], '0008');
      expect(validarPlanoPagos(filas), isEmpty);
      // Fuera de Tesorería un repetido se conserva y se sigue avisando.
      final otras = filasPlanoDesdePlanilla(
        [fila('F1', 1, origen: ''), fila('F2', 1, origen: '')],
        fechaLimite: DateTime(2026, 12, 16),
      );
      expect(otras, hasLength(2));
      expect(validarPlanoPagos(otras).single.campo, 'Identificación');
    });
  });

  Future<void> completarPlanillaNueva(WidgetTester tester) async {
    await abrirPestana(tester, 'Cuentas por pagar');
    for (var i = 0; i < 6 && find.textContaining('FAC-002').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(NestedScrollView).last, const Offset(0, -1000));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.textContaining('FAC-002').first);
    await tester.tap(find.textContaining('FAC-002').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva planilla').hitTestable());
    await tester.pumpAndSettle();
    final nombre = find.widgetWithText(TextFormField, 'Nombre de la planilla');
    await tester.ensureVisible(nombre);
    await tester.enterText(nombre, 'AUDITORÍA DIRECTA');
    await tester.ensureVisible(find.text('Concepto de la factura'));
    await tester.tap(find.text('Concepto de la factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('S01 · PROVEEDORES').hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('adjuntar-soportes-planilla')).hitTestable(), findsOneWidget);
    await tester.tap(find.text('Guardar planilla'));
  }

  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    for (final escala in [1.0, 2.0]) {
      testWidgets('Guardar planilla envía a Auditoría sin segunda confirmación a $ancho texto $escala', (tester) async {
        final d = datos('tesoreria');
        final llamadas = <String>[];
        final pdf = Completer<String>();
        final p = <String, dynamic>{'id': 'nueva', 'numero': 3};
        await montar(tester, d, ancho: ancho, alto: 900, escala: escala,
          platform: ancho == 390 ? TargetPlatform.android : ancho == 768 ? TargetPlatform.iOS : TargetPlatform.windows,
          operar: (a, [solicitud = const {}]) async {
            llamadas.add(a);
            if (a == 'crearPlanilla') { p.addAll(solicitud); return p; }
            if (a == 'prepararFirma') {
              expect(solicitud['id'], 'nueva');
              return {'planilla': p, 'terceros': d['terceros']};
            }
            expect(a, 'vincularFirma');
            expect(solicitud, {'id': 'nueva', 'planillaFirmaId': 'firma-directa'});
            return {};
          },
          generarPdfFirma: (preparada) {
            llamadas.add('PDF');
            expect(preparada['tercerosFirma'], d['terceros']);
            return pdf.future;
          });
        await completarPlanillaNueva(tester);
        await tester.pump(const Duration(milliseconds: 600));
        expect(llamadas, ['crearPlanilla', 'prepararFirma', 'PDF']);
        expect(find.text('Generar y enviar'), findsNothing);
        final nueva = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Nueva planilla'));
        expect(nueva.onPressed, isNull);
        pdf.complete('firma-directa');
        await tester.pumpAndSettle();
        expect(llamadas, ['crearPlanilla', 'prepararFirma', 'PDF', 'vincularFirma']);
        expect(find.text('Planilla N.º 3 guardada y enviada a Auditoría.'), findsOneWidget);
        expect(find.text('Generar y enviar'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final fallo in ['prepararFirma', 'PDF', 'vincularFirma']) {
    testWidgets('fallo en $fallo conserva la planilla y avisa que no terminó el envío', (tester) async {
      final d = datos('tesoreria');
      final llamadas = <String>[];
      final p = <String, dynamic>{'id': 'nueva', 'numero': 3};
      await montar(tester, d, operar: (a, [solicitud = const {}]) async {
        llamadas.add(a);
        if (a == fallo) throw StateError('Fallo de prueba');
        if (a == 'crearPlanilla') { p.addAll(solicitud); return p; }
        if (a == 'prepararFirma') return {'planilla': p, 'terceros': d['terceros']};
        return {};
      }, generarPdfFirma: (_) async {
        llamadas.add('PDF');
        if (fallo == 'PDF') throw StateError('Fallo de prueba');
        return 'firma-directa';
      });
      await completarPlanillaNueva(tester);
      await tester.pumpAndSettle();
      expect(llamadas.where((a) => a == 'crearPlanilla'), hasLength(1));
      expect(find.textContaining('La planilla N.º 3 quedó guardada.'), findsOneWidget);
      expect(find.textContaining('guardada y enviada'), findsNothing);
      expect(find.text('Generar y enviar'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('planilla con abono, retención y anticipo envía la liquidación al servidor', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    await montar(
      tester,
      datos('tesoreria'),
      operar: (a, [d = const {}]) async {
        llamadas.add((a, d));
        return {'id': 'nueva', 'numero': 3};
      },
    );
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Cuentas por pagar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FAC-002'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva planilla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abono, retenciones y anticipo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Valor a pagar de la factura'), '15');
    await tester.tap(find.text('Retención'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Valor'), '1');
    await tester.enterText(find.widgetWithText(TextField, 'Anticipo a cruzar'), '2');
    await tester.pumpAndSettle();
    expect(find.text(r'Neto a transferir $ 12'), findsOneWidget);
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Abono · saldo'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nombre de la planilla'), 'semana 51');
    await tester.tap(find.text('Concepto de la factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('S01 · PROVEEDORES').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar planilla'));
    await tester.pumpAndSettle();
    final crear = llamadas.firstWhere((l) => l.$1 == 'crearPlanilla').$2;
    final linea = (crear['lineas'] as List).single as Map;
    expect(linea['cuentaId'], 'f2');
    expect(linea['conceptoId'], 'salida');
    expect(linea['aplicadoCentavos'], 1500);
    expect(linea['retenciones'], [
      {'tipo': 'RETEFUENTE', 'valorCentavos': 100},
    ]);
    expect(linea['anticipoCentavos'], 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('las planillas se crean desde cartera, con selección y conceptos agrupados', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    final d = datos('tesoreria');
    final cuentas = List<TesoreriaDato>.from(d['cuentas'] as List);
    d['cuentas'] = [
      {...cuentas.first, 'estado': 'pendiente'},
      cuentas[1],
      {...cuentas[1], 'id': 'f4', 'factura': 'FAC-004', 'saldoCentavos': 4000},
    ];
    d['terceros'] = [
      for (final t in d['terceros'] as List<TesoreriaDato>)
        {...t, if (t['documento'] == '900123456') 'faltantesPago': ['Banco']},
    ];
    d['conceptos'] = [
      ...conceptos,
      {'id': 'servicios', 'codigo': 'S02', 'nombre': 'SERVICIOS', 'tipo': 'salida', 'activo': true},
    ];
    await montar(tester, d, alto: 820, operar: (accion, [datos = const {}]) async {
      llamadas.add((accion, datos));
      return {'id': 'nueva', 'numero': 3};
    });
    await abrirPestana(tester, 'Planillas');
    expect(find.text('Nueva planilla'), findsNothing);
    await abrirPestana(tester, 'Cuentas por pagar');
    for (final factura in ['FAC-001', 'FAC-002', 'FAC-004']) {
      final fila = find.text(factura);
      await tester.ensureVisible(fila);
      await tester.tap(fila);
      await tester.pumpAndSettle();
    }
    expect(find.text(r'3 facturas · $ 190').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Nueva planilla').hitTestable());
    await tester.pumpAndSettle();
    final modal = find.byType(Dialog);
    final titulo = find.text('Nueva planilla de pago');
    final total = find.text(r'Total de la planilla $ 190');
    final posicionTitulo = tester.getTopLeft(titulo);
    final posicionTotal = tester.getTopLeft(total);
    expect(find.text(r'Total del proveedor $ 65'), findsOneWidget);
    expect(find.text('Concepto para todas las facturas'), findsNothing);
    expect(find.byTooltip('Datos de pago completos'), findsOneWidget);
    expect(find.byTooltip('Falta: Banco'), findsOneWidget);
    final ultimaFactura = find.descendant(of: modal, matching: find.text('FAC-004'));
    await tester.ensureVisible(ultimaFactura);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(titulo), posicionTitulo);
    expect(tester.getTopLeft(total), posicionTotal);

    Future<void> elegir(String campo, String opcion) async {
      final control = find.ancestor(
        of: find.text(campo),
        matching: find.byWidgetPredicate((widget) => widget is DropdownButtonFormField<String>),
      );
      await tester.ensureVisible(control);
      await tester.tap(control.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text(opcion).hitTestable().last);
      await tester.pumpAndSettle();
    }

    final filtro = find.widgetWithText(TextField, 'Filtrar proveedor o factura');
    await tester.enterText(filtro, 'FAC-001');
    await tester.pumpAndSettle();
    await elegir('Concepto de la factura', 'S01 · PROVEEDORES');
    await tester.enterText(filtro, '');
    await tester.pumpAndSettle();
    await elegir('Concepto para el proveedor', 'S02 · SERVICIOS');
    final recoger = find.byTooltip('Recoger facturas de Proveedor local');
    await tester.ensureVisible(recoger);
    await tester.tap(recoger);
    await tester.pumpAndSettle();
    expect(ultimaFactura, findsNothing);
    expect(find.text(r'Total del proveedor $ 65'), findsOneWidget);
    final mostrar = find.byTooltip('Mostrar facturas de Proveedor local');
    await tester.ensureVisible(mostrar);
    await tester.tap(mostrar);
    await tester.pumpAndSettle();
    await tester.enterText(filtro, 'FAC-004');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(total), posicionTotal);
    expect(find.text(r'Total del proveedor $ 65'), findsOneWidget);
    expect(find.descendant(of: modal, matching: find.text('FAC-002')), findsNothing);
    await elegir('Concepto de la factura', 'S01 · PROVEEDORES');
    await tester.enterText(find.widgetWithText(TextFormField, 'Nombre de la planilla'), 'lote');
    await tester.tap(find.text('Guardar planilla'));
    await tester.pumpAndSettle();
    final guardar = llamadas.singleWhere((l) => l.$1 == 'crearPlanilla').$2;
    expect({
      for (final linea in guardar['lineas'] as List) linea['cuentaId']: linea['conceptoId'],
    }, {'f1': 'salida', 'f2': 'servicios', 'f4': 'salida'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('el encabezado de Nueva planilla sigue visible con teclado y texto ampliado', (tester) async {
    await montar(tester, datos('tesoreria'), ancho: 390, alto: 844, escala: 2,
      platform: TargetPlatform.iOS);
    await abrirPestana(tester, 'Cuentas por pagar');
    final crear = find.text('Nueva planilla');
    await tester.ensureVisible(crear);
    await tester.tap(crear);
    await tester.pumpAndSettle();
    final titulo = find.text('Nueva planilla de pago');
    expect(titulo.hitTestable(), findsOneWidget);
    final nombre = find.widgetWithText(TextFormField, 'Nombre de la planilla');
    await tester.ensureVisible(nombre);
    await tester.enterText(nombre, 'Texto de prueba');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(titulo.hitTestable(), findsOneWidget);
    expect(find.text('Guardar planilla').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (ancho, escala) in [(390.0, 2.0), (1366.0, 1.0)]) {
    testWidgets('anticipos y borrado de pruebas solo para Desarrollo a $ancho', (tester) async {
      await montar(tester, datos('desarrollador'), ancho: ancho, alto: 3200, escala: escala);
      final cuentas = find.descendant(of: find.byType(TabBar), matching: find.text('Cuentas por pagar'));
      await tester.ensureVisible(cuentas);
      await tester.pumpAndSettle();
      await tester.tap(cuentas);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anticipos'));
      await tester.pumpAndSettle();
      expect(find.text('Cruzar con factura'), findsOneWidget);
      expect(find.byType(BorrarTesoreria), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await montar(tester, datos('tesoreria'), ancho: ancho, alto: 1600, escala: escala);
      for (final pestana in ['Maestros', 'Presupuesto', 'Cuentas por pagar', 'Planillas']) {
        final tab = find.descendant(of: find.byType(TabBar), matching: find.text(pestana));
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(find.byType(BorrarTesoreria), findsNothing, reason: pestana);
        expect(find.text('Eliminar'), findsNothing, reason: pestana);
      }
    });
  }

  testWidgets('terceros: RUT del expediente de Compras, uno a uno y en bloque', (tester) async {
    final llamadas = <(String, TesoreriaDato)>[];
    await montar(
      tester,
      datos('tesoreria'),
      operar: (a, [d = const {}]) async {
        llamadas.add((a, d));
        return switch (a) {
          'leerRut' => {'documento': '901368212', 'direccion': 'CALLE DEL RUT 10', 'textoLeido': true},
          'completarDesdeRut' => {'completados': 2, 'resultados': []},
          _ => {},
        };
      },
    );
    await abrirMaestro(tester, 'terceros');
    await tester.tap(find.textContaining('Traer datos de RUT (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Traer datos'));
    await tester.pumpAndSettle();
    expect(llamadas.single.$1, 'completarDesdeRut');
    expect(llamadas.single.$2['documentos'], ['900123456', '901368212']);
    await tester.tap(find.text('PROVEEDOR LOCAL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leer RUT del expediente de Compras'));
    await tester.pumpAndSettle();
    expect(llamadas.last.$1, 'leerRut');
    expect(llamadas.last.$2, {'documento': '901368212'});
    expect(find.text('CALLE DEL RUT 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  final source = Platform.environment['TESORERIA_XLSX'];
  if (source != null) {
    test(
      'archivo real DATOS: filtra empresas y anticipos sin importar a producción',
      () {
        final r = leerCuentasTesoreria(
          File(source).readAsBytesSync(),
          nombresEmpresa: {'Capital Uspec 2025'},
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
