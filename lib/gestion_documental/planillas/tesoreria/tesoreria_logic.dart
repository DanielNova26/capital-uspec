// Reglas de Tesorería que comparten Web y móvil.
//
// Sin Flutter ni Firestore: se prueban solas. El servidor
// (`functions/src/pp_tesoreria_policy.ts`) repite las que protegen datos
// (dígito de verificación, consecutivos, estados); aquí se usan para
// mostrar sugerencias antes de guardar y para los informes.

import 'package:intl/intl.dart';

import '../pp_archivo_plano.dart';
import 'tesoreria_service.dart';

// ─── Moneda ─────────────────────────────────────────────────────────────────

/// Pesos con el signo adelante: `$ 96.485.910`. Muestra centavos solo si los hay.
/// Participación con coma decimal colombiana: `16,7 %`.
String porcentajeTesoreria(num parte, num total, {bool espacio = true}) {
  final p = total == 0 ? 0 : parte * 100 / total;
  return '${NumberFormat('#,##0.0', 'es_CO').format(p)}${espacio ? ' ' : ''}%';
}

String copTesoreria(Object? centavos, {bool compacto = false}) {
  final c = (centavos as num?)?.round() ?? 0;
  final negativo = c < 0;
  final abs = c.abs();
  if (compacto && abs >= 100000000) {
    // Millones con un decimal para ejes y tarjetas pequeñas.
    final millones = abs / 100000000;
    final txt = NumberFormat('#,##0.#', 'es_CO').format(millones);
    return '${negativo ? '-' : ''}\$ $txt M';
  }
  final decimales = abs % 100 != 0;
  final txt = NumberFormat(
    decimales ? '#,##0.00' : '#,##0',
    'es_CO',
  ).format(abs / 100);
  return '${negativo ? '-' : ''}\$ $txt';
}

/// Lee pesos escritos por una persona ("1.250.000", "$ 1250000,50") a centavos.
int? centavosDesdeTexto(String texto) {
  var s = texto.replaceAll(RegExp(r'[\s$]'), '');
  if (s.isEmpty) return 0;
  // Formato colombiano: punto de miles y coma decimal.
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  final v = double.tryParse(s);
  if (v == null || v < 0 || v > 1e12) return null;
  return (v * 100).round();
}

// ─── Fechas ─────────────────────────────────────────────────────────────────

const kMesesTesoreria = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

String periodoDe(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}';

String fechaIsoDe(DateTime d) =>
    '${periodoDe(d)}-${d.day.toString().padLeft(2, '0')}';

/// `2026-12` → `Diciembre 2026`.
String mesLargo(String periodo) {
  final p = periodo.split('-');
  if (p.length < 2) return periodo;
  final m = int.tryParse(p[1]) ?? 0;
  return m < 1 || m > 12 ? periodo : '${kMesesTesoreria[m - 1]} ${p[0]}';
}

/// `2026-12-15` → `15/12/2026`.
String fechaCorta(Object? iso) {
  final s = '${iso ?? ''}';
  final p = s.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : s;
}

String periodoAnterior(String periodo, [int meses = 1]) {
  final p = periodo.split('-');
  final d = DateTime(int.parse(p[0]), int.parse(p[1]) - meses);
  return periodoDe(d);
}

// ─── Terceros ───────────────────────────────────────────────────────────────

const kTiposDocumentoTercero = <String, String>{
  'NIT': 'NIT',
  'CC': 'Cédula de ciudadanía',
  'CE': 'Cédula de extranjería',
  'PA': 'Pasaporte',
};

const kTiposCuentaTercero = <String, String>{
  '1': 'Corriente',
  '2': 'Ahorros',
  '3': 'Depósito electrónico',
};

/// Catálogo ACH con las billeteras de depósito electrónico más usadas.
const kBancosTercero = <String, String>{
  ...kBancosAch,
  '0507': 'NEQUI',
  '0551': 'DAVIPLATA',
};

String bancoTercero(Object? codigo) {
  final c = '${codigo ?? ''}'.trim();
  if (c.replaceAll('0', '').isEmpty) return '';
  final norm = c.padLeft(4, '0');
  return '$norm · ${kBancosTercero[norm] ?? 'Código ACH'}';
}

/// Dígito de verificación de la DIAN (módulo 11, pesos 3, 7, 13… desde la derecha).
String digitoVerificacionNit(String nit) {
  final s = nit.trim();
  if (!RegExp(r'^\d{1,15}$').hasMatch(s)) return '';
  const pesos = [3, 7, 13, 17, 19, 23, 29, 37, 41, 43, 47, 53, 59, 67, 71];
  var suma = 0;
  for (var i = 0; i < s.length; i++) {
    suma += int.parse(s[s.length - 1 - i]) * pesos[i];
  }
  final r = suma % 11;
  return '${r > 1 ? 11 - r : r}';
}

/// NIT calcula el dígito; cédula, extranjería y pasaporte llevan 0.
String digitoTercero(String tipoDocumento, String documento) =>
    tipoDocumento == 'NIT' ? digitoVerificacionNit(documento) : '0';

bool correoValido(String v) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(v.trim());

// ─── Conceptos ──────────────────────────────────────────────────────────────

/// Mayúscula sostenida y sin espacios sobrantes.
String nombreConceptoNormalizado(String v) =>
    v.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();

/// E01, E02… entradas; S01, S02… salidas. Los códigos históricos no cuentan.
String siguienteCodigoConcepto(String tipo, Iterable<Object?> codigos) {
  final prefijo = tipo == 'entrada' ? 'E' : 'S';
  final patron = RegExp('^$prefijo(\\d+)\$');
  var maximo = 0;
  for (final c in codigos) {
    final m = patron.firstMatch('${c ?? ''}'.trim().toUpperCase());
    if (m != null) {
      final n = int.parse(m.group(1)!);
      if (n > maximo) maximo = n;
    }
  }
  return '$prefijo${(maximo + 1).toString().padLeft(2, '0')}';
}

// ─── Estados ────────────────────────────────────────────────────────────────

/// Siempre con mayúscula inicial.
String estadoEtiqueta(Object? estado) => switch ('${estado ?? ''}') {
  'pendiente' => 'Pendiente',
  'reservada' => 'En planilla',
  'pagada' => 'Pagada',
  'borrador' => 'Borrador',
  'en_firma' => 'En firma',
  'aprobada_pago' => 'Aprobada para pago',
  'rechazada' => 'Rechazada',
  'anulada' => 'Anulada',
  'enviado' => 'Enviado',
  'enviando' => 'Enviando',
  'fallido' => 'Fallido',
  'sin_correo' => 'Sin correo',
  'abierto' => 'Con saldo',
  'cruzado' => 'Cruzado',
  final s when s.isEmpty => 'Sin estado',
  final s => '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}',
};

/// Una factura ya usada (en planilla o pagada) se pinta en gris.
bool cuentaUsada(TesoreriaDato c) => c['estado'] != 'pendiente';

/// Abonos y cruces aplicados a una factura (pagos parciales anteriores).
int abonadoCuenta(TesoreriaDato c) => sumaCentavos(filasTesoreria(c['abonos']), 'brutoCentavos');

// ─── Liquidación de líneas: abono, retenciones y anticipo ───────────────────

const kTiposRetencion = <String, String>{
  'RETEFUENTE': 'Retención en la fuente',
  'RETEIVA': 'ReteIVA',
  'RETEICA': 'ReteICA',
  'OTRA': 'Otra deducción',
};

/// Neto a transferir: valor aplicado menos retenciones y anticipo cruzado.
/// Igual que en el servidor; debe quedar mayor que cero.
int netoLinea({required int bruto, int retenciones = 0, int anticipo = 0}) =>
    bruto - retenciones - anticipo;

/// Valor de una retención por porcentaje sobre una base, redondeado al peso.
int retencionPorPorcentaje(int baseCentavos, double porcentaje) =>
    ((baseCentavos * porcentaje / 100) / 100).round() * 100;

// ─── Cartera por edades ─────────────────────────────────────────────────────

const kEdadesCartera = [
  'CORRIENTE',
  '1-10 DÍAS',
  '11-20 DÍAS',
  '21-30 DÍAS',
  '31-60 DÍAS',
  'MÁS DE 60 DÍAS',
];

/// Días vencidos (negativo = aún no vence).
int diasVencidos(Object? vencimiento, DateTime hoy) {
  final v = DateTime.tryParse('${vencimiento ?? ''}');
  if (v == null) return 0;
  final h = DateTime.utc(hoy.year, hoy.month, hoy.day);
  return h.difference(DateTime.utc(v.year, v.month, v.day)).inDays;
}

String edadCartera(Object? vencimiento, DateTime hoy) {
  final d = diasVencidos(vencimiento, hoy);
  if (d <= 0) return kEdadesCartera[0];
  if (d <= 10) return kEdadesCartera[1];
  if (d <= 20) return kEdadesCartera[2];
  if (d <= 30) return kEdadesCartera[3];
  if (d <= 60) return kEdadesCartera[4];
  return kEdadesCartera[5];
}

/// Una fila del informe: total por edad de un tercero o una categoría.
class FilaCartera {
  FilaCartera(this.clave, {this.detalle = ''});
  final String clave;
  final String detalle;
  final Map<String, int> porEdad = {for (final e in kEdadesCartera) e: 0};
  int get total => porEdad.values.fold(0, (a, b) => a + b);
  int get vencido => total - porEdad[kEdadesCartera[0]]!;
}

enum AgrupacionCartera { edad, categoria, tercero }

/// Cartera abierta (pendiente o en planilla) agrupada y de mayor a menor.
List<FilaCartera> agruparCartera(
  List<TesoreriaDato> cuentas, {
  required DateTime hoy,
  required AgrupacionCartera por,
  Map<String, String> categoriaPorNit = const {},
}) {
  final filas = <String, FilaCartera>{};
  for (final c in cuentas) {
    if (!['pendiente', 'reservada'].contains(c['estado'])) continue;
    final saldo = (c['saldoCentavos'] as num?)?.toInt() ?? 0;
    final edad = edadCartera(c['vencimiento'], hoy);
    final nit = '${c['nit'] ?? ''}';
    final categoria = (categoriaPorNit[nit] ?? '').trim().isEmpty
        ? 'SIN CATEGORÍA'
        : categoriaPorNit[nit]!.toUpperCase();
    final (clave, detalle) = switch (por) {
      AgrupacionCartera.edad => (edad, ''),
      AgrupacionCartera.categoria => (categoria, ''),
      AgrupacionCartera.tercero => (
        '${c['proveedorNombre'] ?? nit}',
        categoria,
      ),
    };
    final fila = filas.putIfAbsent(
      por == AgrupacionCartera.tercero ? nit : clave,
      () => FilaCartera(clave, detalle: detalle),
    );
    fila.porEdad[edad] = fila.porEdad[edad]! + saldo;
  }
  final lista = filas.values.toList();
  if (por == AgrupacionCartera.edad) {
    lista.sort(
      (a, b) =>
          kEdadesCartera.indexOf(a.clave) - kEdadesCartera.indexOf(b.clave),
    );
  } else {
    lista.sort((a, b) => b.total.compareTo(a.total));
  }
  return lista;
}

Map<String, int> totalesPorEdad(List<FilaCartera> filas) => {
  for (final e in kEdadesCartera)
    e: filas.fold(0, (s, f) => s + f.porEdad[e]!),
};

// ─── Presupuesto ────────────────────────────────────────────────────────────

class FilaPresupuesto {
  FilaPresupuesto(this.concepto);
  final TesoreriaDato concepto;
  int presupuesto = 0;
  int ejecutadoManual = 0;
  int ejecutadoPlanillas = 0;
  int reservado = 0;
  int revision = 0;
  String get id => '${concepto['id']}';
  String get tipo => '${concepto['tipo']}';
  bool get activo => concepto['activo'] != false;
  int get ejecutado => ejecutadoManual + ejecutadoPlanillas;

  /// Lo que falta por ejecutar (negativo = se pasó del presupuesto).
  int get falta => presupuesto - ejecutado - reservado;
  double? get porcentaje => presupuesto > 0 ? ejecutado / presupuesto : null;
}

class ResumenPresupuesto {
  ResumenPresupuesto(this.periodo, this.filas);
  final String periodo;
  final List<FilaPresupuesto> filas;
  Iterable<FilaPresupuesto> get entradas =>
      filas.where((f) => f.tipo == 'entrada');
  Iterable<FilaPresupuesto> get salidas =>
      filas.where((f) => f.tipo == 'salida');
  int suma(Iterable<FilaPresupuesto> f, int Function(FilaPresupuesto) v) =>
      f.fold(0, (s, x) => s + v(x));
  int get entradasPresupuesto => suma(entradas, (f) => f.presupuesto);
  int get entradasEjecutado => suma(entradas, (f) => f.ejecutado);
  int get salidasPresupuesto => suma(salidas, (f) => f.presupuesto);
  int get salidasEjecutado => suma(salidas, (f) => f.ejecutado);
  int get salidasReservado => suma(salidas, (f) => f.reservado);

  /// Positivo = superávit; negativo = déficit.
  int get resultadoPresupuestado => entradasPresupuesto - salidasPresupuesto;
  int get resultadoEjecutado => entradasEjecutado - salidasEjecutado;
}

/// Mismo cálculo del servidor: ejecutado = manual + planillas pagadas al corte;
/// reservado = planillas en trámite del mes. Una reserva no es un pago.
ResumenPresupuesto resumenPresupuestoMes({
  required String periodo,
  required List<TesoreriaDato> conceptos,
  required List<TesoreriaDato> presupuesto,
  required List<TesoreriaDato> planillas,
  String? corte,
}) {
  final filas = <String, FilaPresupuesto>{
    for (final c
        in [...conceptos]..sort(
          (a, b) => '${a['codigo']}'.compareTo('${b['codigo']}'),
        ))
      '${c['id']}': FilaPresupuesto(c),
  };
  for (final p in presupuesto.where((p) => p['periodo'] == periodo)) {
    final f = filas['${p['conceptoId']}'];
    if (f == null) continue;
    f.presupuesto += (p['valorCentavos'] as num?)?.toInt() ?? 0;
    f.ejecutadoManual += (p['ejecutadoCentavos'] as num?)?.toInt() ?? 0;
    f.revision = (p['revision'] as num?)?.toInt() ?? 0;
  }
  for (final pl in planillas) {
    if (pl['estado'] == 'anulada') continue;
    final pagada = pl['estado'] == 'pagada';
    final fecha = '${pagada ? (pl['fechaPago'] ?? pl['fecha']) : pl['fecha']}';
    if (!fecha.startsWith(periodo)) continue;
    if (pagada && corte != null && fecha.compareTo(corte) > 0) continue;
    for (final l in filasTesoreria(pl['lineas'])) {
      final f = filas['${l['conceptoId']}'];
      if (f == null) continue;
      final v = (l['valorCentavos'] as num?)?.toInt() ?? 0;
      if (pagada) {
        f.ejecutadoPlanillas += v;
      } else {
        f.reservado += v;
      }
    }
  }
  // Los inactivos solo se muestran si tienen valores en el mes.
  final visibles = filas.values
      .where(
        (f) =>
            f.activo ||
            f.presupuesto != 0 ||
            f.ejecutado != 0 ||
            f.reservado != 0,
      )
      .toList();
  return ResumenPresupuesto(periodo, visibles);
}

/// Meses con presupuesto o planillas, del más reciente al más antiguo.
List<String> periodosConDatos(
  List<TesoreriaDato> presupuesto,
  List<TesoreriaDato> planillas,
) {
  final s = <String>{
    for (final p in presupuesto) '${p['periodo'] ?? ''}',
    for (final p in planillas) '${p['fecha'] ?? ''}'.padRight(7).substring(0, 7),
  }..removeWhere((p) => !RegExp(r'^\d{4}-\d{2}$').hasMatch(p));
  return s.toList()..sort((a, b) => b.compareTo(a));
}

// ─── Planillas ──────────────────────────────────────────────────────────────

String estadoPlanilla(TesoreriaDato p) =>
    '${p['estadoVisible'] ?? p['estado'] ?? ''}';

bool planillaAnulable(String estado) =>
    const ['borrador', 'en_firma', 'rechazada'].contains(estado);

/// Líneas de una planilla agrupadas por tercero, en el orden en que aparecen.
Map<String, List<TesoreriaDato>> lineasPorTercero(TesoreriaDato planilla) {
  final grupos = <String, List<TesoreriaDato>>{};
  for (final l in filasTesoreria(planilla['lineas'])) {
    grupos.putIfAbsent('${l['nit']}', () => []).add(l);
  }
  return grupos;
}

int sumaCentavos(Iterable<TesoreriaDato> filas, [String campo = 'valorCentavos']) =>
    filas.fold(0, (s, f) => s + ((f[campo] as num?)?.toInt() ?? 0));
