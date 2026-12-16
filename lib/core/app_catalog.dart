// lib/core/app_catalog.dart
//
// Catálogo único de módulos de la plataforma en lenguaje de negocio.
//
// Existe para que Admin y Talento Humano hablen del mismo conjunto de módulos
// sin que cada pantalla mantenga su propia lista. Admin sigue siendo quien
// configura los roles internos de cada módulo (rol de Compras, de
// Interventoría, etapa de firma de Planillas, etc.); este catálogo solo
// describe QUÉ es cada módulo y para qué le sirve a la persona.
//
// Los appId son los IDs canónicos que viven en `TBL_USUARIOS.apps` y en
// `TBL_APPS.appId`. Se escriben literales a propósito: este archivo es núcleo
// y no debe importar pantallas de los módulos para leer sus constantes.

import 'package:flutter/material.dart';

const kMantenimientoAppId = 'mantenimientodashboard';
const kPlaneacionAppId = 'planeaciondashboard';

/// Agrupación con la que se le presenta el catálogo a alguien que no es
/// técnico (Talento Humano). No tiene efecto sobre los permisos.
enum AppCatalogGroup {
  /// Lo que usa casi cualquier colaborador en su día a día.
  diaADia,

  /// Módulos de un área específica (Compras, Nutrición, Rutas…).
  areasOperativas,

  /// Herramientas de gestión y control interno.
  gestion,

  /// Configuración de la plataforma. No lo asigna Talento Humano.
  administracion,
}

extension AppCatalogGroupLabel on AppCatalogGroup {
  String get label => switch (this) {
    AppCatalogGroup.diaADia => 'Día a día',
    AppCatalogGroup.areasOperativas => 'Áreas operativas',
    AppCatalogGroup.gestion => 'Gestión y control',
    AppCatalogGroup.administracion => 'Administración de la plataforma',
  };
}

/// Franja del mapa de procesos en la que se presenta el módulo en el inicio.
///
/// Reunión del 18 sep 2026: Oscar pidió ordenar los módulos como un mapa de
/// procesos en columnas, porque a medida que crecieron "se ven revueltos".
/// El 21 sep mandó el cuadro definitivo: GERENCIAL (Gerencia), MISIONAL
/// (Nutrición, Interventoría, Facturación, Rutas, Visitas), APOYO (Talento
/// Humano, Correspondencia, Planillas, Compras, Correo, Tokens) y MAESTROS
/// (Biblioteca documental). La clasificación es de presentación: no afecta
/// permisos ni accesos. Si se cambia de franja un módulo, se cambia aquí y
/// el inicio lo mueve solo.
enum ProcesoMapa {
  /// Dirección: lo que mide resultados y define el rumbo.
  gerencial,

  /// La razón de ser de la empresa: lo que se entrega al cliente.
  misional,

  /// Lo que sostiene a los demás procesos.
  apoyo,

  /// Referencia documental y configuración de la plataforma.
  maestros,
}

extension ProcesoMapaLabel on ProcesoMapa {
  String get label => switch (this) {
    ProcesoMapa.gerencial => 'Gerencial',
    ProcesoMapa.misional => 'Misional',
    ProcesoMapa.apoyo => 'Apoyo',
    ProcesoMapa.maestros => 'Maestros',
  };

  String get descripcion => switch (this) {
    ProcesoMapa.gerencial => 'Dirección y resultados',
    ProcesoMapa.misional => 'Operación y servicio',
    ProcesoMapa.apoyo => 'Soporte administrativo',
    ProcesoMapa.maestros => 'Documentos y configuración',
  };
}

class AppCatalogEntry {
  /// ID canónico del módulo (el que se guarda en `apps`).
  final String appId;

  /// Nombre corto, el mismo que ve el usuario en la pantalla de inicio.
  final String nombre;

  /// Para qué le sirve a la persona, sin jerga técnica.
  final String paraQueSirve;

  final AppCatalogGroup grupo;

  /// Columna del mapa de procesos en el inicio. Ver [ProcesoMapa].
  final ProcesoMapa proceso;
  final IconData icono;
  final Color color;

  /// Módulos que Talento Humano no debe otorgar por su cuenta porque dan
  /// control sobre la plataforma o sobre datos sensibles de terceros.
  /// Siguen estando disponibles en Admin.
  final bool soloAdmin;

  /// Nota que se muestra en Talento Humano cuando, además del acceso, Admin
  /// debe completar una configuración adicional (rol interno del módulo).
  final String notaRolInterno;

  const AppCatalogEntry({
    required this.appId,
    required this.nombre,
    required this.paraQueSirve,
    required this.grupo,
    required this.proceso,
    required this.icono,
    required this.color,
    this.soloAdmin = false,
    this.notaRolInterno = '',
  });
}

/// Módulos de la plataforma, en el orden en que conviene mostrarlos.
const List<AppCatalogEntry> kAppCatalog = [
  AppCatalogEntry(
    appId: kPlaneacionAppId,
    nombre: 'Planeación',
    paraQueSirve:
        'Raciones, recetas, ciclos de consumo, solicitudes a Compras y despachos a producción.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.calendar_month_outlined,
    color: Color(0xFF0F766E),
    notaRolInterno:
        'Admin asigna Consulta, Planificador, Bodega o Administrador.',
  ),
  AppCatalogEntry(
    appId: 'tareasdashboard',
    nombre: 'Tareas',
    paraQueSirve:
        'Recibir tareas de su jefe, reportar avances y novedades, y ver sus '
        'pendientes del día.',
    grupo: AppCatalogGroup.diaADia,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.task_alt_rounded,
    color: Color(0xFF2563EB),
  ),
  AppCatalogEntry(
    appId: 'comprasdashboard',
    nombre: 'Compras',
    paraQueSirve:
        'Solicitar productos, manejar proveedores y registrar la recepción de '
        'mercancía.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.shopping_bag_rounded,
    color: Color(0xFF2563EB),
    notaRolInterno: 'Admin define si entra como Compras, Bodega o Consultas.',
  ),
  AppCatalogEntry(
    appId: 'nutriciondashboard',
    nombre: 'Nutrición',
    paraQueSirve: 'Minutas, citas y seguimiento nutricional.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.restaurant_menu_rounded,
    color: Color(0xFFEA580C),
  ),
  AppCatalogEntry(
    appId: 'rutasdashboard',
    nombre: 'Rutas',
    paraQueSirve:
        'Programación de rutas, asignación de conductores y evidencia de las '
        'entregas.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.local_shipping_rounded,
    color: Color(0xFF15803D),
    notaRolInterno: 'Admin define si es conductor, coordinador o consulta.',
  ),
  AppCatalogEntry(
    appId: 'interventoriadashboard',
    nombre: 'Interventoría',
    paraQueSirve: 'Visitas, hallazgos, evidencias y actas de interventoría.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.document_scanner_rounded,
    color: Color(0xFF0F766E),
    notaRolInterno: 'Admin define el rol dentro de Interventoría.',
  ),
  AppCatalogEntry(
    appId: kMantenimientoAppId,
    nombre: 'Mantenimiento y Equipos',
    paraQueSirve:
        'Registrar equipos, atender órdenes de trabajo y generar informes por establecimiento.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.build_circle_outlined,
    color: Color(0xFF0E7490),
    soloAdmin: true,
    notaRolInterno: 'La asignación de la app habilita toda la operación.',
  ),
  AppCatalogEntry(
    appId: 'visitasdashboard',
    nombre: 'Visitas',
    paraQueSirve:
        'Visitas de profesionales a los establecimientos: cronograma, formato '
        'por área con evidencia y ubicación, e informe automático.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.fact_check_rounded,
    color: Color(0xFF7C3AED),
    notaRolInterno:
        'El rol dentro de Visitas (jefe, profesional, consulta) se define en '
        'el propio módulo.',
  ),
  AppCatalogEntry(
    appId: 'facturaciondashboard',
    nombre: 'Facturación',
    paraQueSirve: 'Facturación por establecimiento y consolidados de cobro.',
    grupo: AppCatalogGroup.areasOperativas,
    proceso: ProcesoMapa.misional,
    icono: Icons.receipt_long_rounded,
    color: Color(0xFF0369A1),
    notaRolInterno:
        'Admin define el rol y, si aplica, el establecimiento asignado.',
  ),
  AppCatalogEntry(
    appId: 'correodashboard',
    nombre: 'Correo',
    paraQueSirve:
        'Consultar buzones, clasificar mensajes y convertir correos en '
        'correspondencia.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.mark_email_unread_rounded,
    color: Color(0xFF0F766E),
    notaRolInterno:
        'Sin rol asignado la persona entra como Operador. El rol Clasificador '
        'lo asigna Admin.',
  ),
  AppCatalogEntry(
    appId: 'gestiondocumentaldashboard',
    nombre: 'Gestión de Correspondencia',
    paraQueSirve:
        'Radicar la correspondencia que entra y sale, asignar responsables y '
        'controlar tiempos de respuesta.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.markunread_mailbox_rounded,
    color: Color(0xFF0D9488),
    notaRolInterno:
        'El acceso se asigna aquí; el rol operativo se comparte con Correo.',
  ),
  AppCatalogEntry(
    appId: 'bibliotecadocumentaldashboard',
    nombre: 'Biblioteca Documental',
    paraQueSirve:
        'Publicar formatos aprobados, documentos contractuales, normas y '
        'documentos radicados con control de versiones.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.maestros,
    icono: Icons.local_library_rounded,
    color: Color(0xFF2563A6),
    notaRolInterno:
        'Admin define si es redactor, revisor, aprobador o firmante.',
  ),
  AppCatalogEntry(
    appId: 'planillaspagodashboard',
    nombre: 'Tesorería',
    paraQueSirve:
        'Terceros y datos de pago, conceptos, presupuesto mensual, cuentas por pagar por edades, planillas de pago con firma de Auditoría y Gerencia, y avisos de pago por correo.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.request_quote_rounded,
    color: Color(0xFFB45309),
    notaRolInterno:
        'Admin define la etapa de firma. El presupuesto solo lo modifican Gerencia y Desarrollo.',
  ),
  AppCatalogEntry(
    appId: 'talentohumanodashboard',
    nombre: 'Talento Humano',
    paraQueSirve:
        'Hojas de vida, estructura de la empresa, contrataciones y procesos '
        'del personal.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.groups_rounded,
    color: Color(0xFF4F46E5),
  ),
  AppCatalogEntry(
    appId: 'biometricodashboard',
    nombre: 'Biométrico',
    paraQueSirve:
        'Conectar lectores de huella, organizar turnos, controlar asistencia y aprobar horas extras.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.fingerprint,
    color: Color(0xFF0F766E),
    notaRolInterno:
        'Consulta, Gestión de asistencia y Administrador; roles propios por empresa.',
  ),
  AppCatalogEntry(
    appId: 'gerenciadashboard',
    nombre: 'Gerencia',
    paraQueSirve: 'Indicadores y seguimiento gerencial de la operación.',
    grupo: AppCatalogGroup.gestion,
    proceso: ProcesoMapa.gerencial,
    icono: Icons.query_stats_rounded,
    color: Color(0xFF7C3AED),
  ),
  AppCatalogEntry(
    appId: 'tokensdiandashboard',
    nombre: 'Tokens DIAN',
    paraQueSirve:
        'Consulta de tokens y correos de facturación electrónica de la DIAN.',
    grupo: AppCatalogGroup.administracion,
    proceso: ProcesoMapa.apoyo,
    icono: Icons.vpn_key_rounded,
    color: Color(0xFF0E7490),
    soloAdmin: true,
  ),
  AppCatalogEntry(
    appId: 'admindashboard',
    nombre: 'Administración',
    paraQueSirve:
        'Configuración de la plataforma, empresas, usuarios y permisos.',
    grupo: AppCatalogGroup.administracion,
    proceso: ProcesoMapa.maestros,
    icono: Icons.admin_panel_settings_rounded,
    color: Color(0xFF475569),
    soloAdmin: true,
  ),
];

/// Servicios transversales que NO son módulos y por lo tanto no se asignan:
/// todo el personal los tiene por definición. Se listan para poder explicarlo
/// en pantalla y para que ninguna pantalla los trate como app opcional.
class AlwaysOnService {
  final String nombre;
  final String paraQueSirve;
  final IconData icono;

  const AlwaysOnService({
    required this.nombre,
    required this.paraQueSirve,
    required this.icono,
  });
}

const List<AlwaysOnService> kAlwaysOnServices = [
  AlwaysOnService(
    nombre: 'Notificaciones',
    paraQueSirve:
        'Avisos de la empresa, de Talento Humano y de los módulos que use.',
    icono: Icons.notifications_active_rounded,
  ),
  AlwaysOnService(
    nombre: 'Calendario',
    paraQueSirve: 'Agenda personal con sus citas y compromisos.',
    icono: Icons.calendar_month_rounded,
  ),
];

AppCatalogEntry? appCatalogEntryFor(String? appId) {
  final target = (appId ?? '').trim().toLowerCase();
  if (target.isEmpty) return null;
  for (final entry in kAppCatalog) {
    if (entry.appId == target) return entry;
  }
  return null;
}

/// Catálogo que Talento Humano puede administrar (sin los módulos de Admin).
List<AppCatalogEntry> appCatalogParaTalentoHumano() =>
    kAppCatalog.where((entry) => !entry.soloAdmin).toList();

/// Franja del mapa de procesos de un módulo. Lo que no esté en el catálogo
/// cae en apoyo para no desaparecer del inicio.
ProcesoMapa procesoDeApp(String? appId) =>
    appCatalogEntryFor(appId)?.proceso ?? ProcesoMapa.apoyo;
