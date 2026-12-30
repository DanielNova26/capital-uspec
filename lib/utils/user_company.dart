import 'package:flutter/foundation.dart';

/// Las cuentas de acceso de socios no forman parte del personal operativo.
/// Esta marca filtra directorios; no revoca la sesión ni los permisos.
bool visibleEnPersonal(Map<String, dynamic> usuario) =>
    usuario['visibleEnPersonal'] != false && usuario['tipoCuenta'] != 'socio';

/// Mapa canónico de IDs cortos → IDs completos.
/// Úsalo para migración de datos en Firestore.
/// Si un módulo nuevo adopta el sufijo 'dashboard', se agrega aquí.
const Map<String, String> kAppIdNormalizationMap = {
  'tareas': 'tareasdashboard',
  'compras': 'comprasdashboard',
  'planeacion': 'planeaciondashboard',
  'correo': 'correodashboard',
  'admin': 'admindashboard',
  'talento': 'talentohumanodashboard',
  'biometrico': 'biometricodashboard',
  'talentohumano': 'talentohumanodashboard',
  'gestiondocumental': 'gestiondocumentaldashboard',
  'biblioteca': 'bibliotecadocumentaldashboard',
  'bibliotecadocumental': 'bibliotecadocumentaldashboard',
  'planillas': 'planillaspagodashboard',
  'planillaspago': 'planillaspagodashboard',
  'nutricion': 'nutriciondashboard',
  'gerencia': 'gerenciadashboard',
  'interventoria': 'interventoriadashboard',
  'mantenimiento': 'mantenimientodashboard',
  'facturacion': 'facturaciondashboard',
  'rutas': 'rutasdashboard',
  'visitas': 'visitasdashboard',
  'tokens': 'tokensdiandashboard',
  'tokensdian': 'tokensdiandashboard',
};

/// Normaliza una lista de app IDs cortos a su forma canónica completa.
/// Devuelve el nuevo listado (deduplicado, lowercase) y si hubo algún cambio.
({List<String> ids, bool changed}) normalizeAppIdList(List<String> rawApps) {
  final result = <String>[];
  final seen = <String>{};
  bool changed = false;

  for (final raw in rawApps) {
    final norm = normalizeAppId(raw);
    if (norm == null) {
      changed = true;
      continue;
    }
    final canonical = kAppIdNormalizationMap[norm] ?? norm;
    if (canonical != norm) changed = true;
    if (seen.add(canonical)) {
      result.add(canonical);
    } else {
      changed = true;
    }
  }

  return (ids: result, changed: changed);
}

String? normalizeEmpresaId(String? empresaId) {
  final normalized = empresaId?.trim();
  if (normalized == null || normalized.isEmpty) return null;
  return normalized;
}

String? normalizeAppId(String? appId) {
  final normalized = appId?.trim().toLowerCase();
  if (normalized == null || normalized.isEmpty) return null;
  return normalized;
}

String _canonicalAppId(String appId) {
  final mapped = kAppIdNormalizationMap[appId] ?? appId;
  if (mapped.endsWith('dashboard')) {
    final short = mapped.substring(0, mapped.length - 'dashboard'.length);
    if (short.isNotEmpty) return short;
  }
  return mapped;
}

bool appIdsEquivalent(String? rawA, String? rawB) {
  final a = normalizeAppId(rawA);
  final b = normalizeAppId(rawB);
  if (a == null || b == null) return false;
  if (a == b) return true;
  return _canonicalAppId(a) == _canonicalAppId(b);
}

/// Una lista guardada en la ficha, o vacía si el campo trae otra cosa. Un
/// `as List` aquí lanzaba con un dato viejo (un mapa o un texto) de CUALQUIER
/// empresa de la persona, y como [planearAppsPorEmpresa] recorre todas, el
/// cambio de rol fallaba en una empresa por un dato de otra.
Iterable<dynamic> _lista(Object? raw) =>
    raw is Iterable && raw is! String ? raw : const [];

List<String> extractUserEmpresaIds(Map<String, dynamic> data) {
  final ordered = <String>[];
  final seen = <String>{};

  void addCandidate(String? raw) {
    final id = normalizeEmpresaId(raw);
    if (id == null || !seen.add(id)) return;
    ordered.add(id);
  }

  for (final empresa in _lista(data['empresas'])) {
    addCandidate(empresa?.toString());
  }

  final detalle = data['empresasDetalle'];
  if (detalle is Map) {
    for (final key in detalle.keys) {
      addCandidate(key.toString());
    }
  }

  if (ordered.isEmpty) {
    addCandidate(data['empresaId']?.toString());
  }

  return ordered;
}

/// Marca que dice que los módulos de la persona ya están escritos empresa
/// por empresa (`empresasDetalle.{empresa}.apps`).
///
/// Antes cada empresa sumaba a su lista la lista general `apps`, y esa lista
/// general la reescribía quien guardara módulos en CUALQUIER empresa (Talento
/// Humano la dejaba igual a la última empresa editada). Resultado: un módulo
/// dado en una razón social aparecía también en la otra. Con la marca, cada
/// empresa ve solo su lista. La marca la ponen los que guardan módulos (ver
/// [planearAppsPorEmpresa]) después de congelar la lista de cada empresa, así
/// que nadie pierde un acceso por el cambio de regla.
const String kCampoAppsPorEmpresa = 'appsPorEmpresa';

bool appsPorEmpresa(Map<String, dynamic> data) =>
    data[kCampoAppsPorEmpresa] == true;

List<String> _appsDeLista(Object? raw) {
  final out = <String>[];
  final seen = <String>{};
  if (raw is! Iterable || raw is String) return out;
  for (final app in raw) {
    final id = normalizeAppId(app?.toString());
    if (id != null && seen.add(id)) out.add(id);
  }
  return out;
}

/// Lista de módulos escrita en el bloque de la empresa; null si la empresa
/// no tiene lista propia.
List<String>? appsPropiasDeEmpresa(
  Map<String, dynamic> data,
  String? empresaId,
) {
  final raw = getUserCompanyDetail(data, empresaId)?['apps'];
  return raw is List ? _appsDeLista(raw) : null;
}

List<String> extractUserApps(Map<String, dynamic> data, {String? empresaId}) {
  // Módulos por empresa: la lista de la empresa y nada más. Sin lista propia,
  // la general solo vale en la empresa principal.
  if (appsPorEmpresa(data)) {
    final propias = appsPropiasDeEmpresa(data, empresaId);
    if (propias != null) return propias;
    return raizEsDeEmpresa(data, empresaId)
        ? _appsDeLista(data['apps'])
        : <String>[];
  }

  final ordered = <String>[];
  final seen = <String>{};

  void addCandidate(String? raw) {
    final appId = normalizeAppId(raw);
    if (appId == null || !seen.add(appId)) return;
    ordered.add(appId);
  }

  // Compatibilidad (personas sin [kCampoAppsPorEmpresa]): muchas cuentas
  // antiguas guardan la asignación de módulos en `apps` global y las
  // multiempresa también en `empresasDetalle[empresaId].apps`; se combinan
  // para no ocultar módulos existentes (por ejemplo Rutas). Esta suma es la
  // que dejaba pasar módulos de una empresa a otra: desaparece cuando se
  // fijan los módulos por empresa.
  for (final app in _lista(data['apps'])) {
    addCandidate(app?.toString());
  }

  final detail = getUserCompanyDetail(data, empresaId);
  for (final app in _lista(detail?['apps'])) {
    addCandidate(app?.toString());
  }

  return ordered;
}

/// Módulos que la persona ve en [empresaId] solo porque están en la lista
/// general, que es de otra empresa. Vacío si ya tiene los módulos por empresa
/// o si [empresaId] es su principal.
List<String> appsHeredadasEnEmpresa(
  Map<String, dynamic> data,
  String? empresaId,
) {
  if (appsPorEmpresa(data) || raizEsDeEmpresa(data, empresaId)) {
    return const <String>[];
  }
  final propias = appsPropiasDeEmpresa(data, empresaId) ?? const <String>[];
  return [
    for (final app in _appsDeLista(data['apps']))
      if (!propias.any((p) => appIdsEquivalent(p, app))) app,
  ];
}

/// Módulos de cada empresa de una persona, listos para escribirse.
class AppsPorEmpresaPlan {
  /// Lista completa de cada empresa (ids canónicos, ordenados).
  final Map<String, List<String>> porEmpresa;

  /// Lista general: lo que tienen TODAS sus empresas. Solo la leen versiones
  /// anteriores de la app, que la suman a cada empresa; siendo la
  /// intersección, no le pasa a ninguna empresa un módulo de otra.
  final List<String> raiz;

  const AppsPorEmpresaPlan({required this.porEmpresa, required this.raiz});

  /// Para `update()`: rutas con punto, no toca el resto de cada bloque.
  Map<String, dynamic> comoRutas() => {
    for (final e in porEmpresa.entries)
      'empresasDetalle.${e.key}.apps': e.value,
    'apps': raiz,
    kCampoAppsPorEmpresa: true,
  };

  /// Para `set(merge: true)`, que no interpreta los puntos.
  Map<String, dynamic> comoAnidado() => {
    'empresasDetalle': {
      for (final e in porEmpresa.entries) e.key: {'apps': e.value},
    },
    'apps': raiz,
    kCampoAppsPorEmpresa: true,
  };
}

/// Planea guardar los módulos de una persona empresa por empresa.
///
/// [cambios] trae la nueva lista de las empresas que se están editando. Las
/// demás empresas quedan con lo que la persona ve HOY en ellas (se congelan),
/// así un cambio en una empresa nunca le quita ni le da módulos en otra. Con
/// [quitarHeredadas], lo que una empresa solo veía por la lista general de
/// otra empresa ([appsHeredadasEnEmpresa]) no se congela.
AppsPorEmpresaPlan planearAppsPorEmpresa(
  Map<String, dynamic> data, {
  Map<String, Iterable<String>> cambios = const {},
  bool quitarHeredadas = false,
}) {
  final empresas = <String>{
    ...extractUserEmpresaIds(data),
    for (final e in cambios.keys)
      if (normalizeEmpresaId(e) != null) normalizeEmpresaId(e)!,
  };
  final porEmpresa = <String, List<String>>{};
  for (final e in empresas) {
    Iterable<String> lista;
    if (cambios.containsKey(e)) {
      lista = cambios[e]!;
    } else {
      final heredadas = quitarHeredadas
          ? appsHeredadasEnEmpresa(data, e)
          : const <String>[];
      lista = extractUserApps(
        data,
        empresaId: e,
      ).where((app) => !heredadas.any((h) => appIdsEquivalent(h, app)));
    }
    porEmpresa[e] = normalizeAppIdList(lista.toList()).ids..sort();
  }

  if (porEmpresa.isEmpty) {
    // Sin empresas no hay nada que repartir: la lista general queda igual.
    return AppsPorEmpresaPlan(
      porEmpresa: const {},
      raiz: normalizeAppIdList(_appsDeLista(data['apps'])).ids..sort(),
    );
  }
  Set<String>? interseccion;
  for (final lista in porEmpresa.values) {
    interseccion = interseccion == null
        ? {...lista}
        : interseccion.intersection(lista.toSet());
  }
  return AppsPorEmpresaPlan(
    porEmpresa: porEmpresa,
    raiz: (interseccion ?? <String>{}).toList()..sort(),
  );
}

String resolveGlobalRole(Map<String, dynamic> data) {
  return normalizeRoleKey(
    (data['roleKey'] ?? data['role'] ?? data['rol'] ?? '').toString(),
  );
}

String normalizeRoleKey(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
}

String resolveScopedRoleKey(Map<String, dynamic> data, {String? empresaId}) {
  final detail = getUserCompanyDetail(data, empresaId);
  final scopedKey = normalizeRoleKey(
    (detail?['roleKey'] ?? detail?['role_key'] ?? '').toString(),
  );
  if (scopedKey.isNotEmpty) return scopedKey;

  final scopedRoleId = (detail?['roleId'] ?? '').toString().trim();
  if (scopedRoleId.isNotEmpty) {
    final prefix = '${(empresaId ?? '').trim()}_';
    return normalizeRoleKey(
      prefix.length > 1 && scopedRoleId.startsWith(prefix)
          ? scopedRoleId.substring(prefix.length)
          : scopedRoleId,
    );
  }
  return raizEsDeEmpresa(data, empresaId) ? resolveGlobalRole(data) : '';
}

String resolveScopedRoleName(Map<String, dynamic> data, {String? empresaId}) {
  final detail = getUserCompanyDetail(data, empresaId);
  for (final value in [
    detail?['roleNombre'],
    detail?['roleName'],
    if (raizEsDeEmpresa(data, empresaId)) data['roleNombre'],
    if (raizEsDeEmpresa(data, empresaId)) data['roleName'],
  ]) {
    final text = (value ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return resolveScopedRoleKey(data, empresaId: empresaId);
}

bool isDeveloperUser(Map<String, dynamic> data, {String? empresaId}) {
  final key = resolveScopedRoleKey(data, empresaId: empresaId);
  if (key == 'desarrollador' || key == 'developer') return true;
  // El desarrollador de raíz conserva el alcance técnico global que tienen
  // las reglas; los demás perfiles no se heredan en empresas secundarias.
  final globalKey = resolveGlobalRole(data);
  if (globalKey == 'desarrollador' || globalKey == 'developer') return true;

  final detail = getUserCompanyDetail(data, empresaId);
  final roleId = (detail?['roleId'] ?? data['roleId'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  return roleId.endsWith('_desarrollador') || roleId.endsWith('_developer');
}

bool userHasApp(Map<String, dynamic> data, String? appId, {String? empresaId}) {
  final target = normalizeAppId(appId);
  if (target == null) return false;
  // "No opera en To-Do" (Talento Humano) neutraliza todo módulo en esa
  // empresa, aunque la lista conserve alguno (ver [soloTalentoHumanoEn]).
  if (soloTalentoHumanoEn(data, empresaId)) return false;
  final assigned = extractUserApps(
    data,
    empresaId: empresaId,
  ).any((candidate) => appIdsEquivalent(candidate, target));
  if (assigned) return true;

  // Compatibilidad de la separación de Planillas de Pago: antes de ser un
  // módulo independiente, el acceso se expresaba únicamente con rolPlanillas.
  // Así quienes ya operaban el flujo conservan acceso sin una migración
  // destructiva; las asignaciones nuevas usan el appId independiente.
  if (appIdsEquivalent(target, 'planillaspagodashboard')) {
    final detail = getUserCompanyDetail(data, empresaId);
    // Los roles nuevos ya conceden la app explícita. La compatibilidad es
    // solo para asignaciones históricas, y no restituye una app retirada.
    if ((detail?['rolPlanillasId'] ?? '').toString().trim().isNotEmpty) {
      return false;
    }
    final rawRole = detail?.containsKey('rolPlanillas') == true
        ? detail!['rolPlanillas']
        : raizEsDeEmpresa(data, empresaId)
        ? data['rolPlanillas']
        : null;
    return (rawRole ?? '').toString().trim().isNotEmpty;
  }

  // Compatibilidad durante la separación de Biblioteca y Correspondencia:
  // antes ambas vivían bajo gestiondocumentaldashboard. Quien ya tenía ese
  // módulo y un rol documental conserva Biblioteca hasta que Admin termine de
  // asignar el nuevo appId de forma explícita.
  if (appIdsEquivalent(target, 'bibliotecadocumentaldashboard')) {
    final apps = extractUserApps(data, empresaId: empresaId);
    final hadCombinedModule = apps.any(
      (candidate) => appIdsEquivalent(candidate, 'gestiondocumentaldashboard'),
    );
    final detail = getUserCompanyDetail(data, empresaId);
    final rawRole = detail?.containsKey('rolDocumental') == true
        ? detail!['rolDocumental']
        : raizEsDeEmpresa(data, empresaId)
        ? data['rolDocumental']
        : null;
    final rolDocumental = (rawRole ?? '').toString().trim();
    return hadCombinedModule && rolDocumental.isNotEmpty;
  }
  return false;
}

/// Empresas en las que la persona puede entrar: sus membresías menos las
/// apagadas por un traslado (`empresasDetalle.{empresa}.activo: false`) y
/// menos aquellas donde Talento Humano la inhabilitó.
///
/// Una empresa apagada se queda en `empresas` para conservar lo que la
/// persona registró allí, pero ya no se ofrece al iniciar sesión ni al
/// cambiar de empresa: quien pasó "solo a la nueva" no debe seguir entrando
/// a la antigua. Un inhabilitado no entra a esa empresa hasta que lo
/// habiliten; si lo está en todas, la lista queda vacía y no entra a la app
/// (ver [motivoAccesoBloqueado]). Si todas están apagadas por traslado,
/// tampoco se reactiva ninguna por defecto.
///
/// Espejo en el servidor: `functions/src/acceso.ts`.
List<String> empresasSeleccionables(Map<String, dynamic> data) {
  return [
    for (final e in extractUserEmpresaIds(data))
      if (personaHabilitadaEn(data, e)) e,
  ];
}

/// Mensaje para quien tiene la cuenta inhabilitada.
const String kMensajeCuentaInhabilitada =
    'Tu usuario está inhabilitado. Comunícate con Talento Humano o con el '
    'administrador para que te habiliten de nuevo.';

/// Mensaje para quien está inhabilitado en todas sus empresas.
const String kMensajeInhabilitadoEnEmpresas =
    'Estás inhabilitado en tu empresa. Comunícate con Talento Humano para '
    'que te habiliten de nuevo.';

/// Por qué la persona NO puede entrar a la app; null si puede.
///
/// Regla: un inhabilitado no entra hasta que lo habiliten otra vez. Vale la
/// cuenta apagada en Administración (`activo: false` o un `estado` global
/// distinto de activo) y la inhabilitación de Talento Humano en todas sus
/// empresas. Si queda habilitado en alguna, entra solo a esa.
///
/// La aplican el servidor al iniciar sesión (`functions/src/acceso.ts`),
/// la reanudación de sesión y el vigilante de la sesión abierta.
String? motivoAccesoBloqueado(Map<String, dynamic> usuario) {
  if (cuentaInhabilitada(usuario)) return kMensajeCuentaInhabilitada;
  if (extractUserEmpresaIds(usuario).isNotEmpty &&
      empresasSeleccionables(usuario).isEmpty) {
    return kMensajeInhabilitadoEnEmpresas;
  }
  return null;
}

String? resolveValidEmpresaId({
  required Map<String, dynamic> data,
  String? selectedEmpresaId,
  String? preferredEmpresaId,
}) {
  // Una sesión guardada en una empresa que después se apagó cae a una que
  // siga abierta.
  final allowedIds = empresasSeleccionables(data);
  if (allowedIds.isEmpty) return null;

  final selected = normalizeEmpresaId(selectedEmpresaId);
  if (selected != null && allowedIds.contains(selected)) {
    return selected;
  }

  final preferred = normalizeEmpresaId(preferredEmpresaId);
  if (preferred != null && allowedIds.contains(preferred)) {
    return preferred;
  }

  return allowedIds.first;
}

Map<String, dynamic>? getUserCompanyDetail(
  Map<String, dynamic> data,
  String? empresaId,
) {
  final target = (empresaId ?? '').trim();
  if (target.isEmpty) return null;

  final detalle = data['empresasDetalle'];
  if (detalle is! Map) return null;

  final raw = detalle[target];
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
}

/// Campos del PUESTO de una persona: área, cargo, centros y jefe. Dependen
/// de la empresa, a diferencia del nombre, la foto o el correo.
///
/// Una misma cédula puede ser Auxiliar de cocina en una razón social y
/// Coordinadora en otra. La raíz del documento es la copia de la empresa
/// principal, así que estos campos solo se leen de la raíz cuando la empresa
/// que se mira ES la principal (ver [raizEsDeEmpresa]). Leerlos de la raíz
/// para cualquier empresa era lo que hacía salir a la persona con el cargo de
/// otra empresa.
const Set<String> kCamposPuesto = {
  'areaId',
  'area_id',
  'area',
  'areaNombre',
  'area_nombre',
  'departamento',
  'departamentoId',
  'departamento_id',
  'departamentoNombre',
  'cargoId',
  'cargo_id',
  'cargo',
  'cargoNombre',
  'cargo_nombre',
  'puesto',
  'centroId',
  'centro_id',
  'centro',
  'centroCodigo',
  'centro_codigo',
  'centroCostos',
  'centro_costos',
  'centro_costos_nombre',
  'centro_nombre',
  'centrosOperacionIds',
  'centrosOperacionNombres',
  'centroOperacionId',
  'centroOperacion',
  'centrosTrabajoIds',
  'centrosTrabajoNombres',
  'centroTrabajoId',
  'centroTrabajo',
  'jefeId',
  'jefe_id',
  'jefe_uid',
  'jefeNombre',
  'jefe_nombre',
  'cargoJefe',
  'jefe_directo',
  'jefe_directo_id',
  'jefeDirectoId',
  'managerId',
  'supervisorId',
  'jefe_cargo',
  'jefe_cargo_desc',
  'gruposInterventoria',
};

/// ¿Los datos raíz del documento pertenecen a [empresaId]?
///
/// La raíz es la copia de la empresa principal (`empresaId` raíz). Sin
/// principal escrita, vale si la persona tiene una única empresa, o ninguna
/// (registro antiguo: la raíz es lo único que hay). Es el mismo criterio de
/// Interventoría (`puedeUsarDatosRaizInterventoria`).
bool raizEsDeEmpresa(Map<String, dynamic> data, String? empresaId) {
  final empresa = normalizeEmpresaId(empresaId);
  if (empresa == null) return true;
  final principal = normalizeEmpresaId(data['empresaId']?.toString());
  if (principal != null) return principal == empresa;
  final empresas = extractUserEmpresaIds(data);
  if (empresas.isEmpty) return true;
  return empresas.length == 1 && empresas.single == empresa;
}

/// ¿Se puede leer [key] de la raíz para [empresaId]?
bool _raizSirve(Map<String, dynamic> data, String? empresaId, String key) =>
    !kCamposPuesto.contains(key) || raizEsDeEmpresa(data, empresaId);

/// Combina un registro global con el bloque específico de la empresa activa.
///
/// Los valores de `empresasDetalle[empresaId]` tienen prioridad y los campos
/// globales se conservan como respaldo para datos legacy, SALVO los del
/// puesto ([kCamposPuesto]) cuando la raíz es de otra empresa: esos se quitan
/// para que la persona no aparezca en esta empresa con el cargo de la otra.
Map<String, dynamic> mergeCompanyScopedData(
  Map<String, dynamic> data,
  String? empresaId,
) {
  final detail = getUserCompanyDetail(data, empresaId);
  final base = Map<String, dynamic>.from(data);
  if (!raizEsDeEmpresa(data, empresaId)) {
    base.removeWhere((key, _) => kCamposPuesto.contains(key));
  }
  return detail == null
      ? base
      : {
          ...base,
          ...detail,
          // Este mapa ya está particionado por empresa y tiene una única fuente
          // en la raíz de Estructura. No aceptar una copia dentro del detalle.
          if (base.containsKey('segundoJefePorEmpresa') ||
              detail.containsKey('segundoJefePorEmpresa'))
            'segundoJefePorEmpresa': base['segundoJefePorEmpresa'],
        };
}

dynamic getScopedField(
  Map<String, dynamic> data,
  String? empresaId,
  String key,
  String fallbackKey,
) {
  final detail = getUserCompanyDetail(data, empresaId);
  if (detail != null && detail.containsKey(key)) {
    final value = detail[key];
    if (value != null) return value;
  }
  if (data.containsKey(fallbackKey) &&
      _raizSirve(data, empresaId, fallbackKey)) {
    return data[fallbackKey];
  }
  return null;
}

String resolveScopedString(
  Map<String, dynamic> data,
  String? empresaId,
  String key,
  String fallbackKey,
) {
  final value = getScopedField(data, empresaId, key, fallbackKey);
  return (value ?? '').toString();
}

String resolveScopedStringWithFallbacks(
  Map<String, dynamic> data,
  String? empresaId,
  List<String> scopedKeys,
  List<String> fallbackKeys,
) {
  for (final key in scopedKeys) {
    final value = getScopedField(data, empresaId, key, key);
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }

  for (final key in fallbackKeys) {
    if (!_raizSirve(data, empresaId, key)) continue;
    final value = data[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }

  return '';
}

void debugScopedLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

bool userBelongsToEmpresa(Map<String, dynamic> data, String? empresaId) {
  final target = normalizeEmpresaId(empresaId);
  if (target == null) return false;
  return extractUserEmpresaIds(data).contains(target);
}

bool hasExplicitEmpresaScope(Map<String, dynamic> data) {
  if (normalizeEmpresaId(data['empresaId']?.toString()) != null) return true;

  for (final empresa in _lista(data['empresas'])) {
    if (normalizeEmpresaId(empresa?.toString()) != null) {
      return true;
    }
  }

  final detalle = data['empresasDetalle'];
  if (detalle is Map) {
    for (final key in detalle.keys) {
      if (normalizeEmpresaId(key.toString()) != null) {
        return true;
      }
    }
  }

  return false;
}

bool matchesEmpresaScope(
  Map<String, dynamic> data,
  String? empresaId, {
  bool allowLegacyWithoutEmpresa = true,
}) {
  final target = normalizeEmpresaId(empresaId);
  if (target == null) {
    return allowLegacyWithoutEmpresa;
  }

  if (userBelongsToEmpresa(data, target)) {
    return true;
  }

  if (allowLegacyWithoutEmpresa && !hasExplicitEmpresaScope(data)) {
    return true;
  }

  return false;
}

/// Estado laboral con el que Talento Humano marca a una persona en una empresa.
const String kEstadoPersonaActivo = 'activo';
const String kEstadoPersonaInactivo = 'inactivo';

/// Indica si una persona sigue vinculada (activa) dentro de [empresaId].
///
/// Talento Humano inhabilita por empresa, no de forma global
/// (`PersonnelStatusService.changeStatus`), y cada colección guarda ese estado
/// con un nombre distinto:
///   * `TBL_USUARIOS`            → `empresasDetalle.{empresaId}.estadoLaboral`
///   * `TBL_ESTRUCTURA_ORGANIZACIONAL` → `empresasDetalle.{empresaId}.estado`
///     (y el `estado` raíz cuando el documento es de esa misma empresa)
/// Por eso mirar solo el `estado` raíz deja pasar a los retirados: ese campo
/// controla el inicio de sesión, no la vinculación laboral.
///
/// El bloque de la empresa manda sobre el valor raíz: una cédula puede estar
/// retirada en una empresa y vigente en otra. Si la empresa no dice nada se
/// usa el estado global, y un `estado` vacío se considera activo (igual que en
/// AuthGate). `activo: false` —el interruptor de Admin— siempre inhabilita.
bool isPersonaActivaEnEmpresa(Map<String, dynamic> data, String? empresaId) {
  if (data['activo'] == false) return false;
  final empresa = normalizeEmpresaId(empresaId);
  if (empresa != null && personaInhabilitadaEn(data, empresa)) return false;

  final detail = getUserCompanyDetail(data, empresaId);
  if (detail != null) {
    if (detail['activo'] == false) return false;
    for (final key in const ['estadoLaboral', 'estado']) {
      final value = (detail[key] ?? '').toString().trim().toLowerCase();
      if (value.isEmpty) continue;
      return value != kEstadoPersonaInactivo;
    }
  }

  final global = (data['estado'] ?? '').toString().trim().toLowerCase();
  return global.isEmpty || global == kEstadoPersonaActivo || global == 'active';
}

/// La cuenta está apagada para toda la app: el interruptor global de
/// Administración (`activo: false`) o un `estado` global distinto de activo.
bool cuentaInhabilitada(Map<String, dynamic> usuario) {
  if (usuario['activo'] == false) return true;
  // Mismo criterio que el servidor (`functions/src/acceso.ts`): `estado` o,
  // en registros viejos, `status`; "active" también vale.
  String texto(Object? v) => (v ?? '').toString().trim().toLowerCase();
  final estado = texto(usuario['estado']);
  final global = estado.isNotEmpty ? estado : texto(usuario['status']);
  return global.isNotEmpty &&
      global != kEstadoPersonaActivo &&
      global != 'active';
}

/// Para TBL_USUARIOS: exige cuenta habilitada y vínculo vigente en la empresa.
/// La pertenencia se valida por separado. La estructura organizacional sigue
/// usando [isPersonaActivaEnEmpresa], pues su estado raíz es de la principal.
bool personaHabilitadaEn(
  Map<String, dynamic> data,
  String? empresaId, {
  Map<String, dynamic>? estructura,
}) {
  if (cuentaInhabilitada(data)) return false;
  final empresa = normalizeEmpresaId(empresaId);
  if (empresa == null) return true;
  return getUserCompanyDetail(data, empresa)?['activo'] != false &&
      !personaInhabilitadaEn(data, empresa, estructura: estructura);
}

bool _estadoInactivo(Map<String, dynamic>? bloque) {
  if (bloque == null) return false;
  for (final key in const ['estadoLaboral', 'estado']) {
    final value = (bloque[key] ?? '').toString().trim().toLowerCase();
    if (value.isEmpty) continue;
    return value == kEstadoPersonaInactivo;
  }
  return false;
}

/// ¿Talento Humano inhabilitó a la persona en [empresaId]?
///
/// Inhabilitar (`PersonnelStatusService.changeStatus`) escribe el estado en
/// `TBL_USUARIOS` (`empresasDetalle.{empresa}.estadoLaboral`) y en
/// `TBL_ESTRUCTURA_ORGANIZACIONAL`, que es lo que lista Talento Humano. Basta
/// con que uno de los dos diga inactivo. En la estructura también vale el
/// campo literal con punto que dejó una versión anterior: es la última
/// decisión que tomó Talento Humano.
///
/// No es lo mismo que una empresa apagada por un traslado: esa no es un
/// retiro.
bool personaInhabilitadaEn(
  Map<String, dynamic> usuario,
  String empresaId, {
  Map<String, dynamic>? estructura,
}) {
  final bloqueUsuario = getUserCompanyDetail(usuario, empresaId);
  final estadoCanonico = const [
    'estadoLaboral',
    'estado',
  ].any((campo) => (bloqueUsuario?[campo] ?? '').toString().trim().isNotEmpty);
  if (estadoCanonico) {
    if (_estadoInactivo(bloqueUsuario)) return true;
  } else {
    // Compatibilidad sin pisar un estado canónico, incluida la reactivación.
    final historico = {
      for (final campo in const ['estadoLaboral', 'estado'])
        campo: usuario['empresasDetalle.$empresaId.$campo'],
    };
    if (_estadoInactivo(historico)) return true;
    final hayHistorico = historico.values.any(
      (v) => (v ?? '').toString().trim().isNotEmpty,
    );
    if (!hayHistorico &&
        raizEsDeEmpresa(usuario, empresaId) &&
        _estadoInactivo({'estadoLaboral': usuario['estadoLaboral']})) {
      return true;
    }
  }
  if (estructura == null) return false;
  final literal = (estructura['empresasDetalle.$empresaId.estado'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  if (literal.isNotEmpty) return literal == kEstadoPersonaInactivo;
  final propio = getUserCompanyDetail(estructura, empresaId);
  final tieneEstadoPropio = const [
    'estadoLaboral',
    'estado',
  ].any((campo) => (propio?[campo] ?? '').toString().trim().isNotEmpty);
  final bloque = tieneEstadoPropio
      ? propio
      : (raizEsDeEmpresa(estructura, empresaId) &&
                extractUserEmpresaIds(estructura).isNotEmpty
            ? estructura
            : null);
  return _estadoInactivo(bloque);
}

/// Marca con la que Talento Humano saca a alguien de los desplegables de
/// asignación **sin retirarlo**.
///
/// Nace de un problema real: el personal administrativo (Talento Humano,
/// contabilidad) y quien no usa computador seguían apareciendo como candidatos
/// a subsanar un hallazgo o recibir una tarea, y cada asignación equivocada
/// cuesta un reproceso. No es lo mismo que estar inactivo
/// ([isPersonaActivaEnEmpresa]): la persona sigue vinculada, entra a la app y
/// aparece en el organigrama; simplemente no es a quien se le asigna trabajo
/// operativo.
const String kCampoRecibeAsignaciones = 'recibeAsignaciones';

/// Lee la marca en un mapa de Firestore. `null` = el dato no está escrito.
///
/// Se acepta tanto el booleano como las cadenas que llegan de importaciones de
/// Excel ('true'/'false', 'si'/'no'), porque el maestro de cargos se carga por
/// ahí y un `'false'` de texto es `true` para Dart.
bool? _marcaRecibeAsignaciones(Map<String, dynamic>? source) {
  if (source == null) return null;
  final raw = source[kCampoRecibeAsignaciones];
  if (raw == null) return null;
  if (raw is bool) return raw;
  final text = raw.toString().trim().toLowerCase();
  if (text.isEmpty) return null;
  if (const {'false', 'no', '0', 'n'}.contains(text)) return false;
  if (const {'true', 'si', 'sí', '1', 's'}.contains(text)) return true;
  return null;
}

/// Indica si a esta persona se le pueden asignar tareas operativas.
///
/// Orden de decisión, del más específico al más general:
///   1. la marca de la persona en la empresa activa (`empresasDetalle`),
///   2. la marca de la persona a nivel global (cuentas de una sola empresa),
///   3. [marcaDelCargo] — lo que diga `TBL_CARGOS.recibeAsignaciones`,
///   4. `true`.
///
/// El valor por defecto es afirmativo a propósito: nadie desaparece de los
/// desplegables hasta que alguien lo decida explícitamente, así que activar
/// esta función no puede dejar un módulo sin candidatos.
bool recibeAsignacionesEnEmpresa(
  Map<String, dynamic> data,
  String? empresaId, {
  bool? marcaDelCargo,
}) {
  // "No opera en To-Do": nunca recibe tareas en esa empresa.
  if (soloTalentoHumanoEn(data, empresaId)) return false;
  final propia =
      _marcaRecibeAsignaciones(getUserCompanyDetail(data, empresaId)) ??
      _marcaRecibeAsignaciones(data);
  if (propia != null) return propia;
  return marcaDelCargo ?? true;
}

/// Marca de Talento Humano: la persona **no opera en To-Do** en esta empresa
/// (documento "Tareas - octubre 04 de 2026": auxiliares de servicios
/// generales, auxiliares de procesos). Solo entra para su hoja de vida y los
/// trámites de Talento Humano que le llegan como avisos.
///
/// Efectos, por empresa:
///  - no aparece para recibir ni para reasignarle tareas
///    ([recibeAsignacionesEnEmpresa]);
///  - no ve ni abre módulos aunque conserve alguno asignado ([userHasApp] y
///    el Home), porque una marca así debe neutralizar el acceso efectivo;
///  - sigue vinculada: no es un retiro ([isPersonaActivaEnEmpresa]).
///
/// Vive en `empresasDetalle.{empresa}.soloTalentoHumano`; la raíz solo
/// cuenta para la empresa principal.
const String kCampoSoloTalentoHumano = 'soloTalentoHumano';

bool soloTalentoHumanoEn(Map<String, dynamic> data, String? empresaId) {
  bool? leer(Object? raw) {
    if (raw == null) return null;
    if (raw is bool) return raw;
    final text = raw.toString().trim().toLowerCase();
    if (const {'true', 'si', 'sí', '1'}.contains(text)) return true;
    if (const {'false', 'no', '0'}.contains(text)) return false;
    return null;
  }

  final propia = leer(
    getUserCompanyDetail(data, empresaId)?[kCampoSoloTalentoHumano],
  );
  if (propia != null) return propia;
  if ((empresaId ?? '').trim().isNotEmpty &&
      !raizEsDeEmpresa(data, empresaId)) {
    return false;
  }
  return leer(data[kCampoSoloTalentoHumano]) ?? false;
}

/// Igual que [recibeAsignacionesEnEmpresa] pero leyendo la marca del cargo
/// desde el documento de `TBL_CARGOS`. Se separa para que quien ya tiene el
/// mapa del cargo no tenga que interpretarlo dos veces.
bool cargoRecibeAsignaciones(Map<String, dynamic> cargo) =>
    _marcaRecibeAsignaciones(cargo) ?? true;

/// Una persona es asignable si sigue vinculada **y** no está marcada como
/// fuera del flujo operativo. Es el filtro que deben usar los desplegables de
/// "¿a quién le asigno esto?".
bool esPersonaAsignable(
  Map<String, dynamic> data,
  String? empresaId, {
  bool? marcaDelCargo,
}) =>
    isPersonaActivaEnEmpresa(data, empresaId) &&
    recibeAsignacionesEnEmpresa(data, empresaId, marcaDelCargo: marcaDelCargo);

/// Marca del cargo en `TBL_CARGOS`: ¿los grupos de Interventoría de la persona
/// le suman sedes? Un coordinador o un director atienden todo un grupo; un
/// administrador es de una sola sede y su cobertura sale de sus centros
/// propios. Sin marca escrita, manda el nombre del cargo
/// ([cargoUsaGruposPorDefecto]).
const String kCampoCoberturaPorGrupo = 'coberturaPorGrupo';

/// Valor por defecto según el nombre del cargo: los "administrador" (por sede)
/// no usan grupos; el resto sí.
bool cargoUsaGruposPorDefecto(String nombreCargo) =>
    !nombreCargo.toLowerCase().contains('administrador');

/// ¿El cargo suma las sedes de los grupos de la persona? Lee la marca del
/// documento del cargo (acepta booleano o texto de Excel) y, si no está,
/// decide por el nombre.
bool cargoUsaCoberturaPorGrupo(
  Map<String, dynamic> cargo, {
  String nombre = '',
}) {
  final raw = cargo[kCampoCoberturaPorGrupo];
  if (raw is bool) return raw;
  final text = (raw ?? '').toString().trim().toLowerCase();
  if (const {'false', 'no', '0', 'n'}.contains(text)) return false;
  if (const {'true', 'si', 'sí', '1', 's'}.contains(text)) return true;
  final nombreCargo = nombre.isNotEmpty
      ? nombre
      : (cargo['nombre'] ?? cargo['cargoId'] ?? '').toString();
  return cargoUsaGruposPorDefecto(nombreCargo);
}

/// Marca por persona en `empresasDetalle.{empresa}` (y en la raíz de la
/// empresa principal): atiende TODAS las sedes en Interventoría (tesorero,
/// director de operaciones, abogado…). Una persona con titular de sede propio
/// en un hallazgo siempre va primero; la global responde cuando no lo hay.
const String kCampoCoberturaGlobal = 'coberturaGlobalInterventoria';

/// Lee la marca (booleano o texto de Excel). Sin dato = false.
bool coberturaGlobalDe(Object? raw) {
  if (raw is bool) return raw;
  final text = (raw ?? '').toString().trim().toLowerCase();
  return const {'true', 'si', 'sí', '1', 's'}.contains(text);
}
