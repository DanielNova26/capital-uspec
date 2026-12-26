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

String porcentajeIndicadorTesoreria(double proporcion) {
  final porcentaje = proporcion * 100;
  if (porcentaje > 0 && porcentaje < 0.0001) return '< 0,0001 %';
  final formato = porcentaje < 1 ? '#,##0.####' : '#,##0.##';
  return '${NumberFormat(formato, 'es_CO').format(porcentaje)} %';
}

String copTesoreria(
  Object? centavos, {
  bool compacto = false,
  bool entero = false,
}) {
  final exacto = (centavos as num?)?.round() ?? 0;
  final c = entero ? (exacto / 100).round() * 100 : exacto;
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
  if (v == null || !v.isFinite || v < 0 || v > 1e12) return null;
  return (v * 100).round();
}

/// Pesos mientras se escriben: solo dígitos, puntos y una coma con dos
/// decimales. Vacío también vale para poder borrar.
bool pesosEscribibles(String texto) =>
    texto.isEmpty || RegExp(r'^\d[\d.]*(,\d{0,2})?$').hasMatch(texto);

/// Porcentaje mientras se escribe: hasta tres enteros y cuatro decimales.
bool porcentajeEscribible(String texto) =>
    texto.isEmpty || RegExp(r'^\d{1,3}([.,]\d{0,4})?$').hasMatch(texto);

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

/// Uno o varios meses en un texto corto: `Enero – Marzo 2026`, `Año 2026`,
/// `Ene, Mar y Jun 2026`.
String periodosTexto(List<String> periodos) {
  final p = {...periodos}.toList()..sort();
  if (p.isEmpty) return '';
  if (p.length == 1) return mesLargo(p.single);
  final anio = p.first.substring(0, 4);
  final mismoAnio = p.last.startsWith(anio);
  if (mismoAnio && p.length == 12) return 'Año $anio';
  final seguidos = periodoAnterior(p.first, 1 - p.length) == p.last;
  if (seguidos) {
    final inicio = mesLargo(p.first);
    return '${mismoAnio ? inicio.split(' ').first : inicio} – ${mesLargo(p.last)}';
  }
  if (!mismoAnio || p.length > 5) return '${p.length} meses';
  final cortos = [for (final x in p) mesLargo(x).substring(0, 3)];
  return '${cortos.take(cortos.length - 1).join(', ')} y ${cortos.last} $anio';
}

/// `2026-12-15` → `15/12/2026`.
String fechaCorta(Object? iso) {
  final s = '${iso ?? ''}';
  final p = s.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : s;
}

String fechaActualizacionCartera(String? iso) {
  final utc = DateTime.tryParse(iso ?? '')?.toUtc();
  if (utc == null) return 'Sin actualizaciones registradas';
  final bogota = utc.subtract(const Duration(hours: 5));
  final hora = bogota.hour.toString().padLeft(2, '0');
  final minuto = bogota.minute.toString().padLeft(2, '0');
  return '${fechaCorta(fechaIsoDe(bogota))} · $hora:$minuto (Colombia)';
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
  final usados = <int>{};
  for (final c in codigos) {
    final m = patron.firstMatch('${c ?? ''}'.trim().toUpperCase());
    if (m != null) {
      final n = int.tryParse(m.group(1)!);
      if (n != null) usados.add(n);
    }
  }
  var libre = 1;
  while (usados.contains(libre)) {
    libre++;
  }
  return '$prefijo${libre.toString().padLeft(2, '0')}';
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
  return tramoEdadTesoreria(diasVencidos(vencimiento, hoy));
}

String tramoEdadTesoreria(int d) {
  if (d <= 0) return kEdadesCartera[0];
  if (d <= 10) return kEdadesCartera[1];
  if (d <= 20) return kEdadesCartera[2];
  if (d <= 30) return kEdadesCartera[3];
  if (d <= 60) return kEdadesCartera[4];
  return kEdadesCartera[5];
}

bool edadMayor30(String tramo) =>
    tramo == kEdadesCartera[4] || tramo == kEdadesCartera[5];

int? diasAnticipo(TesoreriaDato anticipo, DateTime hoy) {
  if (DateTime.tryParse('${anticipo['fecha'] ?? ''}') == null) return null;
  final dias = diasVencidos(anticipo['fecha'], hoy);
  return dias < 0 ? 0 : dias;
}

String edadAnticipo(TesoreriaDato anticipo, DateTime hoy) {
  final dias = diasAnticipo(anticipo, hoy);
  return dias == null ? 'SIN FECHA' : tramoEdadTesoreria(dias);
}

/// Una fila del informe: total por edad de un tercero o una categoría.
class FilaCartera {
  FilaCartera(this.clave, {this.detalle = '', this.documento});
  final String clave;
  final String detalle;
  final String? documento;
  final Map<String, int> porEdad = {for (final e in kEdadesCartera) e: 0};
  int get total => porEdad.values.fold(0, (a, b) => a + b);
  int get vencido => total - porEdad[kEdadesCartera[0]]!;
}

enum AgrupacionCartera { edad, categoria, centro, tercero }

const sinCentroCartera = 'SIN CENTRO DE COSTO';

/// Centro de costo o unidad de negocio de una factura, siempre con nombre.
String centroCartera(TesoreriaDato c) {
  final centro = '${c['centroCosto'] ?? ''}'.trim();
  return centro.isEmpty ? sinCentroCartera : centro.toUpperCase();
}

const sinCategoriaCartera = 'SIN CATEGORÍA';

List<String> categoriasCartera(
  Map<String, List<String>> categoriasPorNit,
  Object? nit,
) {
  final categorias = categoriasPorNit['$nit'];
  return categorias == null || categorias.isEmpty
      ? const [sinCategoriaCartera]
      : categorias;
}

/// Cartera abierta (pendiente o en planilla) agrupada y de mayor a menor.
List<FilaCartera> agruparCartera(
  List<TesoreriaDato> cuentas, {
  required DateTime hoy,
  required AgrupacionCartera por,
  Map<String, List<String>> categoriasPorNit = const {},
}) {
  final filas = <String, FilaCartera>{};
  for (final c in cuentas) {
    if (!['pendiente', 'reservada'].contains(c['estado'])) continue;
    final saldo = (c['saldoCentavos'] as num?)?.toInt() ?? 0;
    final edad = edadCartera(c['vencimiento'], hoy);
    final nit = '${c['nit'] ?? ''}';
    final categorias = categoriasCartera(categoriasPorNit, nit);
    final grupos = switch (por) {
      AgrupacionCartera.edad => [(edad, '')],
      AgrupacionCartera.categoria => [
        for (final categoria in categorias) (categoria, ''),
      ],
      AgrupacionCartera.centro => [(centroCartera(c), '')],
      AgrupacionCartera.tercero => [
        ('${c['proveedorNombre'] ?? nit}', categorias.join(', ')),
      ],
    };
    for (final (clave, detalle) in grupos) {
      final fila = filas.putIfAbsent(
        por == AgrupacionCartera.tercero ? nit : clave,
        () => FilaCartera(
          clave,
          detalle: detalle,
          documento: por == AgrupacionCartera.tercero ? nit : null,
        ),
      );
      fila.porEdad[edad] = fila.porEdad[edad]! + saldo;
    }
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
  int entradasRegistradas = 0;
  int reservado = 0;
  int revision = 0;
  String get id => '${concepto['id']}';
  String get tipo => '${concepto['tipo']}';
  bool get activo => concepto['activo'] != false;
  int get ejecutado => ejecutadoManual + ejecutadoPlanillas + entradasRegistradas;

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

  /// Caja neta: entradas menos erogaciones. Negativa si se gasta más.
  int get resultadoPresupuestado => entradasPresupuesto - salidasPresupuesto;
  int get resultadoEjecutado => entradasEjecutado - salidasEjecutado;
}

/// Mismo cálculo del servidor: la firma de Gerencia contabiliza la erogación.
/// En planillas recoge solo las que siguen en el circuito de firma.
ResumenPresupuesto resumenPresupuestoMes({
  required String periodo,
  required List<TesoreriaDato> conceptos,
  required List<TesoreriaDato> presupuesto,
  required List<TesoreriaDato> planillas,
  List<TesoreriaDato> entradas = const [],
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
  for (final e in entradas) {
    final fecha = '${e['fecha'] ?? ''}';
    if (!fecha.startsWith(periodo) || (corte != null && fecha.compareTo(corte) > 0)) continue;
    final f = filas['${e['conceptoId']}'];
    if (f == null || f.tipo != 'entrada') continue;
    f.entradasRegistradas += (e['valorCentavos'] as num?)?.toInt() ?? 0;
  }
  for (final pl in planillas) {
    final estado = estadoPlanilla(pl);
    final ejecutada = const ['aprobada_pago', 'pagada'].contains(estado);
    if (!ejecutada && estado != 'en_firma') continue;
    final fecha = fechaPresupuestalPlanilla(pl);
    if (!fecha.startsWith(periodo)) continue;
    if (corte != null && fecha.compareTo(corte) > 0) continue;
    for (final l in filasTesoreria(pl['lineas'])) {
      final f = filas['${l['conceptoId']}'];
      if (f == null) continue;
      final v = (l['valorCentavos'] as num?)?.toInt() ?? 0;
      if (ejecutada) {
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

/// Suma de varios meses por concepto. Con uno solo es el resumen del mes.
ResumenPresupuesto resumenPresupuestoMeses(
  List<String> periodos,
  ResumenPresupuesto Function(String periodo) resumenMes,
) {
  if (periodos.length == 1) return resumenMes(periodos.single);
  final filas = <String, FilaPresupuesto>{};
  for (final periodo in periodos) {
    for (final f in resumenMes(periodo).filas) {
      filas.putIfAbsent(f.id, () => FilaPresupuesto(f.concepto))
        ..presupuesto += f.presupuesto
        ..ejecutadoManual += f.ejecutadoManual
        ..ejecutadoPlanillas += f.ejecutadoPlanillas
        ..entradasRegistradas += f.entradasRegistradas
        ..reservado += f.reservado;
    }
  }
  return ResumenPresupuesto(
    periodos.join(','),
    filas.values.toList()
      ..sort((a, b) => '${a.concepto['codigo']}'.compareTo('${b.concepto['codigo']}')),
  );
}

typedef PorcionEgreso = ({String nombre, int valor, int? color});

/// Distribución de las erogaciones por concepto, de mayor a menor. Hasta ocho
/// conceptos se ven completos; con más, siete y el resto en OTROS. `color` es la
/// posición por código, para que un concepto no cambie de color al reordenarse.
List<PorcionEgreso> distribucionEgresos(
  Iterable<FilaPresupuesto> salidas,
  int Function(FilaPresupuesto) valor,
) {
  final todas = salidas.toList()
    ..sort((a, b) => '${a.concepto['codigo']}'.compareTo('${b.concepto['codigo']}'));
  final conValor = todas.where((f) => valor(f) > 0).toList()
    ..sort((a, b) => valor(b).compareTo(valor(a)));
  final visibles = conValor.length <= 8 ? conValor : conValor.take(7).toList();
  final orden = todas.length <= 8
      ? todas
      : todas.where(visibles.contains).toList();
  final otros = conValor.skip(visibles.length).fold<int>(0, (s, f) => s + valor(f));
  return [
    for (final f in visibles)
      (
        nombre: '${f.concepto['nombre']}',
        valor: valor(f),
        color: orden.indexOf(f),
      ),
    if (otros > 0) (nombre: 'OTROS', valor: otros, color: null),
  ];
}

/// Meses con presupuesto o planillas, del más reciente al más antiguo.
List<String> periodosConDatos(
  List<TesoreriaDato> presupuesto,
  List<TesoreriaDato> planillas, [
  List<TesoreriaDato> entradas = const [],
]) {
  final s = <String>{
    for (final p in presupuesto) '${p['periodo'] ?? ''}',
    for (final p in planillas) '${p['fecha'] ?? ''}'.padRight(7).substring(0, 7),
    for (final p in planillas) fechaPresupuestalPlanilla(p).padRight(7).substring(0, 7),
    for (final e in entradas) '${e['fecha'] ?? ''}'.padRight(7).substring(0, 7),
  }..removeWhere((p) => !RegExp(r'^\d{4}-\d{2}$').hasMatch(p));
  return s.toList()..sort((a, b) => b.compareTo(a));
}

// ─── Planillas ──────────────────────────────────────────────────────────────

String estadoPlanilla(TesoreriaDato p) =>
    '${p['estadoVisible'] ?? p['estado'] ?? ''}';

String folioPlanilla(TesoreriaDato p) {
  final numero = p['numero'];
  return numero == null ? 'Sin número' : 'N.º $numero';
}

String fechaPresupuestalPlanilla(TesoreriaDato p) {
  final estado = estadoPlanilla(p);
  if (estado == 'aprobada_pago' || estado == 'pagada') {
    final firma = '${p['fechaFirmaGerencia'] ?? ''}';
    if (firma.isNotEmpty) return firma;
    final pago = '${p['fechaPago'] ?? ''}';
    if (estado == 'pagada' && pago.isNotEmpty) return pago;
  }
  return '${p['fecha'] ?? ''}';
}
bool planillaAnulable(String estado) =>
    const ['borrador', 'en_firma', 'rechazada'].contains(estado);

/// Líneas de una planilla agrupadas por tercero, en el orden en que aparecen.
Map<String, List<TesoreriaDato>> lineasPorTercero(TesoreriaDato planilla) {
  final grupos = <String, List<TesoreriaDato>>{};
  for (final l in filasTesoreria(planilla['lineas'])) {
    grupos.putIfAbsent('${l['nit'] ?? ''}', () => []).add(l);
  }
  return grupos;
}

int sumaCentavos(Iterable<TesoreriaDato> filas, [String campo = 'valorCentavos']) =>
    filas.fold(0, (s, f) => s + ((f[campo] as num?)?.toInt() ?? 0));
