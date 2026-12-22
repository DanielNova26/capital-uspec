// Piezas comunes de las pestañas de Tesorería.
//
// `TesoreriaCtx` es lo único que reciben las pestañas: datos de la empresa
// activa, permisos ya resueltos por el servidor y la forma de operar. Así cada
// pestaña se compone distinto en Web y móvil sin repetir reglas.

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../../widgets/paged_list.dart';
import '../../widgets/gd_ui_widgets.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';

/// La cabecera, las bandejas de firmas y la operación comparten la paleta
/// documental. El tema queda limitado a este espacio de trabajo.
ThemeData temaTesoreria(ThemeData base) {
  final scheme = ColorScheme.fromSeed(
    seedColor: GdPalette.accent,
    primary: const Color(0xFF2563EB),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFDBEAFE),
    onPrimaryContainer: const Color(0xFF1E40AF),
    secondaryContainer: const Color(0xFFDBEAFE),
    surface: GdPalette.surface,
    onSurface: GdPalette.primary,
    outline: GdPalette.muted,
    outlineVariant: GdPalette.border,
  );
  final borde = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: GdPalette.background,
    textTheme: base.textTheme.apply(
      bodyColor: GdPalette.primary,
      displayColor: GdPalette.primary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: GdPalette.surface,
      foregroundColor: GdPalette.primary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: scheme.primary,
      unselectedLabelColor: GdPalette.muted,
      indicatorColor: scheme.primary,
      dividerColor: GdPalette.border,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: borde),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: borde,
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: GdPalette.surface,
      selectedColor: scheme.primary.withValues(alpha: 0.12),
      secondarySelectedColor: scheme.primary.withValues(alpha: 0.12),
      checkmarkColor: scheme.primary,
      side: const BorderSide(color: GdPalette.border),
      shape: borde,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: GdPalette.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GdPalette.border),
      ),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: WidgetStatePropertyAll(
        scheme.primary.withValues(alpha: 0.08),
      ),
      headingTextStyle: const TextStyle(
        color: GdPalette.primary,
        fontWeight: FontWeight.w700,
      ),
      dividerThickness: 0.6,
      dataRowMinHeight: 64,
      dataRowMaxHeight: 80,
    ),
  );
}

typedef OperarTesoreria =
    Future<TesoreriaDato> Function(String accion, [TesoreriaDato datos]);

class TesoreriaCtx {
  TesoreriaCtx({
    required this.empresaId,
    required this.data,
    required this.operar,
    required this.recargar,
    this.generarPdfFirma,
  });

  final String empresaId;
  final TesoreriaDato data;
  final OperarTesoreria operar;
  final Future<void> Function() recargar;

  /// Genera el PDF de firma de una planilla y devuelve el id del documento
  /// de firma. Nulo en pruebas o si la persona no puede cargar planillas.
  final Future<String> Function(TesoreriaDato planilla)? generarPdfFirma;

  String get nivel => '${data['nivel'] ?? ''}';
  String get empresaNombre {
    final n = '${data['empresaNombre'] ?? ''}'.trim();
    return n.isEmpty ? empresaId : n;
  }

  bool get puedeOperar => data['puedeOperar'] == true;

  /// Borrar datos (pruebas) es solo de Desarrollo; el servidor lo valida.
  bool get puedeEliminar => data['puedeEliminar'] == true;
  bool get editaPresupuesto => data['puedeEditarPresupuesto'] == true;
  bool get registraEjecutado => data['puedeRegistrarEjecutado'] == true;
  bool get verNumeroCuenta => data['verNumeroCuenta'] == true;
  TesoreriaDato get config =>
      Map<String, dynamic>.from(data['config'] as Map? ?? const {});

  List<TesoreriaDato> filas(String clave) => filasTesoreria(data[clave]);
  List<TesoreriaDato> get terceros => filas('terceros');
  List<TesoreriaDato> get conceptos => filas('conceptos');
  List<TesoreriaDato> get planillas => filas('borradores');
  List<TesoreriaDato> get anticipos => filas('anticipos');
  List<TesoreriaDato> get entradas => filas('entradas');

  /// Saldo de anticipos del tercero que aún no está reservado en planillas.
  int anticipoDisponible(Object? nit) => anticipos
      .where((a) => a['nit'] == '$nit' && a['estado'] != 'anulado')
      .fold(0, (s, a) => s + ((a['disponibleCentavos'] as num?)?.toInt() ?? 0));

  DateTime get hoy =>
      DateTime.tryParse('${data['hoy'] ?? ''}') ?? DateTime.now();
  String get hoyIso => fechaIsoDe(hoy);

  List<String> get bancosEmisores {
    final b = (data['bancosEmisores'] as List?)?.map((e) => '$e').toList();
    return b == null || b.isEmpty
        ? const ['Bancolombia', 'Bogotá', 'BBVA', 'Davivienda']
        : b;
  }

  TesoreriaDato? tercero(Object? documento) =>
      terceros.where((t) => t['documento'] == '$documento').firstOrNull;

  TesoreriaDato? concepto(Object? id) =>
      conceptos.where((c) => c['id'] == id).firstOrNull;

  String nombreConcepto(Object? id) {
    final c = concepto(id);
    return c == null ? 'Sin concepto' : '${c['codigo']} · ${c['nombre']}';
  }

  List<TesoreriaDato> conceptosActivos(String tipo) =>
      conceptos.where((c) => c['tipo'] == tipo && c['activo'] != false).toList()
        ..sort((a, b) => '${a['codigo']}'.compareTo('${b['codigo']}'));

  Map<String, List<String>> get categoriasPorNit => {
    for (final t in terceros)
      '${t['documento']}': {
        for (final categoria in (t['categorias'] as List? ??
            ['${t['categoria'] ?? ''}']))
          if ('$categoria'.trim().isNotEmpty) '$categoria'.trim().toUpperCase(),
      }.toList()..sort(),
  };
}

class FiltroCategoriaCompras extends StatelessWidget {
  const FiltroCategoriaCompras({
    super.key,
    required this.ctx,
    required this.categoria,
    required this.onChanged,
  });

  final TesoreriaCtx ctx;
  final String? categoria;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final opciones = {
      sinCategoriaCartera,
      ...ctx.categoriasPorNit.values.expand((v) => v),
      ?categoria,
    }.toList()..sort();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: DropdownButtonFormField<String>(
        key: ValueKey(categoria),
        initialValue: categoria ?? '',
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Categoría de Compras'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Todas las categorías')),
          for (final opcion in opciones)
            DropdownMenuItem(
              value: opcion,
              child: Text(opcion, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => onChanged(v == '' ? null : v),
      ),
    );
  }
}
/// Borra un dato de prueba (solo Desarrollo) tras confirmarlo.
/// Devuelve true si se eliminó.
Future<bool> eliminarTesoreria(
  BuildContext context,
  TesoreriaCtx ctx, {
  required String tipo,
  required TesoreriaDato datos,
  required String que,
  String detalle = '',
}) async {
  final ok = await confirmarTesoreria(
    context,
    titulo: 'Eliminar $que',
    mensaje:
        'Se borra definitivamente (datos de prueba). $detalle'
        'Queda registro en la bitácora de Tesorería. Esta acción no se deshace.',
    aceptar: 'Eliminar',
    peligro: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    await ctx.operar('eliminar', {'tipo': tipo, ...datos});
    await ctx.recargar();
    if (context.mounted) avisoTesoreria(context, 'Eliminado: $que.');
    return true;
  } catch (e) {
    if (context.mounted) {
      avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    }
    return false;
  }
}

/// Botón de borrar para Desarrollo; no ocupa espacio para los demás.
class BorrarTesoreria extends StatelessWidget {
  const BorrarTesoreria({
    super.key,
    required this.onPressed,
    this.tooltip = 'Eliminar (Desarrollo)',
  });
  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    color: Theme.of(context).colorScheme.error,
    icon: const Icon(Icons.delete_outline),
  );
}

/// Mensaje legible de un error del servidor o de validación local.
String mensajeErrorTesoreria(Object e) => switch (e) {
  FirebaseFunctionsException(:final message) =>
    message ?? 'No se pudo completar la operación.',
  StateError(:final message) => message,
  FormatException(:final message) => message,
  _ => '$e',
};

void avisoTesoreria(
  BuildContext context,
  String mensaje, {
  bool error = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(mensaje),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Ancho lógico disponible, corregido por la escala de texto.
bool anchoAmplio(BoxConstraints c, BuildContext context, [double min = 900]) {
  final escala = MediaQuery.textScalerOf(context).scale(14) / 14;
  return c.maxWidth >= min * escala;
}

/// Ayuda corta detrás de un "?" en vez de párrafos en la pantalla.
class AyudaTesoreria extends StatelessWidget {
  const AyudaTesoreria(this.texto, {super.key, this.titulo = 'Ayuda'});
  final String texto;
  final String titulo;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: titulo,
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    icon: const Icon(Icons.help_outline),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(texto),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendido'),
          ),
        ],
      ),
    ),
  );
}

/// Título de sección con su ayuda y sus acciones a la derecha.
class EncabezadoTesoreria extends StatelessWidget {
  const EncabezadoTesoreria({
    super.key,
    required this.titulo,
    this.ayuda,
    this.acciones = const [],
  });
  final String titulo;
  final String? ayuda;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    alignment: WrapAlignment.spaceBetween,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              titulo,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          if (ayuda != null) AyudaTesoreria(ayuda!, titulo: titulo),
        ],
      ),
      if (acciones.isNotEmpty)
        Wrap(spacing: 8, runSpacing: 8, children: acciones),
    ],
  );
}

class ActualizacionCarteraTesoreria extends StatelessWidget {
  const ActualizacionCarteraTesoreria({super.key, required this.ctx});

  final TesoreriaCtx ctx;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Card(
      color: tema.colorScheme.primaryContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.update, color: tema.colorScheme.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Última actualización de cuentas por pagar', style: tema.textTheme.titleSmall),
                  Text(
                    fechaActualizacionCartera(ctx.data['cuentasActualizadasEn'] as String?),
                    style: tema.textTheme.titleLarge?.copyWith(
                      color: tema.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Indicador de cabecera: título pequeño y valor grande.
class KpiTesoreria extends StatelessWidget {
  const KpiTesoreria({
    super.key,
    required this.titulo,
    required this.valor,
    this.detalle,
    this.avance,
    this.etiquetaAvance = 'ejecutado',
    this.color,
    this.icono,
    this.ancho = 220,
    this.compacto = false,
  });
  final String titulo;
  final String valor;
  final String? detalle;
  final double? avance;
  final String etiquetaAvance;
  final Color? color;
  final IconData? icono;
  final double ancho;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return SizedBox(
      width: ancho,
      child: Card(
        elevation: 0,
        color: c.withValues(alpha: 0.07),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.withValues(alpha: 0.25)),
        ),
        child: Padding(
          padding: EdgeInsets.all(compacto ? 10 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icono != null) ...[
                    Icon(icono, size: 18, color: c),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      titulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  valor,
                  style: (compacto ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.titleLarge)?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: c,
                  ),
                ),
              ),
              if (detalle != null) ...[
                const SizedBox(height: 4),
                Text(
                  detalle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (avance case final porcentaje?) ...[
                const SizedBox(height: 8),
                Text(
                  '${porcentajeIndicadorTesoreria(porcentaje)} $etiquetaAvance',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: c,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: porcentaje.clamp(0.0, 1.0),
                  color: c,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de indicadores que reparte el ancho disponible.
class FilaKpi extends StatelessWidget {
  const FilaKpi(this.hijos, {super.key, this.minimo = 200});
  final List<KpiTesoreria> hijos;
  final double minimo;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final anchoMinimo = MediaQuery.textScalerOf(context).scale(minimo / 10) * 10;
      final porFila = (c.maxWidth / anchoMinimo).floor().clamp(1, hijos.length);
      final ancho = (c.maxWidth - 10 * (porFila - 1)) / porFila;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final k in hijos) SizedBox(width: ancho, child: k),
        ],
      );
    },
  );
}

Color colorEstadoTesoreria(BuildContext context, String estado) =>
    switch (estado) {
      'pendiente' || 'borrador' || 'abierto' => Colors.blue.shade700,
      'reservada' || 'en_firma' || 'enviando' => Colors.orange.shade800,
      'aprobada_pago' || 'enviado' => Colors.green.shade700,
      'pagada' || 'cruzado' => Colors.grey.shade600,
      'rechazada' || 'fallido' => Theme.of(context).colorScheme.error,
      'anulada' || 'sin_correo' => Colors.grey.shade500,
      _ => Theme.of(context).colorScheme.outline,
    };

class EstadoTesoreriaChip extends StatelessWidget {
  const EstadoTesoreriaChip(this.estado, {super.key});
  final String estado;

  @override
  Widget build(BuildContext context) {
    final c = colorEstadoTesoreria(context, estado);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        estadoEtiqueta(estado),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Selector de mes con calendario de 12 meses; nunca se escribe el período.
Future<String?> elegirMesTesoreria(
  BuildContext context,
  String actual, {
  String titulo = 'Selecciona el mes',
}) {
  var anio = int.tryParse(actual.split('-').first) ?? DateTime.now().year;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(titulo),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Año anterior',
                    onPressed: () => setLocal(() => anio--),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '$anio',
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Año siguiente',
                    onPressed: () => setLocal(() => anio++),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.4,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var m = 1; m <= 12; m++)
                    Builder(
                      builder: (_) {
                        final p = '$anio-${m.toString().padLeft(2, '0')}';
                        final sel = p == actual;
                        final child = Text(
                          kMesesTesoreria[m - 1].substring(0, 3).toUpperCase(),
                        );
                        return sel
                            ? FilledButton(
                                onPressed: () => Navigator.pop(ctx, p),
                                child: child,
                              )
                            : OutlinedButton(
                                onPressed: () => Navigator.pop(ctx, p),
                                child: child,
                              );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    ),
  );
}

/// Botón que muestra el mes y abre el calendario de meses.
class BotonMesTesoreria extends StatelessWidget {
  const BotonMesTesoreria({
    super.key,
    required this.periodo,
    required this.onChanged,
  });
  final String periodo;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Mes anterior',
        onPressed: () => onChanged(periodoAnterior(periodo)),
        icon: const Icon(Icons.chevron_left),
      ),
      Flexible(
        child: OutlinedButton.icon(
          onPressed: () async {
            final p = await elegirMesTesoreria(context, periodo);
            if (p != null) onChanged(p);
          },
          icon: const Icon(Icons.calendar_month_outlined),
          label: Text(
            mesLargo(periodo),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Mes siguiente',
        onPressed: () => onChanged(periodoAnterior(periodo, -1)),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// Calendario para una fecha; devuelve `AAAA-MM-DD`.
Future<String?> elegirFechaTesoreria(
  BuildContext context,
  String? actual, {
  DateTime? primera,
  DateTime? ultima,
}) async {
  final inicial = DateTime.tryParse(actual ?? '') ?? DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: inicial,
    firstDate: primera ?? DateTime(2020),
    lastDate: ultima ?? DateTime(DateTime.now().year + 2, 12, 31),
  );
  return d == null ? null : fechaIsoDe(d);
}

/// Diálogo que ocupa toda la pantalla en un teléfono y es una ventana en Web.
Future<T?> mostrarFormularioTesoreria<T>(
  BuildContext context, {
  required String titulo,
  required Widget Function(BuildContext ctx, StateSetter setLocal) cuerpo,
  required List<Widget> Function(BuildContext ctx, StateSetter setLocal)
  acciones,
  double ancho = 560,
}) {
  final compacto = MediaQuery.sizeOf(context).width < 600;
  return showDialog<T>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => compacto
          ? Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(
                  title: Text(titulo),
                  leading: IconButton(
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: cuerpo(ctx, setLocal),
                  ),
                ),
                bottomNavigationBar: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: acciones(ctx, setLocal),
                    ),
                  ),
                ),
              ),
            )
          : AlertDialog(
              title: Text(titulo),
              content: SizedBox(
                width: ancho,
                child: SingleChildScrollView(child: cuerpo(ctx, setLocal)),
              ),
              actions: acciones(ctx, setLocal),
            ),
    ),
  );
}

Future<T?> mostrarDialogoTesoreriaFijo<T>(
  BuildContext context, {
  required String titulo,
  required Widget Function(BuildContext context, StateSetter actualizar)
  encabezado,
  required Widget Function(BuildContext context, StateSetter actualizar)
  contenido,
  required Widget Function(BuildContext context, StateSetter actualizar) pie,
  double ancho = 1100,
}) => showDialog<T>(
  context: context,
  builder: (context) => StatefulBuilder(
    builder: (context, actualizar) {
      final compacta = MediaQuery.sizeOf(context).width < 720;
      final cuerpo = Padding(
        padding: EdgeInsets.all(compacta ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              titulo,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: c.maxHeight * 0.48,
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: encabezado(context, actualizar),
                      ),
                    ),
                    const Divider(height: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: contenido(context, actualizar),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(),
            pie(context, actualizar),
          ],
        ),
      );
      return compacta
          ? Dialog.fullscreen(child: SafeArea(child: cuerpo))
          : Dialog(
              insetPadding: const EdgeInsets.all(24),
              constraints: BoxConstraints(maxWidth: ancho),
              clipBehavior: Clip.antiAlias,
              child: SizedBox.expand(child: cuerpo),
            );
    },
  ),
);

Future<bool> confirmarTesoreria(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String aceptar = 'Confirmar',
  bool peligro = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(mensaje),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            style: peligro
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(aceptar),
          ),
        ],
      ),
    ) ==
    true;

Future<String?> solicitarConfirmacionPagoTesoreria(
  BuildContext context, {
  required String hoyIso,
  required Object? numero,
  required Object? totalCentavos,
}) async {
  final hoy = DateTime.tryParse(hoyIso);
  if (hoy == null) return null;
  final fecha = await elegirFechaTesoreria(context, hoyIso, ultima: hoy);
  if (fecha == null || !context.mounted) return null;
  final ok = await confirmarTesoreria(
    context,
    titulo: 'Confirmar pago',
    mensaje:
        'La planilla N.º $numero por ${copTesoreria(totalCentavos)} queda '
        'pagada el ${fechaCorta(fecha)}. Se actualizan los saldos de sus facturas.',
    aceptar: 'Confirmar pago',
  );
  return ok ? fecha : null;
}

/// Estado vacío corto.
class VacioTesoreria extends StatelessWidget {
  const VacioTesoreria(
    this.texto, {
    super.key,
    this.icono = Icons.inbox_outlined,
  });
  final String texto;
  final IconData icono;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        Icon(icono, size: 40, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 8),
        Text(texto, textAlign: TextAlign.center),
      ],
    ),
  );
}

/// Tabla con scroll horizontal (la barra la pone `AppScrollBehavior`).
Widget tablaHorizontal(PagedDataTable tabla) => LayoutBuilder(
  builder: (context, c) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: PagedDataTable(
        key: tabla.key,
        etiqueta: tabla.etiqueta,
        pageSize: tabla.pageSize,
        minWidth: c.maxWidth - 2,
        tabla: tabla.tabla,
      ),
    ),
  ),
);
