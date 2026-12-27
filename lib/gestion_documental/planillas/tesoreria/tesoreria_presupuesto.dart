// Presupuesto mensual: se edita en la celda, como en una hoja de cálculo.
//
// Ejecutado incluye entradas y erogaciones aprobadas por Gerencia.
// En planillas muestra las erogaciones en trámite de firma. Con varios meses
// los valores se suman y no se editan.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:file_saver/file_saver.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';
import 'tesoreria_excel.dart';
import 'tesoreria_movimientos.dart';

/// Valor en pesos que se edita al tocarlo. Enter o salir de la celda guarda;
/// Escape cancela.
class CeldaMonedaTesoreria extends StatefulWidget {
  const CeldaMonedaTesoreria({
    super.key,
    required this.centavos,
    required this.editable,
    required this.onGuardar,
    this.valorEdicion,
    this.ayudaEdicion,
    this.tooltip,
    this.negrita = false,
    this.color,
    this.onVerDetalle,
  });

  final int centavos;
  final bool editable;
  final Future<void> Function(int centavos) onGuardar;

  /// Lo que se edita, si difiere de lo que se muestra (ej.: solo el manual).
  final int? valorEdicion;
  final String? ayudaEdicion;
  final String? tooltip;
  final bool negrita;
  final Color? color;
  final VoidCallback? onVerDetalle;

  @override
  State<CeldaMonedaTesoreria> createState() => _CeldaMonedaTesoreriaState();
}

class _CeldaMonedaTesoreriaState extends State<CeldaMonedaTesoreria> {
  final _control = TextEditingController();
  final _foco = FocusNode();
  var _editando = false;
  var _guardando = false;

  @override
  void initState() {
    super.initState();
    _foco.addListener(() {
      if (!_foco.hasFocus && _editando) _guardar();
    });
  }

  @override
  void dispose() {
    _control.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _empezar() {
    final v = widget.valorEdicion ?? widget.centavos;
    _control.text = v == 0
        ? ''
        : NumberFormat(v % 100 == 0 ? '#,##0' : '#,##0.00', 'es_CO').format(v / 100);
    _control.selection = TextSelection(baseOffset: 0, extentOffset: _control.text.length);
    setState(() => _editando = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _foco.requestFocus());
  }

  void _cancelar() => setState(() => _editando = false);

  Future<void> _guardar() async {
    if (_guardando || !_editando) return;
    final v = centavosDesdeTexto(_control.text);
    if (v == null) {
      avisoTesoreria(context, 'Escribe un valor en pesos, por ejemplo 1.250.000', error: true);
      setState(() => _editando = false);
      return;
    }
    if (v == (widget.valorEdicion ?? widget.centavos)) {
      setState(() => _editando = false);
      return;
    }
    setState(() => _guardando = true);
    try {
      await widget.onGuardar(v);
    } catch (e) {
      if (mounted) avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _guardando = false;
          _editando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(
      fontWeight: widget.negrita ? FontWeight.w800 : FontWeight.w500,
      color: widget.color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (_editando) {
      return SizedBox(
        width: 145,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _cancelar,
          },
          child: TextField(
            controller: _control,
            focusNode: _foco,
            enabled: !_guardando,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: formatoPesosTesoreria,
            decoration: InputDecoration(
              isDense: true,
              prefixText: r'$ ',
              helperText: widget.ayudaEdicion,
              helperMaxLines: 2,
              suffixIcon: _guardando
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
            onSubmitted: (_) => _guardar(),
          ),
        ),
      );
    }
    final texto = Text(copTesoreria(widget.centavos), style: estilo);
    final contenido = widget.editable || widget.onVerDetalle != null
        ? InkWell(
            onTap: widget.onVerDetalle ?? _empezar,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
                    style: BorderStyle.solid,
                  ),
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                texto,
                if (widget.editable && widget.onVerDetalle != null)
                  IconButton(onPressed: _empezar, visualDensity: VisualDensity.compact,
                    iconSize: 16, tooltip: 'Editar ajuste manual', icon: const Icon(Icons.edit_outlined)),
              ]),
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: texto,
          );
    return widget.tooltip == null
        ? contenido
        : Tooltip(message: widget.tooltip!, child: contenido);
  }
}

class PresupuestoTab extends StatefulWidget {
  const PresupuestoTab({super.key, required this.ctx});
  final TesoreriaCtx ctx;

  @override
  State<PresupuestoTab> createState() => _PresupuestoTabState();
}

class _PresupuestoTabState extends State<PresupuestoTab> {
  var _exportando = false;
  late var _periodos = [periodoDe(widget.ctx.hoy)];

  bool get _unMes => _periodos.length == 1;

  /// Cambios ya guardados que aún no llegan en una recarga completa.
  final _parches = <String, TesoreriaDato>{};
  final _paginas = <String, int>{};

  TesoreriaCtx get ctx => widget.ctx;

  List<TesoreriaDato> get _presupuesto {
    final filas = {
      for (final p in ctx.filas('presupuesto'))
        '${p['conceptoId']}|${p['periodo']}': Map<String, dynamic>.from(p),
    };
    for (final e in _parches.entries) {
      final actual = filas[e.key];
      final revActual = (actual?['revision'] as num?)?.toInt() ?? 0;
      if ((e.value['revision'] as int) > revActual) {
        filas[e.key] = {...?actual, ...e.value};
      }
    }
    return filas.values.toList();
  }

  ResumenPresupuesto _resumen(String periodo) => resumenPresupuestoMes(
    periodo: periodo,
    conceptos: ctx.conceptos,
    presupuesto: _presupuesto,
    planillas: ctx.planillas,
    entradas: ctx.entradas,
    corte: ctx.hoyIso,
  );

  Future<void> _guardar(FilaPresupuesto f, String campo, int valor) async {
    final periodo = _periodos.single;
    final accion = campo == 'valorCentavos' ? 'guardarPresupuesto' : 'guardarEjecutado';
    try {
      final r = await ctx.operar(accion, {
        'conceptoId': f.id,
        'periodo': periodo,
        'valorCentavos': valor,
        'revision': f.revision,
      });
      final clave = '${f.id}|$periodo';
      setState(() {
        _parches[clave] = {
          ...?_parches[clave],
          'conceptoId': f.id,
          'periodo': periodo,
          if (campo == 'valorCentavos') 'valorCentavos': valor,
          if (campo == 'ejecutadoCentavos') 'ejecutadoCentavos': valor,
          'revision': (r['revision'] as num?)?.toInt() ?? f.revision + 1,
        };
      });
    } catch (e) {
      if (mensajeErrorTesoreria(e).contains('Otra persona')) {
        await ctx.recargar();
      }
      rethrow;
    }
  }

  List<MovimientoPresupuesto> get _movimientos => movimientosPresupuesto(
    periodos: _periodos, conceptos: ctx.conceptos, presupuesto: _presupuesto,
    entradas: ctx.entradas, planillas: ctx.planillas, corte: ctx.hoyIso,
  );

  Future<void> _excel(ResumenPresupuesto resumen) async {
    if (_exportando) return;
    setState(() => _exportando = true);
    try {
      await FileSaver.instance.saveFile(
        name: 'presupuesto_ingresos_egresos_${_periodos.join('_')}',
        bytes: informePresupuestoTesoreria(resumen: resumen, movimientos: _movimientos, periodos: _periodos),
        fileExtension: 'xlsx', mimeType: MimeType.microsoftExcel,
      );
    } catch (e) {
      if (mounted) avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  Future<void> _verDetalle(FilaPresupuesto f, {bool soloReserva = false}) async {
    final filas = _movimientos.where((m) =>
      (f.id.isEmpty ? m.tipo == f.tipo : m.conceptoId == f.id) && m.reservado == soloReserva).toList();
    final total = filas.fold<int>(0, (s,m) => s + m.valorCentavos);
    await mostrarDialogoTesoreriaFijo<void>(
      context,
      titulo: '${f.concepto['codigo'] ?? ''} ${f.concepto['nombre']}'.trim(),
      encabezado: (dctx, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(periodosTexto(_periodos)),
        Text('${soloReserva ? 'En firma' : 'Ejecutado'} · ${copTesoreria(total)}',
          style: Theme.of(dctx).textTheme.titleLarge),
      ]),
      contenido: (dctx, _) => filas.isEmpty
        ? const VacioTesoreria('No hay movimientos en este rubro para los meses seleccionados.')
        : PagedListSection<MovimientoPresupuesto>(items: filas, etiqueta: 'movimientos', barraArriba: true,
          itemBuilder: (context,m,_) => Card(child: Padding(padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
                Text('${m.fechaTexto} · ${m.origen}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(copTesoreria(m.valorCentavos), style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
              if (m.referencia.isNotEmpty) Text(m.referencia),
              if (m.detalle.isNotEmpty) Text(m.detalle),
              Text(m.estado, style: Theme.of(context).textTheme.bodySmall),
            ])))),
      pie: (dctx, _) => Align(alignment: Alignment.centerRight,
        child: TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('Cerrar'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = resumenPresupuestoMeses(_periodos, _resumen);
    final actual = periodoDe(ctx.hoy);
    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        // La tabla gerencial necesita más ancho que el resto de la pantalla.
        final tabla = anchoAmplio(c, context, 1050);
        final resultadoP = r.resultadoPresupuestado;
        final resultadoE = r.resultadoEjecutado;
        final disponible = r.salidasPresupuesto - r.salidasEjecutado - r.salidasReservado;
        return ListView(
          padding: EdgeInsets.all(amplia ? 24 : 16),
          children: [
            EncabezadoTesoreria(
              titulo: 'Presupuesto mensual',
              ayuda:
                  'Toca un valor para editarlo; Enter o salir de la celda guarda '
                  'y Escape cancela. El presupuesto lo editan Gerencia autorizada '
                  'y Desarrollo. Las planillas cuentan como ejecutadas desde la '
                  'firma de Gerencia. Los Recibos de caja y los ajustes '
                  'manuales también se reflejan en su mes. "En planillas" suma las '
                  'que siguen en trámite: aún no es pago. Caja neta es entradas menos '
                  'erogaciones. Al elegir varios meses los valores se suman; para '
                  'editar, vuelve a un solo mes. Cada día a las 8:00 a. m. se envía '
                  'por WhatsApp el estado del mes con corte al día anterior, si '
                  'Desarrollo lo activó en Admin.',
              acciones: [
                OutlinedButton.icon(onPressed: _exportando ? null : () => _excel(r),
                  icon: const Icon(Icons.download_outlined), label: Text(_exportando ? 'Generando…' : 'Excel')),
                BotonMesTesoreria(
                  periodos: _periodos,
                  onChanged: (p) => setState(() => _periodos = p),
                ),
                if (ctx.puedeEliminar &&
                    _unMes &&
                    _presupuesto.any((p) => p['periodo'] == _periodos.single))
                  BorrarTesoreria(
                    tooltip: 'Eliminar los valores de este mes (Desarrollo)',
                    onPressed: () async {
                      final periodo = _periodos.single;
                      final ok = await eliminarTesoreria(
                        context,
                        ctx,
                        tipo: 'presupuesto',
                        datos: {'periodo': periodo},
                        que: 'el presupuesto de ${mesLargo(periodo)}',
                        detalle:
                            'Se borran el presupuesto y el ejecutado manual de todos los '
                            'conceptos del mes; las planillas no cambian. ',
                      );
                      if (ok && mounted) {
                        setState(() => _parches.removeWhere((k, _) => k.endsWith('|$periodo')));
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              !_unMes
                  ? 'Suma de ${_periodos.length} meses · ejecutado al ${fechaCorta(ctx.hoyIso)}'
                  : _periodos.single == actual
                  ? 'Mes en curso · ejecutado al ${fechaCorta(ctx.hoyIso)}'
                  : _periodos.single.compareTo(actual) < 0
                  ? 'Mes cerrado · presupuesto y ejecución final'
                  : 'Mes futuro · presupuesto planeado',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilaKpi([
              KpiTesoreria(
                titulo: 'Entradas presupuestadas',
                valor: copTesoreria(r.entradasPresupuesto),
                detalle: 'Ejecutado ${copTesoreria(r.entradasEjecutado)}',
                avance: r.entradasPresupuesto > 0
                    ? r.entradasEjecutado / r.entradasPresupuesto
                    : null,
                compacto: true,
                icono: Icons.south_west,
                color: colorPresupuesto(context),
              ),
              KpiTesoreria(
                titulo: 'Erogaciones presupuestadas',
                valor: copTesoreria(r.salidasPresupuesto),
                detalle: 'Ejecutado ${copTesoreria(r.salidasEjecutado)}',
                avance: r.salidasPresupuesto > 0
                    ? r.salidasEjecutado / r.salidasPresupuesto
                    : null,
                compacto: true,
                icono: Icons.north_east,
                color: colorEjecutado(context),
              ),
              KpiTesoreria(
                titulo: 'En planillas · disponible',
                valor: copTesoreria(r.salidasReservado),
                detalle: 'Disponible ${copTesoreria(disponible)}',
                compacto: true,
                icono: Icons.playlist_add_check,
                color: colorReservado(context),
              ),
              KpiTesoreria(
                titulo: 'Caja neta ejecutada',
                valor: copTesoreria(resultadoE),
                detalle: 'Caja neta presupuestada ${copTesoreria(resultadoP)}',
                compacto: true,
                icono: resultadoE >= 0 ? Icons.trending_up : Icons.trending_down,
                color: resultadoE >= 0 ? colorBueno(context) : colorCritico(context),
              ),
            ], minimo: 170),
            const SizedBox(height: 12),
            if (amplia)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _tarjeta('Presupuesto y ejecución', GraficoPresupuestoMes(r))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _tarjeta('Distribución de erogaciones', GraficoDistribucionEgresos(r)),
                  ),
                ],
              )
            else ...[
              _tarjeta('Presupuesto y ejecución', GraficoPresupuestoMes(r)),
              const SizedBox(height: 12),
              _tarjeta('Distribución de erogaciones', GraficoDistribucionEgresos(r)),
            ],
            const SizedBox(height: 12),
            if (r.filas.isEmpty)
              const VacioTesoreria(
                'Crea los conceptos de entrada y salida para armar el presupuesto.',
                icono: Icons.category_outlined,
              )
            else
              Card(
                child: Padding(
                  padding: EdgeInsets.all(tabla ? 16 : 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (tabla) const _CabeceraTabla(),
                      _grupo('ENTRADAS', r.entradas.toList(), tabla),
                      const SizedBox(height: 12),
                      _grupo('EROGACIONES', r.salidas.toList(), tabla),
                      const Divider(thickness: 2, height: 24),
                      _FilaResultado(
                        presupuestado: resultadoP,
                        ejecutado: resultadoE,
                        amplia: tabla,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            _historial(),
          ],
        );
      },
    );
  }

  Widget _tarjeta(String titulo, Widget contenido) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$titulo · ${periodosTexto(_periodos)}',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          contenido,
        ],
      ),
    ),
  );

  Widget _grupo(
    String titulo,
    List<FilaPresupuesto> filas,
    bool amplia,
  ) {
    final pagina = _paginas[titulo] ?? 0;
    final visibles = pageOf(filas, pagina);
    int suma(int Function(FilaPresupuesto) v) => filas.fold(0, (s, f) => s + v(f));
    final total = FilaPresupuesto({'id': '', 'tipo': titulo == 'ENTRADAS' ? 'entrada' : 'salida', 'nombre': 'TOTAL $titulo'})
      ..presupuesto = suma((f) => f.presupuesto)
      ..ejecutadoManual = suma((f) => f.ejecutadoManual)
      ..ejecutadoPlanillas = suma((f) => f.ejecutadoPlanillas)
      ..entradasRegistradas = suma((f) => f.entradasRegistradas)
      ..reservado = suma((f) => f.reservado);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(
            titulo,
            style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 0.5),
          ),
        ),
        if (filas.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Sin conceptos activos.'),
          ),
        for (final f in visibles)
          amplia ? _filaAmplia(f) : _filaCompacta(f),
        if (filas.length > kPageSize)
          PagerBar(
            total: filas.length,
            page: pagina,
            etiqueta: 'conceptos',
            onPageChanged: (p) => setState(() => _paginas[titulo] = p),
          ),
        amplia ? _filaAmplia(total, esTotal: true) : _filaCompacta(total, esTotal: true),
      ],
    );
  }

  bool _editaPresupuesto(FilaPresupuesto f) =>
      _unMes && ctx.editaPresupuesto && f.activo;
  bool _editaEjecutado(FilaPresupuesto f) =>
      _unMes && ctx.registraEjecutado && f.activo;

  String _detalleEjecutado(FilaPresupuesto f) {
    final detalle = f.tipo == 'entrada'
        ? 'Recibos de caja ${copTesoreria(f.entradasRegistradas)}'
        : 'Planillas firmadas por Gerencia ${copTesoreria(f.ejecutadoPlanillas)}';
    return '$detalle · Ajuste manual ${copTesoreria(f.ejecutadoManual)}';
  }

  Widget _celdaPresupuesto(FilaPresupuesto f, bool esTotal) => CeldaMonedaTesoreria(
    key: ValueKey('p_${f.id}_${_periodos.join()}'),
    centavos: f.presupuesto,
    negrita: esTotal,
    editable: !esTotal && _editaPresupuesto(f),
    onGuardar: (v) => _guardar(f, 'valorCentavos', v),
  );

  Widget _celdaEjecutado(FilaPresupuesto f, bool esTotal) => CeldaMonedaTesoreria(
    key: ValueKey('e_${f.id}_${_periodos.join()}'),
    centavos: f.ejecutado,
    valorEdicion: f.ejecutadoManual,
    ayudaEdicion: 'Ajuste manual del mes',
    tooltip: _detalleEjecutado(f),
    negrita: esTotal,
    editable: !esTotal && _editaEjecutado(f),
    onVerDetalle: () => _verDetalle(f),
    onGuardar: (v) => _guardar(f, 'ejecutadoCentavos', v),
  );

  Widget _falta(FilaPresupuesto f, bool esTotal) => Text(
    copTesoreria(f.falta),
    style: TextStyle(
      fontWeight: esTotal ? FontWeight.w800 : FontWeight.w500,
      color: f.falta < 0 ? colorCritico(context) : null,
    ),
  );

  Widget _filaAmplia(FilaPresupuesto f, {bool esTotal = false}) {
    final nombre = esTotal
        ? '${f.concepto['nombre']}'
        : '${f.concepto['codigo']} · ${f.concepto['nombre']}${f.activo ? '' : ' (inactivo)'}';
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor,
            width: esTotal ? 1.5 : 0.5,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              nombre,
              style: TextStyle(
                fontWeight: esTotal ? FontWeight.w800 : FontWeight.w500,
                color: f.activo || esTotal ? null : Colors.grey,
              ),
            ),
          ),
          _Col(child: _celdaPresupuesto(f, esTotal)),
          _Col(child: _celdaEjecutado(f, esTotal)),
          _Col(
            child: InkWell(onTap: f.tipo == 'entrada' ? null : () => _verDetalle(f, soloReserva: true), child: Text(
              f.tipo == 'entrada' ? '' : copTesoreria(f.reservado),
              style: TextStyle(fontWeight: esTotal ? FontWeight.w800 : null),
            )),
          ),
          _Col(child: _falta(f, esTotal)),
          SizedBox(
            width: 140,
            child: Align(
              alignment: Alignment.centerRight,
              child: AvanceTesoreria(f.porcentaje, ancho: 128),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filaCompacta(FilaPresupuesto f, {bool esTotal = false}) {
    final nombre = esTotal
        ? '${f.concepto['nombre']}'
        : '${f.concepto['codigo']} · ${f.concepto['nombre']}';
    // Todas las filas usan las mismas columnas y en el mismo orden; así los
    // valores quedan alineados entre conceptos.
    Widget par(String etiqueta, Widget valor) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: Theme.of(context).textTheme.labelSmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: valor,
          ),
        ],
      ),
    );
    Widget texto(Widget hijo) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: hijo,
    );
    final pares = [
      par('Presupuesto', _celdaPresupuesto(f, esTotal)),
      par('Ejecutado', _celdaEjecutado(f, esTotal)),
      par(
        'En planillas',
        texto(Text(
          f.tipo == 'entrada' ? '—' : copTesoreria(f.reservado),
          style: TextStyle(fontWeight: esTotal ? FontWeight.w800 : null),
        )),
      ),
      par('Falta', texto(_falta(f, esTotal))),
    ];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: esTotal
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : Theme.of(context).colorScheme.surfaceContainerLow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            nombre,
            style: TextStyle(
              fontWeight: esTotal ? FontWeight.w900 : FontWeight.w700,
              color: f.activo || esTotal ? null : Colors.grey,
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, c) {
              Widget fila(Iterable<Widget> hijos) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [...hijos],
              );
              return anchoAmplio(c, context, 560)
                  ? fila(pares)
                  : Column(
                      spacing: 6,
                      children: [fila(pares.take(2)), fila(pares.skip(2))],
                    );
            },
          ),
          const SizedBox(height: 6),
          AvanceTesoreria(f.porcentaje, ancho: double.infinity),
        ],
      ),
    );
  }

  Widget _historial() {
    final actual = periodoDe(ctx.hoy);
    final periodos = periodosConDatos(_presupuesto, ctx.planillas, ctx.entradas)
        .where((p) => !_periodos.contains(p))
        .toList();
    if (periodos.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Otros meses',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            PagedListSection<String>(
              items: periodos,
              etiqueta: 'meses',
              separator: const Divider(height: 1),
              itemBuilder: (context, p, _) {
                final r = _resumen(p);
                final sinEjecucion =
                    r.entradasEjecutado == 0 && r.salidasEjecutado == 0;
                final res = sinEjecucion
                    ? r.resultadoPresupuestado
                    : r.resultadoEjecutado;
                final color = res >= 0 ? colorBueno(context) : colorCritico(context);
                return InkWell(
                  onTap: () => setState(() => _periodos = [p]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          p == actual
                              ? Icons.today
                              : p.compareTo(actual) < 0
                              ? Icons.history
                              : Icons.event_outlined,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(mesLargo(p), style: Theme.of(context).textTheme.titleMedium),
                              Text(
                                'Erogaciones ${copTesoreria(r.salidasEjecutado)} de '
                                '${copTesoreria(r.salidasPresupuesto)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    res >= 0 ? Icons.trending_up : Icons.trending_down,
                                    size: 18,
                                    color: color,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Caja neta ${sinEjecucion ? 'presupuestada' : 'ejecutada'} '
                                      '${copTesoreria(res)}',
                                      style: TextStyle(fontWeight: FontWeight.w700, color: color),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Col extends StatelessWidget {
  const _Col({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 150,
    child: Align(
      alignment: Alignment.centerRight,
      child: FittedBox(fit: BoxFit.scaleDown, child: child),
    ),
  );
}

class _CabeceraTabla extends StatelessWidget {
  const _CabeceraTabla();

  @override
  Widget build(BuildContext context) {
    const estilo = TextStyle(fontWeight: FontWeight.w800, fontSize: 12);
    Widget col(String t) => _Col(child: Text(t, style: estilo));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          const Expanded(child: Text('CONCEPTO', style: estilo)),
          col('PRESUPUESTO'),
          col('EJECUTADO'),
          col('EN PLANILLAS'),
          col('FALTA'),
          const SizedBox(
            width: 140,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text('% EJECUCIÓN', style: estilo),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaResultado extends StatelessWidget {
  const _FilaResultado({
    required this.presupuestado,
    required this.ejecutado,
    required this.amplia,
  });
  final int presupuestado;
  final int ejecutado;
  final bool amplia;

  @override
  Widget build(BuildContext context) {
    Widget valor(int v) {
      final color = v >= 0 ? colorBueno(context) : colorCritico(context);
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              v >= 0 ? Icons.trending_up : Icons.trending_down,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              copTesoreria(v),
              style: TextStyle(fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      );
    }

    const titulo = Text(
      'CAJA NETA (ENTRADAS − EROGACIONES)',
      style: TextStyle(fontWeight: FontWeight.w900),
    );
    if (!amplia) {
      Widget par(String etiqueta, int v) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta, style: Theme.of(context).textTheme.labelSmall),
            valor(v),
          ],
        ),
      );
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            titulo,
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                par('Caja neta presupuestada', presupuestado),
                par('Caja neta ejecutada', ejecutado),
              ],
            ),
          ],
        ),
      );
    }
    // Mismas columnas de la tabla: presupuesto y ejecutado.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const Expanded(child: titulo),
          _Col(child: valor(presupuestado)),
          _Col(child: valor(ejecutado)),
          const SizedBox(width: 150 * 2 + 140),
        ],
      ),
    );
  }
}
