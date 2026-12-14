import 'dart:typed_data';
import 'package:excel/excel.dart';
import '../../../compras/compras_excel_export.dart';
import '../pp_excel_parser.dart';
import 'tesoreria_service.dart';

const columnasProveedorTesoreria = [
  'Tipo documento',
  'Nit/cedula/otro',
  'Dígito de verificación',
  'Nombres',
  'Razón social',
  'Dirección',
  'Teléfono',
  'Correo rut',
  'Correo pagos',
  'Contacto',
  'Tipo',
  'Banco',
  'Tipo cuenta',
  'No cuenta',
];

Uint8List plantillaProveedorTesoreria(
  List<TesoreriaDato> proveedores,
) => construirExcelHojas([
  HojaExcelConsulta(
    nombre: 'PROVEEDORES',
    columnas: columnasProveedorTesoreria,
    filas: [
      for (final p in proveedores)
        [
          '${p['tipoDocumento'] ?? ''}',
          '${p['nit'] ?? ''}',
          '${p['digitoVerificacion'] ?? ''}',
          '${p['nombres'] ?? ''}',
          '${p['razonSocial'] ?? ''}',
          '${p['direccion'] ?? ''}',
          '${p['telefono'] ?? ''}',
          '${p['correoRut'] ?? ''}',
          '${p['correoPagos'] ?? ''}',
          '${p['contacto'] ?? ''}',
          '${p['tipoProveedor'] ?? ''}',
          '${p['banco'] ?? ''}',
          '${p['tipoCuenta'] ?? ''}',
          '${p['numeroCuenta'] ?? ''}',
        ],
    ],
  ),
  const HojaExcelConsulta(
    nombre: 'LEEME',
    columnas: ['Dato', 'Origen o uso'],
    filas: [
      [
        'Identidad y contacto',
        'Maestro de Compras de la empresa activa. Se corrige dentro de Compras.',
      ],
      [
        'Cuenta y correo pagos',
        'Beneficiarios de Planillas. El número solo se exporta con permiso bancario.',
      ],
      [
        'Campos vacíos',
        'Datos aún no registrados. Esta descarga no crea ni actualiza proveedores.',
      ],
      [
        'Documentos y cuentas',
        'Mantener como texto para conservar ceros iniciales.',
      ],
    ],
  ),
]);

Uint8List plantillaCuentasTesoreria(
  String empresaId,
  List<TesoreriaDato> conceptos,
) => construirExcelHojas([
  const HojaExcelConsulta(
    nombre: 'CUENTAS_POR_PAGAR',
    columnas: [
      'EMPRESA_ID',
      'NIT',
      'FACTURA',
      'VENCIMIENTO',
      'SALDO_COP',
      'CONCEPTO_CODIGO',
      'CENTRO_COSTO',
    ],
    filas: [],
  ),
  HojaExcelConsulta(
    nombre: 'LEEME',
    columnas: ['Campo', 'Cómo diligenciar'],
    filas: [
      ['EMPRESA_ID', empresaId],
      [
        'NIT',
        'Documento del proveedor existente y activo en Compras. Texto sin puntos ni DV.',
      ],
      ['FACTURA', 'Número completo. No se sobrescriben facturas existentes.'],
      ['VENCIMIENTO', 'AAAA-MM-DD o fecha de Excel.'],
      [
        'SALDO_COP',
        'Saldo positivo en pesos COP, con hasta dos decimales. No usar millones ni miles de pesos.',
      ],
      ['CONCEPTO_CODIGO', 'Código de salida del catálogo de esta empresa.'],
      [
        'DATOS del archivo de Tesorería',
        'También se admite la hoja DATOS. Se usa Deuda por pagar; anticipos y otras empresas se reportan y se omiten. Asigne concepto por defecto antes de importar.',
      ],
      [
        'Empresa histórica',
        'Desarrollo vincula el nombre exacto del Excel en Admin → Planillas. Nunca se infiere la empresa.',
      ],
    ],
  ),
  HojaExcelConsulta(
    nombre: 'CONCEPTOS',
    columnas: ['CODIGO', 'NOMBRE'],
    filas: [
      for (final c in conceptos.where(
        (c) => c['tipo'] == 'salida' && c['activo'] != false,
      ))
        ['${c['codigo']}', '${c['nombre']}'],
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

String _fecha(CellValue? v) {
  var s = _texto(v).trim();
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(s);
  if (m != null) s = '${m[3]}-${m[2]}-${m[1]}';
  final d = DateTime.tryParse(s);
  if (d == null || d.toIso8601String().substring(0, 10) != s) {
    throw const FormatException('Fecha de vencimiento inválida.');
  }
  return s;
}

class ImportacionTesoreria {
  const ImportacionTesoreria(this.filas, this.incidencias);
  final List<TesoreriaDato> filas;
  final List<String> incidencias;
}

ImportacionTesoreria leerCuentasTesoreria(
  Uint8List bytes, {
  required Set<String> nombresEmpresa,
  required List<TesoreriaDato> conceptos,
  String? conceptoDefecto,
}) {
  final excel = PpExcelParser().decodeWorkbook(bytes);
  final sheet = excel.tables['CUENTAS_POR_PAGAR'] ?? excel.tables['DATOS'];
  if (sheet == null) {
    throw const FormatException(
      'Use CUENTAS_POR_PAGAR o la hoja DATOS de Tesorería.',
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
  final incidencias = <String>[];
  final repetidas = <String>{};
  final empresas = nombresEmpresa.map(normalizarTesoreria).toSet();
  for (var i = cabecera + 1; i < sheet.rows.length; i++) {
    final row = sheet.rows[i];
    if (row.every((c) => c?.value == null)) continue;
    CellValue? cell(List<String> keys) {
      final j = headers.indexWhere(keys.contains);
      return j < 0 || j >= row.length ? null : row[j]?.value;
    }

    try {
      final empresa = _texto(cell(['empresaid', 'empresa'])).trim();
      if (empresa.isEmpty || !empresas.contains(normalizarTesoreria(empresa))) {
        incidencias.add(
          'Fila ${i + 1}: otra empresa o nombre sin vincular; omitida.',
        );
        continue;
      }
      final valor = cell(['saldocop', 'deudaporpagar']);
      if (valor == null ||
          (valor is TextCellValue && valor.value.toString().trim().isEmpty)) {
        incidencias.add(
          'Fila ${i + 1}: sin deuda positiva; anticipo/saldo vacío omitido.',
        );
        continue;
      }
      final num? n = switch (valor) {
        DoubleCellValue() => valor.value,
        IntCellValue() => valor.value,
        _ => null,
      };
      final saldo = n != null
          ? (n * 100).round()
          : leerCentavosTesoreria(_texto(valor));
      if (saldo <= 0) {
        incidencias.add(
          'Fila ${i + 1}: sin deuda positiva; anticipo/saldo cero omitido.',
        );
        continue;
      }
      if (n != null && ((n * 100) - saldo).abs() > 0.01) {
        throw const FormatException('El saldo tiene más de dos decimales.');
      }
      final nit = _texto(cell(['nit', 'identificacion'])).trim();
      if (!RegExp(r'^\d{5,15}$').hasMatch(nit)) {
        throw const FormatException('Documento inválido.');
      }
      final factura = _texto(
        cell(['factura', 'nodocumento']),
      ).trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      if (factura.isEmpty) {
        throw const FormatException('Falta número de factura.');
      }
      final codigo = _texto(cell(['conceptocodigo'])).trim().toUpperCase();
      final matches = conceptos
          .where(
            (c) =>
                c['tipo'] == 'salida' &&
                c['activo'] != false &&
                (codigo.isNotEmpty
                    ? c['codigo'] == codigo
                    : c['id'] == conceptoDefecto),
          )
          .toList();
      if (matches.length != 1) {
        throw const FormatException(
          'Concepto inexistente, inactivo o sin asignar.',
        );
      }
      if (!repetidas.add('$nit|$factura')) {
        throw const FormatException('Factura duplicada en el archivo.');
      }
      filas.add({
        'empresaOrigen': empresa,
        'nit': nit,
        'factura': factura,
        'vencimiento': _fecha(cell(['vencimiento', 'fechavencimiento'])),
        'saldoCentavos': saldo,
        'conceptoId': matches.single['id'],
        'centroCosto': _texto(cell(['centrocosto', 'centrodecosto'])),
      });
    } catch (e) {
      incidencias.add('Fila ${i + 1}: $e');
    }
  }
  return ImportacionTesoreria(filas, incidencias);
}
