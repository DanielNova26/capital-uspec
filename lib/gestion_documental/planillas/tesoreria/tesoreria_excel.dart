import 'dart:typed_data';
import 'package:excel/excel.dart';
import '../../../compras/compras_excel_export.dart';
import '../pp_excel_parser.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_movimientos.dart';

// ─── Terceros ───────────────────────────────────────────────────────────────

const columnasInformeTerceros = [
  'NIT',
  'RAZÓN SOCIAL',
  'CORREO PAGOS',
  'BANCO',
  'TIPO CUENTA',
  'No CUENTA',
  'DATOS POR COMPLETAR',
];

/// Informe de terceros. El número de cuenta solo sale completo para quien
/// tiene permiso bancario; el servidor ya lo entrega enmascarado a los demás.
Uint8List informeTercerosTesoreria(List<TesoreriaDato> terceros) =>
    construirExcelHojas([
      HojaExcelConsulta(
        nombre: 'TERCEROS',
        columnas: columnasInformeTerceros,
        filas: [
          for (final t in terceros)
            [
              '${t['documento'] ?? ''}',
              '${t['razonSocial'] ?? ''}',
              '${t['correoPagos'] ?? ''}',
              bancoTercero(t['bancoCodigo']),
              kTiposCuentaTercero['${t['tipoCuenta'] ?? ''}'] ?? '',
              '${t['numeroCuenta'] ?? ''}',
              ((t['faltantes'] as List?) ?? const []).join(', '),
            ],
        ],
      ),
    ]);

// ─── Cuentas por pagar ──────────────────────────────────────────────────────

Uint8List informePresupuestoTesoreria({
  required ResumenPresupuesto resumen,
  required List<MovimientoPresupuesto> movimientos,
  required List<String> periodos,
}) {
  final nombres = {for (final f in resumen.filas) f.id: '${f.concepto['codigo']} · ${f.concepto['nombre']}'};
  HojaExcelConsulta detalle(String nombre, String? tipo, bool reservado) => HojaExcelConsulta(
    nombre: nombre,
    columnas: const ['FECHA O PERÍODO', 'CONCEPTO', 'ORIGEN', 'REFERENCIA', 'DETALLE', 'ESTADO', 'VALOR'],
    columnasNumericas: const {6},
    filas: [for (final m in movimientos)
      if (m.reservado == reservado && (tipo == null || m.tipo == tipo))
        [m.fechaTexto, nombres[m.conceptoId] ?? m.conceptoId, m.origen, m.referencia,
          m.detalle, m.estado, (m.valorCentavos / 100).toString()]],
  );
  return construirExcelHojas([
    HojaExcelConsulta(nombre: 'RESUMEN',
      columnas: const ['PERÍODOS', 'TIPO', 'CONCEPTO', 'PRESUPUESTO', 'EJECUTADO', 'EN FIRMA', 'DISPONIBLE'],
      columnasNumericas: const {3, 4, 5, 6},
      filas: [for (final f in resumen.filas)
        [periodosTexto(periodos), f.tipo == 'entrada' ? 'Ingreso' : 'Egreso', nombres[f.id]!,
          (f.presupuesto / 100).toString(), (f.ejecutado / 100).toString(),
          (f.reservado / 100).toString(), (f.falta / 100).toString()]],
    ),
    detalle('INGRESOS', 'entrada', false),
    detalle('EGRESOS', 'salida', false),
    detalle('EN FIRMA', null, true),
  ]);
}

const columnasPlantillaCuentas = [
  'EMPRESA (DEUDOR)',
  'NIT',
  'TERCERO',
  'FACTURA',
  'FECHA FACTURA',
  'FECHA VENCIMIENTO',
  'VALOR FACTURA',
  'SALDO',
  'CENTRO DE COSTO',
];

Uint8List plantillaCuentasTesoreria(String empresaNombre) =>
    construirExcelHojas([
      const HojaExcelConsulta(
        nombre: 'CUENTAS_POR_PAGAR',
        columnas: columnasPlantillaCuentas,
        filas: [],
      ),
      HojaExcelConsulta(
        nombre: 'LEEME',
        columnas: const ['Columna', 'Cómo diligenciar'],
        filas: [
          ['EMPRESA (DEUDOR)', empresaNombre],
          ['NIT', 'Documento del tercero, sin puntos ni dígito de verificación.'],
          [
            'TERCERO',
            'Razón social. Si el tercero no existe en Tesorería se carga igual '
                'y queda marcado para completar sus datos de pago.',
          ],
          ['FACTURA', 'Número completo. Una factura ya cargada no se repite.'],
          ['FECHA FACTURA', 'DD/MM/AAAA o fecha de Excel.'],
          ['FECHA VENCIMIENTO', 'DD/MM/AAAA o fecha de Excel.'],
          ['VALOR FACTURA', 'Valor total en pesos.'],
          ['SALDO', 'Lo que falta por pagar, en pesos. Si está vacío se usa el valor de la factura.'],
          [
            'CENTRO DE COSTO',
            'Opcional. Nombre o código del centro de costo o unidad de negocio, '
                'como está en el maestro de la empresa.',
          ],
          [
            'Concepto',
            'No va en el Excel: se elige al preparar la planilla de pago.',
          ],
          [
            'Hoja DATOS',
            'También se admite la hoja DATOS del archivo de planeación de '
                'Tesorería (Empresa, Identificación, No documento, Fecha '
                'vencimiento, Deuda por pagar).',
          ],
        ],
      ),
    ]);

String normalizarTesoreria(Object? v) {
  var s = (v ?? '').toString().trim().toLowerCase();
  const letras = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ñ': 'n'};
  letras.forEach((a, b) => s = s.replaceAll(a, b));
  return s.replaceAll(RegExp(r'[^a-z0-9]'), '');
}

/// Entrada humana explícita: punto decimal, sin agrupadores. Evita interpretar 1.234 como 1234.
int leerCentavosTesoreria(String texto) {
  final s = texto.trim();
  if (!RegExp(r'^\d+(?:[.,]\d{1,2})?$').hasMatch(s)) {
    throw const FormatException(
      'Escribe pesos sin separadores de miles y hasta dos decimales.',
    );
  }
  final partes = s.replaceAll(',', '.').split('.');
  final valor =
      int.parse(partes[0]) * 100 +
      (partes.length == 1 ? 0 : int.parse(partes[1].padRight(2, '0')));
  if (valor > 100000000000000) {
    throw const FormatException('Valor demasiado alto.');
  }
  return valor;
}

String _texto(CellValue? v) => switch (v) {
  TextCellValue() => v.value.toString(),
  IntCellValue() => '${v.value}',
  DoubleCellValue() =>
    v.value == v.value.truncateToDouble()
        ? v.value.toInt().toString()
        : v.value.toString(),
  DateCellValue() => v.asDateTimeLocal().toIso8601String().substring(0, 10),
  DateTimeCellValue() => v.asDateTimeLocal().toIso8601String().substring(0, 10),
  null => '',
  _ => throw const FormatException(
    'Hay una fórmula o tipo de celda no admitido. Pegue valores antes de cargar.',
  ),
};

String _fecha(CellValue? v, String campo, {bool opcional = false}) {
  var s = _texto(v).trim();
  if (s.isEmpty && opcional) return '';
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s);
  if (m != null) {
    s = '${m[3]}-${m[2]!.padLeft(2, '0')}-${m[1]!.padLeft(2, '0')}';
  }
  final d = DateTime.tryParse(s);
  if (d == null || d.toIso8601String().substring(0, 10) != s) {
    throw FormatException('$campo inválida.');
  }
  return s;
}

int? _centavos(CellValue? v) {
  if (v == null) return null;
  if (v is TextCellValue && v.value.toString().trim().isEmpty) return null;
  final num? n = switch (v) {
    DoubleCellValue() => v.value,
    IntCellValue() => v.value,
    _ => null,
  };
  if (n != null) {
    final c = (n * 100).round();
    if (((n * 100) - c).abs() > 0.01) {
      throw const FormatException('El valor tiene más de dos decimales.');
    }
    return c;
  }
  // Saldos a favor escritos como "-1.500" o "(1.500)".
  final texto = _texto(v).trim();
  final negativo = texto.startsWith('-') || (texto.startsWith('(') && texto.endsWith(')'));
  final c = centavosDesdeTexto(texto.replaceAll(RegExp(r'^[-(]|\)$'), ''));
  if (c == null) throw const FormatException('Valor en pesos inválido.');
  return negativo ? -c : c;
}

class ImportacionTesoreria {
  const ImportacionTesoreria(this.filas, this.incidencias, [this.anticipos = const []]);
  final List<TesoreriaDato> filas;
  final List<String> incidencias;

  /// Saldos a favor del tercero (saldo negativo en el Excel): anticipos.
  final List<TesoreriaDato> anticipos;
}

/// Lee la plantilla CUENTAS_POR_PAGAR o la hoja DATOS de Tesorería.
/// Solo admite filas de la empresa activa. Saldo positivo = factura por pagar;
/// saldo negativo = saldo a favor del tercero, que se carga como anticipo.
ImportacionTesoreria leerCuentasTesoreria(
  Uint8List bytes, {
  required Set<String> nombresEmpresa,
}) {
  final excel = PpExcelParser().decodeWorkbook(bytes);
  final sheet = excel.tables['CUENTAS_POR_PAGAR'] ?? excel.tables['DATOS'];
  if (sheet == null) {
    throw const FormatException(
      'Use la hoja CUENTAS_POR_PAGAR de la plantilla o la hoja DATOS de Tesorería.',
    );
  }
  var cabecera = -1;
  List<String> headers = [];
  for (var i = 0; i < sheet.rows.length && i < 20; i++) {
    final h = sheet.rows[i]
        .map(
          (c) => c?.value is TextCellValue
              ? normalizarTesoreria(_texto(c?.value))
              : '',
        )
        .toList();
    if ((h.contains('factura') || h.contains('nodocumento')) &&
        (h.contains('nit') || h.contains('identificacion'))) {
      cabecera = i;
      headers = h;
      break;
    }
  }
  if (cabecera < 0) {
    throw const FormatException('No se encontró el encabezado de facturas.');
  }
  final filas = <TesoreriaDato>[];
  final anticipos = <TesoreriaDato>[];
  final incidencias = <String>[];
  final repetidas = <String>{};
  final empresas = nombresEmpresa.map(normalizarTesoreria).toSet();
  final rows = sheet.rows;
  for (var i = cabecera + 1; i < rows.length; i++) {
    final row = rows[i];
    if (row.every((c) => c?.value == null)) continue;
    CellValue? cell(List<String> keys) {
      final j = headers.indexWhere(keys.contains);
      return j < 0 || j >= row.length ? null : row[j]?.value;
    }

    try {
      final empresa = _texto(
        cell(['empresadeudor', 'deudor', 'empresa', 'empresaid']),
      ).trim();
      if (empresa.isEmpty || !empresas.contains(normalizarTesoreria(empresa))) {
        incidencias.add(
          'Fila ${i + 1}: otra empresa o nombre sin vincular; omitida.',
        );
        continue;
      }
      int? valorFactura;
      int? saldo;
      String? errorValor;
      try {
        valorFactura = _centavos(cell(['valorfactura', 'valordocumento', 'valortotal']));
        saldo = _centavos(cell(['saldo', 'saldocop', 'deudaporpagar'])) ?? valorFactura;
        if (saldo == null || (valorFactura != null && valorFactura <= 0 && saldo > 0)) {
          errorValor = 'Corrige el valor de la factura o el saldo.';
        }
      } on FormatException catch (e) {
        errorValor = e.message;
      }
      if (saldo == 0 && errorValor == null) {
        incidencias.add('Fila ${i + 1}: saldo cero; omitida.');
        continue;
      }
      final nit = _texto(cell(['nit', 'identificacion'])).trim();
      if (!RegExp(r'^\d{5,15}$').hasMatch(nit)) {
        throw const FormatException('Documento inválido.');
      }
      final factura = _texto(
        cell(['factura', 'nodocumento']),
      ).trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      final tercero = _texto(
        cell(['tercero', 'nombreproveedor', 'proveedor', 'razonsocial']),
      ).trim().replaceAll(RegExp(r'\s+'), ' ');
      if (saldo != null && saldo < 0 && errorValor == null) {
        final fecha = _fecha(
          cell(['fechafactura', 'fechadocumento', 'fechaemision', 'fechavencimiento', 'vencimiento']),
          'Fecha',
          opcional: true,
        );
        final referencia = factura.isNotEmpty
            ? factura
            : 'SALDO-A-FAVOR-${fecha.isEmpty ? i + 1 : fecha}';
        if (!repetidas.add('$nit|$referencia')) {
          throw const FormatException('Saldo a favor duplicado en el archivo.');
        }
        anticipos.add({
          'empresaOrigen': empresa,
          'nit': nit,
          'tercero': tercero,
          'referencia': referencia,
          if (fecha.isNotEmpty) 'fecha': fecha,
          'valorCentavos': -saldo,
        });
        continue;
      }
      if (factura.isEmpty) {
        throw const FormatException('Falta número de factura.');
      }
      final fila = <String, dynamic>{
        'filaExcel': i + 1,
        'empresaOrigen': empresa,
        'nit': nit,
        'tercero': tercero,
        'factura': factura,
        'fechaFactura': _fecha(
          cell(['fechafactura', 'fechadocumento', 'fechaemision']),
          'Fecha de factura',
          opcional: true,
        ),
        'vencimiento': _fecha(
          cell(['fechavencimiento', 'vencimiento']),
          'Fecha de vencimiento',
        ),
        'valorFacturaCentavos': valorFactura ?? saldo,
        'saldoCentavos': saldo,
        'errorValor': ?errorValor,
        'centroCosto': _texto(cell(['centrodecosto', 'centrocosto'])).trim(),
        'observacion': _texto(cell(['observacion', 'observaciones'])).trim(),
      };
      if (!repetidas.add('$nit|$factura')) {
        throw const FormatException('Factura duplicada en el archivo.');
      }
      filas.add(fila);
    } catch (e) {
      incidencias.add(
        'Fila ${i + 1}: ${e is FormatException ? e.message : e}',
      );
    }
  }
  return ImportacionTesoreria(filas, incidencias, anticipos);
}

// ─── Cartera por edades ─────────────────────────────────────────────────────

/// Informe de cuentas por pagar por edades: por edad, categoría, centro de
/// costo y tercero, más el detalle de facturas agrupado por edad.
Uint8List informeCarteraTesoreria(
  List<TesoreriaDato> cuentas, {
  required DateTime hoy,
  required Map<String, List<String>> categoriasPorNit,
  String? categoria,
}) {
  final porEdad = agruparCartera(
    cuentas,
    hoy: hoy,
    por: AgrupacionCartera.edad,
    categoriasPorNit: categoriasPorNit,
  );
  final porCategoria = agruparCartera(
    cuentas,
    hoy: hoy,
    por: AgrupacionCartera.categoria,
    categoriasPorNit: categoriasPorNit,
  );
  final porCentro = agruparCartera(
    cuentas,
    hoy: hoy,
    por: AgrupacionCartera.centro,
  );
  final porTercero = agruparCartera(
    cuentas,
    hoy: hoy,
    por: AgrupacionCartera.tercero,
    categoriasPorNit: categoriasPorNit,
  );
  final abiertas =
      cuentas
          .where((c) => ['pendiente', 'reservada'].contains(c['estado']))
          .toList()
        ..sort((a, b) {
          int edad(TesoreriaDato c) =>
              kEdadesCartera.indexOf(edadCartera(c['vencimiento'], hoy));
          final orden = edad(a).compareTo(edad(b));
          return orden != 0
              ? orden
              : ((b['saldoCentavos'] as num?) ?? 0).compareTo(
                  (a['saldoCentavos'] as num?) ?? 0,
                );
        });
  final total = porEdad.fold<int>(0, (s, f) => s + f.total);
  return construirExcelHojas([
    HojaExcelConsulta(
      nombre: 'POR EDAD',
      columnasNumericas: const {1, 2},
      columnas: const ['EDAD', 'SALDO', '% DEL TOTAL'],
      filas: [
        for (final f in porEdad)
          [
            f.clave,
            (f.total / 100).toString(),
            (total == 0 ? 0 : f.total * 100 / total).toString(),
          ],
        ['TOTAL', (total / 100).toString(), '100'],
      ],
    ),
    HojaExcelConsulta(
      nombre: 'POR CATEGORIA',
      columnasNumericas: const {1, 2, 3, 4, 5, 6, 7},
      columnas: const ['CATEGORÍA', ...kEdadesCartera, 'TOTAL DE LA CATEGORÍA'],
      filas: [
        for (final f in porCategoria)
          if (categoria == null || f.clave == categoria) [f.clave, ...[for (final edad in kEdadesCartera) ((f.porEdad[edad] ?? 0) / 100).toString(), (f.total / 100).toString()]],
        if (categoria == null)
          ['Una factura puede aparecer en varias categorías. Total sin duplicados en POR EDAD.'],
      ],
    ),
    HojaExcelConsulta(
      nombre: 'POR CENTRO DE COSTO',
      columnasNumericas: const {1, 2, 3, 4, 5, 6, 7, 8},
      columnas: const [
        'CENTRO DE COSTO',
        ...kEdadesCartera,
        'TOTAL',
        '% DEL TOTAL',
      ],
      filas: [
        for (final f in porCentro)
          [
            f.clave,
            ...[for (final edad in kEdadesCartera) ((f.porEdad[edad] ?? 0) / 100).toString(), (f.total / 100).toString()],
            (total == 0 ? 0 : f.total * 100 / total).toString(),
          ],
      ],
    ),
    HojaExcelConsulta(
      nombre: 'POR TERCERO',
      columnasNumericas: const {2, 3, 4, 5, 6, 7, 8},
      columnas: const ['TERCERO', 'CATEGORÍA', ...kEdadesCartera, 'TOTAL'],
      filas: [
        for (final f in porTercero) [f.clave, f.detalle, ...[for (final edad in kEdadesCartera) ((f.porEdad[edad] ?? 0) / 100).toString(), (f.total / 100).toString()]],
      ],
    ),
    HojaExcelConsulta(
      nombre: 'DETALLE',
      columnasNumericas: const {6, 9, 10},
      columnas: const [
        'DEUDOR',
        'NIT',
        'TERCERO',
        'FACTURA',
        'FECHA FACTURA',
        'FECHA VENCIMIENTO',
        'DÍAS',
        'EDAD',
        'CENTRO DE COSTO',
        'VALOR FACTURA',
        'SALDO',
        'ESTADO',
      ],
      filas: [
        for (final c in abiertas)
          [
            '${c['deudor'] ?? ''}',
            '${c['nit'] ?? ''}',
            '${c['proveedorNombre'] ?? ''}',
            '${c['factura'] ?? ''}',
            fechaCorta(c['fechaFactura']),
            fechaCorta(c['vencimiento']),
            '${diasVencidos(c['vencimiento'], hoy)}',
            edadCartera(c['vencimiento'], hoy),
            centroCartera(c),
            (((c['valorFacturaCentavos'] ?? c['saldoCentavos']) as num) / 100).toString(),
            ((c['saldoCentavos'] as num) / 100).toString(),
            estadoEtiqueta(c['estado']),
          ],
      ],
    ),
  ]);
}
