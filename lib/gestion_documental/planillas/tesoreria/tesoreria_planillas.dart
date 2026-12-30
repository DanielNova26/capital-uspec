// Planillas de pago de Tesorería.
//
// Borrador → PDF a firma (Auditoría y Gerencia) → Aprobada para pago →
// Pagada → avisos de pago por correo a cada tercero. Una planilla se anula
// (liberando sus facturas) mientras no esté aprobada para pago.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_listado.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_service.dart';
import 'tesoreria_terceros.dart';
import 'tesoreria_widgets.dart';
import '../pp_anexos_models.dart';
import 'tesoreria_anexos.dart';

/// Guardar y retomar un borrador usan el mismo circuito de Auditoría.
Future<void> enviarPlanillaAuditoriaTesoreria(
  TesoreriaCtx ctx,
  String id,
) async {
  final generar = ctx.generarPdfFirma;
  if (generar == null) {
    throw StateError('No está disponible el envío a Auditoría. Actualiza Tesorería.');
  }
  final respuesta = await ctx.operar('prepararFirma', {'id': id});
  final planilla = Map<String, dynamic>.from(respuesta['planilla'] as Map);
  final firmaId = await generar({
    ...planilla,
    'tercerosFirma': respuesta['terceros'],
  });
  await ctx.operar('vincularFirma', {'id': id, 'planillaFirmaId': firmaId});
}

class _Retencion {
  _Retencion(this.tipo, this.valor);
  String tipo;
  int valor;
}

class _Linea {
  _Linea({
    this.cuentaId = '',
    required this.nit,
    required this.tercero,
    this.tipoDocumento = 'NIT',
    this.factura = '',
    this.conceptoId,
    required this.valor,
    this.saldo,
    this.esAnticipo = false,
  });

  factory _Linea.deCuenta(TesoreriaDato c) => _Linea(
    cuentaId: '${c['id']}',
    nit: '${c['nit']}',
    tercero: '${c['proveedorNombre'] ?? c['nit']}',
    factura: '${c['factura']}',
    conceptoId: '${c['conceptoId'] ?? ''}'.isEmpty ? null : '${c['conceptoId']}',
    valor: (c['saldoCentavos'] as num?)?.toInt() ?? 0,
    saldo: (c['saldoCentavos'] as num?)?.toInt() ?? 0,
  );

  final String cuentaId;
  final String nit;
  final String tercero;
  final String tipoDocumento;
  final String factura;
  String? conceptoId;

  /// Valor aplicado: todo el saldo de la factura o una parte (abono), o el
  /// valor de la línea manual. Antes de retenciones y anticipo.
  int valor;

  /// Saldo de la factura; nulo en líneas manuales.
  final int? saldo;
  final bool esAnticipo;
  final retenciones = <_Retencion>[];
  int anticipo = 0;

  int get totalRetenciones => retenciones.fold(0, (s, r) => s + r.valor);
  int get neto => netoLinea(bruto: valor, retenciones: totalRetenciones, anticipo: anticipo);
  bool get esAbono => saldo != null && valor < saldo!;
  bool get ajustada => esAbono || retenciones.isNotEmpty || anticipo > 0;

  TesoreriaDato get datos => {
    if (cuentaId.isNotEmpty) ...{
      'cuentaId': cuentaId,
      if (conceptoId != null) 'conceptoId': conceptoId,
      if (esAbono) 'aplicadoCentavos': valor,
    } else ...{
      'nit': nit,
      'tipoDocumento': tipoDocumento,
      'conceptoId': conceptoId,
      'valorCentavos': valor,
      'factura': factura,
      if (esAnticipo) 'esAnticipo': true,
    },
    if (retenciones.isNotEmpty)
      'retenciones': [
        for (final r in retenciones) {'tipo': r.tipo, 'valorCentavos': r.valor},
      ],
    if (anticipo > 0) 'anticipoCentavos': anticipo,
  };
}

/// Abono parcial, retenciones y anticipo a cruzar de una línea.
/// [disponible] es el anticipo libre del tercero sin contar esta línea.
Future<bool> _ajustarLinea(BuildContext context, _Linea l, {required int disponible}) async {
  final valor = TextEditingController(text: copTesoreria(l.valor).replaceAll(r'$ ', ''));
  final anticipo = TextEditingController(
    text: l.anticipo == 0 ? '' : copTesoreria(l.anticipo).replaceAll(r'$ ', ''),
  );
  final filas = [
    for (final r in l.retenciones)
      (
        tipo: r.tipo,
        valor: TextEditingController(text: copTesoreria(r.valor).replaceAll(r'$ ', '')),
        porcentaje: TextEditingController(),
      ),
  ];
  String? error;
  final r = await mostrarFormularioTesoreria<bool>(
    context,
    titulo: 'Valor, retenciones y anticipo',
    ancho: 560,
    cuerpo: (dctx, setLocal) {
      final bruto = centavosDesdeTexto(valor.text) ?? 0;
      final ret = filas.fold<int>(0, (s, f) => s + (centavosDesdeTexto(f.valor.text) ?? 0));
      final ant = centavosDesdeTexto(anticipo.text) ?? 0;
      final neto = netoLinea(bruto: bruto, retenciones: ret, anticipo: ant);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${l.tercero} · ${l.factura.isEmpty ? (l.esAnticipo ? 'ANTICIPO' : 'PAGO DIRECTO') : l.factura}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: formatoPesosTesoreria,
            decoration: InputDecoration(
              labelText: l.saldo == null ? 'Valor' : 'Valor a pagar de la factura',
              prefixText: r'$ ',
              helperText: l.saldo == null
                  ? null
                  : 'Saldo ${copTesoreria(l.saldo)}. Un valor menor es un abono parcial: '
                        'el resto queda pendiente.',
              helperMaxLines: 3,
            ),
            onChanged: (_) => setLocal(() {}),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text('Retenciones', style: Theme.of(dctx).textTheme.titleSmall),
              ),
              TextButton.icon(
                onPressed: filas.length >= 6
                    ? null
                    : () => setLocal(
                        () => filas.add((
                          tipo: 'RETEFUENTE',
                          valor: TextEditingController(),
                          porcentaje: TextEditingController(),
                        )),
                      ),
                icon: const Icon(Icons.add),
                label: const Text('Retención'),
              ),
            ],
          ),
          for (var i = 0; i < filas.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: filas[i].tipo,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Tipo', isDense: true),
                      items: [
                        for (final e in kTiposRetencion.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setLocal(() {
                        final f = filas[i];
                        filas[i] = (tipo: v ?? f.tipo, valor: f.valor, porcentaje: f.porcentaje);
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: filas[i].porcentaje,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: formatoPorcentajeTesoreria,
                      decoration: const InputDecoration(labelText: '%', isDense: true),
                      onChanged: (v) => setLocal(() {
                        final pct = double.tryParse(v.replaceAll(',', '.'));
                        if (pct != null) {
                          filas[i].valor.text = copTesoreria(
                            retencionPorPorcentaje(bruto, pct),
                          ).replaceAll(r'$ ', '');
                        }
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: filas[i].valor,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: formatoPesosTesoreria,
                      decoration: const InputDecoration(labelText: 'Valor', prefixText: r'$ ', isDense: true),
                      onChanged: (_) => setLocal(() {}),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar retención',
                    onPressed: () => setLocal(() => filas.removeAt(i)),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
          if (!l.esAnticipo && (disponible > 0 || l.anticipo > 0)) ...[
            const SizedBox(height: 8),
            TextField(
              controller: anticipo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: formatoPesosTesoreria,
              decoration: InputDecoration(
                labelText: 'Anticipo a cruzar',
                prefixText: r'$ ',
                helperText: 'Disponible del tercero: ${copTesoreria(disponible)}',
              ),
              onChanged: (_) => setLocal(() {}),
            ),
          ],
          const Divider(height: 24),
          Text(
            'Aplicado ${copTesoreria(bruto)} − retenciones ${copTesoreria(ret)}'
            '${ant > 0 ? ' − anticipo ${copTesoreria(ant)}' : ''}',
            style: Theme.of(dctx).textTheme.bodySmall,
          ),
          Text(
            'Neto a transferir ${copTesoreria(neto)}',
            style: Theme.of(dctx).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w900,
              color: neto > 0 ? null : Theme.of(dctx).colorScheme.error,
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
            ),
        ],
      );
    },
    acciones: (dctx, setLocal) => [
      TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('Cancelar')),
      FilledButton(
        onPressed: () {
          final bruto = centavosDesdeTexto(valor.text) ?? 0;
          final rets = [
            for (final f in filas)
              if ((centavosDesdeTexto(f.valor.text) ?? 0) > 0)
                _Retencion(f.tipo, centavosDesdeTexto(f.valor.text)!),
          ];
          final ant = centavosDesdeTexto(anticipo.text) ?? 0;
          final ret = rets.fold<int>(0, (s, r) => s + r.valor);
          final problema = bruto <= 0
              ? 'Escribe el valor a pagar.'
              : l.saldo != null && bruto > l.saldo!
              ? 'El valor no puede superar el saldo de la factura.'
              : ant > disponible
              ? 'El anticipo supera lo disponible del tercero.'
              : netoLinea(bruto: bruto, retenciones: ret, anticipo: ant) <= 0
              ? 'El neto debe quedar mayor que cero. Para saldar solo con anticipo, '
                    'usa «Cruzar anticipo» en Cuentas por pagar.'
              : null;
          if (problema != null) {
            setLocal(() => error = problema);
            return;
          }
          l
            ..valor = bruto
            ..anticipo = ant
            ..retenciones.clear()
            ..retenciones.addAll(rets);
          Navigator.pop(dctx, true);
        },
        child: const Text('Aplicar'),
      ),
    ],
  );
  return r == true;
}

/// Facturas pendientes para agregar a una planilla.
Future<List<TesoreriaDato>?> elegirCuentasPendientes(
  BuildContext context,
  TesoreriaCtx ctx, {
  Set<String> excluir = const {},
}) {
  final pendientes = ctx.filas('cuentas')
      .where((c) => c['estado'] == 'pendiente' && !excluir.contains(c['id']))
      .toList()
    ..sort((a, b) => '${a['vencimiento']}'.compareTo('${b['vencimiento']}'));
  final sel = <String>{};
  var q = '';
  return mostrarFormularioTesoreria<List<TesoreriaDato>>(
    context,
    titulo: 'Facturas pendientes',
    ancho: 640,
    cuerpo: (dctx, setLocal) {
      final lista = pendientes
          .where((c) => '${c['nit']} ${c['proveedorNombre']} ${c['factura']}'
              .toLowerCase()
              .contains(q.toLowerCase()))
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Buscar tercero, NIT o factura',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setLocal(() => q = v),
          ),
          const SizedBox(height: 8),
          if (lista.isEmpty)
            const VacioTesoreria('No hay facturas pendientes con este filtro.')
          else
            PagedListSection<TesoreriaDato>(
              items: lista,
              etiqueta: 'facturas',
              itemBuilder: (context, c, _) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: sel.contains(c['id']),
                onChanged: (v) => setLocal(() {
                  v == true ? sel.add('${c['id']}') : sel.remove(c['id']);
                }),
                title: Text('${c['proveedorNombre']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${c['factura']} · vence ${fechaCorta(c['vencimiento'])}',
                ),
                secondary: Text(
                  copTesoreria(c['saldoCentavos']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      );
    },
    acciones: (dctx, setLocal) => [
      TextButton(
        onPressed: () => Navigator.pop(dctx),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: sel.isEmpty
            ? null
            : () => Navigator.pop(
                dctx,
                pendientes.where((c) => sel.contains(c['id'])).toList(),
              ),
        child: Text('Agregar ${sel.length}'),
      ),
    ],
  );
}

/// Crea una planilla nueva o agrega líneas a una en borrador.
/// Devuelve la respuesta del servidor si se guardó.
Future<TesoreriaDato?> dialogoPlanillaTesoreria(
  BuildContext context,
  TesoreriaCtx ctx, {
  TesoreriaDato? existente,
  List<TesoreriaDato> cuentas = const [],
}) {
  final agregando = existente != null;
  final lineas = <_Linea>[];
  final numero = TextEditingController(
    text: '${existente?['numero'] ?? ctx.data['siguienteNumeroPlanilla'] ?? 1}',
  );
  final nombre = TextEditingController(text: '${existente?['nombre'] ?? ''}');
  final opcionesBanco = ctx.opcionesBancoEmisor(existente);
  var banco = existente != null ? ctx.seleccionBancoEmisor(existente) : opcionesBanco.keys.first;
  var fecha = '${existente?['fecha'] ?? ctx.hoyIso}';
  final proveedoresPlegados = <String>{};
  final tercerosActualizados = <String, TesoreriaDato>{};
  TesoreriaDato? datosProveedor(String nit) =>
      tercerosActualizados[nit] ?? ctx.tercero(nit);
  final form = GlobalKey<FormState>();
  var guardando = false;
  TesoreriaDato? guardada;
  var archivos = <AnexoLocalPlanilla>[];
  var anexosGuardados = AnexoPlanilla.lista(existente?['anexos']);
  String? error;
  final conceptos = ctx.conceptosActivos('salida');

  // Línea manual en preparación.
  TesoreriaDato? terceroManual;
  String? conceptoManual;
  final valorManual = TextEditingController();
  final referenciaManual = TextEditingController();
  var anticipoManual = false;
  var verManual = cuentas.isEmpty;

  var busqueda = '';
  final conceptosValidos = conceptos.map((c) => '${c['id']}').toSet();

  void agregarCuentas(Iterable<TesoreriaDato> filas) {
    for (final c in filas) {
      final linea = _Linea.deCuenta(c);
      if (!conceptosValidos.contains(linea.conceptoId)) {
        linea.conceptoId = null;
      }
      lineas.add(linea);
    }
  }

  agregarCuentas(cuentas);

  Map<String, List<_Linea>> agrupar() {
    final grupos = <String, List<_Linea>>{};
    for (final l in lineas) {
      grupos.putIfAbsent(l.nit, () => []).add(l);
    }
    return grupos;
  }

  String? conceptoComun(Iterable<_Linea> seleccion) {
    final ids = seleccion.map((l) => l.conceptoId).toSet();
    return ids.length == 1 ? ids.single : null;
  }

  void aplicarConcepto(Iterable<_Linea> seleccion, String? id) {
    for (final l in seleccion) {
      l.conceptoId = id;
    }
  }

  Future<void> agregarFacturas(BuildContext dctx, StateSetter setLocal) async {
    final r = await elegirCuentasPendientes(
      dctx,
      ctx,
      excluir: lineas
          .map((l) => l.cuentaId)
          .where((id) => id.isNotEmpty)
          .toSet(),
    );
    if (r != null && dctx.mounted) setLocal(() => agregarCuentas(r));
  }

  void agregarManual(StateSetter setLocal) {
    final t = terceroManual;
    final valor = centavosDesdeTexto(valorManual.text);
    if (t == null || conceptoManual == null || valor == null || valor <= 0) {
      setLocal(() => error = 'Para la línea elige concepto, tercero y valor.');
      return;
    }
    setLocal(() {
      lineas.add(
        _Linea(
          nit: '${t['documento']}',
          tercero: '${t['razonSocial']}',
          tipoDocumento: '${t['tipoDocumento'] ?? 'NIT'}',
          factura: referenciaManual.text.trim().toUpperCase(),
          conceptoId: conceptoManual,
          valor: valor,
          esAnticipo: anticipoManual,
        ),
      );
      error = null;
      valorManual.clear();
      referenciaManual.clear();
      terceroManual = null;
      anticipoManual = false;
      verManual = false;
    });
  }

  Future<void> ajustar(
    BuildContext dctx,
    StateSetter setLocal,
    _Linea l,
  ) async {
    final usado = lineas
        .where((o) => o != l && o.nit == l.nit)
        .fold<int>(0, (s, o) => s + o.anticipo);
    final ok = await _ajustarLinea(
      dctx,
      l,
      disponible: ctx.anticipoDisponible(l.nit) - usado,
    );
    if (ok && dctx.mounted) setLocal(() {});
  }

  Future<void> guardar(BuildContext dctx, StateSetter setLocal) async {
    if (guardando) return;
    if (guardada == null && form.currentState?.validate() != true) return;
    if (guardada == null && lineas.any((l) => l.conceptoId == null)) {
      setLocal(() => error = 'Asigna un concepto a cada línea.');
      return;
    }
    setLocal(() {
      guardando = true;
      error = null;
    });
    try {
      final datos = [for (final l in lineas) l.datos];
      final r = guardada ?? (agregando
          ? await ctx.operar('editarPlanilla', {
              'id': existente['id'],
              'agregar': datos,
            })
          : await ctx.operar('crearPlanilla', {
              'numero': int.parse(numero.text),
              'nombre': nombre.text.trim().toUpperCase(),
              ...ctx.datosBancoEmisor(banco),
              'fecha': fecha,
              'lineas': datos,
            }));
      guardada = r;
      await guardarAnexosPlanilla(ctx, '${r['id']}', archivos, onSubido: (a, lista) {
        archivos = [...archivos]..remove(a);
        anexosGuardados = lista;
        if (dctx.mounted) setLocal(() {});
      });
      await ctx.recargar();
      if (dctx.mounted) Navigator.pop(dctx, r);
    } catch (e) {
      error = guardada == null ? mensajeErrorTesoreria(e)
          : 'El borrador está guardado. No se envió a Auditoría. ${mensajeErrorTesoreria(e)} Reintenta para completar los anexos.';
    } finally {
      if (dctx.mounted) setLocal(() => guardando = false);
    }
  }

  return mostrarDialogoTesoreriaFijo<TesoreriaDato>(
    context,
    titulo: agregando
        ? 'Agregar a la planilla ${folioPlanilla(existente)}'
        : 'Nueva planilla de pago',
    encabezado: (dctx, setLocal) {
      if (guardada != null) {
        return const Text('Borrador guardado. Completa los anexos para continuar.',
          style: TextStyle(fontWeight: FontWeight.w700));
      }
      return Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!agregando) ...[
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 150,
                    child: TextFormField(
                      controller: numero,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'N.º planilla',
                      ),
                      validator: (v) =>
                          (int.tryParse(v ?? '') ?? 0) > 0 ? null : 'Número',
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Fecha'),
                      child: InkWell(
                        onTap: () async {
                          final f = await elegirFechaTesoreria(dctx, fecha);
                          if (f != null) setLocal(() => fecha = f);
                        },
                        child: Row(
                          children: [
                            Expanded(child: Text(fechaCorta(fecha))),
                            const Icon(Icons.calendar_month_outlined, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      initialValue: banco,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Banco emisor',
                      ),
                      items: [
                        for (final b in opcionesBanco.entries)
                          DropdownMenuItem(value: b.key, child: Text(b.value, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setLocal(() => banco = v ?? banco),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: nombre,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Nombre de la planilla',
                  hintText: 'Ej.: PROVEEDORES SEMANA 50',
                  helperText: 'Al guardar se genera el PDF y se envía a Auditoría.',
                  helperMaxLines: 3,
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Escribe el nombre' : null,
              ),
              const SizedBox(height: 16),
            ],
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${agrupar().length} proveedores · ${lineas.length} líneas de pago',
                  style: Theme.of(dctx).textTheme.titleSmall,
                ),
                TextButton.icon(
                  onPressed: guardando
                      ? null
                      : () => agregarFacturas(dctx, setLocal),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Facturas'),
                ),
                TextButton.icon(
                  onPressed: guardando
                      ? null
                      : () => setLocal(() => verManual = !verManual),
                  icon: Icon(verManual ? Icons.expand_less : Icons.add),
                  label: const Text('Línea manual'),
                ),
              ],
            ),
            if (lineas.isNotEmpty)
              TextField(
                onChanged: (v) =>
                    setLocal(() => busqueda = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  labelText: 'Filtrar proveedor o factura',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
          ],
        ),
      );
    },
    contenido: (dctx, setLocal) {
      Widget anexos() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (anexosGuardados.isNotEmpty) ListaAnexosPlanilla(anexos: anexosGuardados,
          cargar: (a) => leerAnexoPlanilla(ctx.operar, a, id: '${guardada?['id'] ?? existente?['id']}')),
        SeleccionAnexosPlanilla(archivos: archivos, existentes: anexosGuardados.length,
          habilitado: !guardando, onChanged: (v) => setLocal(() => archivos = v)),
      ]);
      if (guardada != null) return anexos();
      final grupos = agrupar();
      final visibles = <String, List<_Linea>>{
        for (final g in grupos.entries)
          g.key: g.value
              .where(
                (l) => '${l.tercero} ${l.nit} ${l.factura}'
                    .toLowerCase()
                    .contains(busqueda),
              )
              .toList(),
      }..removeWhere((_, filas) => filas.isEmpty);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (verManual)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              color: Theme.of(dctx).colorScheme.surfaceContainerLow,
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: conceptoManual,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Concepto'),
                      items: [
                        for (final c in conceptos)
                          DropdownMenuItem(
                            value: '${c['id']}',
                            child: Text(
                              '${c['codigo']} · ${c['nombre']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setLocal(() => conceptoManual = v),
                    ),
                    const SizedBox(height: 8),
                    Autocomplete<TesoreriaDato>(
                      key: ValueKey(
                        terceroManual?['documento'] ??
                            'tercero_${lineas.length}',
                      ),
                      displayStringForOption: (t) =>
                          '${t['razonSocial']} · ${t['documento']}',
                      optionsBuilder: (v) {
                        final q = v.text.trim().toLowerCase();
                        if (q.length < 2) return const Iterable.empty();
                        return ctx.terceros
                            .where(
                              (t) => '${t['razonSocial']} ${t['documento']}'
                                  .toLowerCase()
                                  .contains(q),
                            )
                            .take(30);
                      },
                      onSelected: (t) => setLocal(() => terceroManual = t),
                      fieldViewBuilder: (c, control, foco, enviar) => TextField(
                        controller: control,
                        focusNode: foco,
                        decoration: const InputDecoration(
                          labelText: 'Tercero',
                          hintText: 'Escribe nombre o NIT',
                          prefixIcon: Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: valorManual,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: formatoPesosTesoreria,
                            decoration: const InputDecoration(
                              labelText: 'Valor',
                              prefixText: r'$ ',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: referenciaManual,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Factura o referencia',
                              hintText: 'Opcional',
                            ),
                          ),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: anticipoManual,
                      onChanged: (v) =>
                          setLocal(() => anticipoManual = v == true),
                      title: const Text('Es un anticipo al tercero'),
                      subtitle: const Text(
                        'Al pagarse queda como saldo a favor para cruzar con sus facturas.',
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        onPressed: () => agregarManual(setLocal),
                        icon: const Icon(Icons.add),
                        label: const Text('Agregar línea'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (lineas.isEmpty)
            const VacioTesoreria('Agrega facturas pendientes o líneas de pago.')
          else if (visibles.isEmpty)
            const VacioTesoreria(
              'No hay proveedores ni facturas con ese filtro.',
            )
          else
            PagedListSection<MapEntry<String, List<_Linea>>>(
              items: visibles.entries.toList(),
              etiqueta: 'proveedores',
              itemBuilder: (context, grupo, _) {
                final todas = grupos[grupo.key]!;
                final neto = todas.fold<int>(0, (s, l) => s + l.neto);
                final nit = grupo.key;
                final tercero = datosProveedor(nit);
                final faltan =
                    (tercero?['faltantesPago'] as List?) ?? ['Datos de pago'];
                final completo = faltan.isEmpty;
                final plegado = proveedoresPlegados.contains(nit);
                final color = completo ? colorBueno(dctx) : colorCritico(dctx);
                final proveedor = todas.first.tercero;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  color: Color.alphaBlend(
                    color.withValues(alpha: 0.07),
                    Theme.of(dctx).colorScheme.surface,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextoCeldaTesoreria(
                                proveedor,
                                estilo: Theme.of(dctx).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (completo)
                              Tooltip(
                                message: 'Datos de pago completos',
                                child: Icon(
                                  Icons.check_circle_outline,
                                  color: color,
                                  size: 20,
                                ),
                              )
                            else
                              IconButton(
                                tooltip: 'Falta: ${faltan.join(', ')}',
                                color: color,
                                icon: const Icon(Icons.help_outline, size: 20),
                                onPressed: guardando
                                    ? null
                                    : () async {
                                        final r = await editarTerceroTesoreria(
                                          dctx,
                                          ctx,
                                          actual: tercero,
                                          documentoInicial: nit,
                                        );
                                        if (r == null || !dctx.mounted) return;
                                        try {
                                          final datos = await ctx.operar(
                                            'cargar',
                                          );
                                          final actualizado =
                                              filasTesoreria(datos['terceros'])
                                                  .where(
                                                    (t) =>
                                                        t['documento'] == nit,
                                                  )
                                                  .firstOrNull;
                                          if (dctx.mounted &&
                                              actualizado != null) {
                                            setLocal(
                                              () => tercerosActualizados[nit] =
                                                  actualizado,
                                            );
                                          }
                                        } catch (e) {
                                          if (dctx.mounted) {
                                            avisoTesoreria(
                                              dctx,
                                              mensajeErrorTesoreria(e),
                                              error: true,
                                            );
                                          }
                                        }
                                      },
                              ),
                            IconButton(
                              tooltip: plegado
                                  ? 'Mostrar facturas de $proveedor'
                                  : 'Recoger facturas de $proveedor',
                              onPressed: () => setLocal(() {
                                if (!proveedoresPlegados.remove(nit)) {
                                  proveedoresPlegados.add(nit);
                                }
                              }),
                              icon: Icon(
                                plegado ? Icons.expand_more : Icons.expand_less,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 16,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Documento ${grupo.key} · ${todas.length} líneas',
                            ),
                            Text(
                              'Total del proveedor ${copTesoreria(neto, entero: true)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (grupo.value.length != todas.length)
                              Text(
                                'Se muestran ${grupo.value.length} de ${todas.length}',
                              ),
                          ],
                        ),
                        if (!plegado && todas.length > 1) ...[
                          const SizedBox(height: 8),
                          _selectorConcepto(
                            conceptos,
                            conceptoComun(todas),
                            'Concepto para el proveedor',
                            guardando
                                ? null
                                : (id) => setLocal(
                                    () => aplicarConcepto(todas, id),
                                  ),
                          ),
                        ],
                        if (!plegado)
                          for (final l in grupo.value) ...[
                            const Divider(height: 20),
                            _LineaEditable(
                              key: ObjectKey(l),
                              linea: l,
                              conceptos: conceptos,
                              onConcepto: guardando
                                  ? null
                                  : (id) => setLocal(() => l.conceptoId = id),
                              onQuitar: guardando
                                  ? null
                                  : () => setLocal(() => lineas.remove(l)),
                              onAjustar: guardando
                                  ? null
                                  : () => ajustar(dctx, setLocal, l),
                            ),
                          ],
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 16),
          anexos(),
        ],
      );
    },
    pie: (dctx, setLocal) {
      final total = lineas.fold<int>(0, (s, l) => s + l.neto);
      final sinConcepto = lineas.where((l) => l.conceptoId == null).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null)
            Text(
              error!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Theme.of(dctx).colorScheme.error),
            )
          else if (sinConcepto > 0)
            Text(
              '$sinConcepto líneas sin concepto.',
              style: TextStyle(color: Colors.orange.shade800),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                '${MediaQuery.sizeOf(dctx).width < 600 ? 'Total' : 'Total de la planilla'} ${copTesoreria(total)}',
                style: Theme.of(
                  dctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
              ),
              Wrap(
                spacing: 6,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('adjuntar-soportes-planilla'),
                    onPressed: guardando || archivos.length + anexosGuardados.length >= maxAnexosPlanilla ? null : () async {
                      try {
                        final nuevos = await elegirArchivosAnexoPlanilla(cantidadActual: archivos.length + anexosGuardados.length);
                        if (nuevos != null && dctx.mounted) setLocal(() => archivos = [...archivos, ...nuevos]);
                      } catch (e) {
                        if (dctx.mounted) setLocal(() => error = e is FormatException ? e.message : mensajeErrorTesoreria(e));
                      }
                    },
                    icon: const Icon(Icons.attach_file),
                    label: Text('Adjuntar soportes${archivos.isEmpty && anexosGuardados.isEmpty ? '' : ' (${archivos.length + anexosGuardados.length})'}'),
                  ),
                  TextButton(
                    onPressed: guardando ? null : () => Navigator.pop(dctx),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton.icon(
                    onPressed: guardando || lineas.isEmpty
                        ? null
                        : () => guardar(dctx, setLocal),
                    icon: guardando
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(guardada != null ? 'Reintentar' : agregando ? 'Agregar' : 'Guardar planilla'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    },
  );
}

Widget _selectorConcepto(
  List<TesoreriaDato> conceptos,
  String? actual,
  String etiqueta,
  ValueChanged<String?>? onChanged,
) => DropdownButtonFormField<String>(
  key: ValueKey(actual),
  initialValue: actual,
  isExpanded: true,
  isDense: true,
  decoration: InputDecoration(labelText: etiqueta, isDense: true),
  items: [
    for (final c in conceptos)
      DropdownMenuItem(
        value: '${c['id']}',
        child: Text(
          '${c['codigo']} · ${c['nombre']}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
  ],
  onChanged: onChanged,
);

class _LineaEditable extends StatelessWidget {
  const _LineaEditable({
    super.key,
    required this.linea,
    required this.conceptos,
    required this.onConcepto,
    required this.onQuitar,
    required this.onAjustar,
  });

  final _Linea linea;
  final List<TesoreriaDato> conceptos;
  final ValueChanged<String?>? onConcepto;
  final VoidCallback? onQuitar;
  final VoidCallback? onAjustar;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final amplia = anchoAmplio(c, context, 660);
      final detalle = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                linea.factura.isNotEmpty
                    ? linea.factura
                    : (linea.esAnticipo ? 'Anticipo' : 'Pago directo'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                'Neto ${copTesoreria(linea.neto)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (linea.esAbono) Text('Abono · saldo ${copTesoreria(linea.saldo)}'),
          if (linea.totalRetenciones > 0 || linea.anticipo > 0)
            Text(
              'Aplicado ${copTesoreria(linea.valor)}'
              '${linea.totalRetenciones > 0 ? ' · Retenciones ${copTesoreria(linea.totalRetenciones)}' : ''}'
              '${linea.anticipo > 0 ? ' · Anticipo ${copTesoreria(linea.anticipo)}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          TextButton.icon(
            onPressed: onAjustar,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('Abono, retenciones y anticipo'),
          ),
        ],
      );
      final concepto = _selectorConcepto(
        conceptos,
        linea.conceptoId,
        'Concepto de la factura',
        onConcepto,
      );
      final quitar = IconButton(
        tooltip: 'Quitar línea',
        onPressed: onQuitar,
        icon: const Icon(Icons.close, size: 18),
      );
      return amplia
          ? Row(
              children: [
                Expanded(child: detalle),
                const SizedBox(width: 16),
                Expanded(child: concepto),
                quitar,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: detalle),
                    quitar,
                  ],
                ),
                const SizedBox(height: 6),
                concepto,
              ],
            );
    },
  );
}

enum FiltroPlanillas { tramite, aprobadas, pagadas, anuladas, todas }

bool _pasaFiltro(String estado, FiltroPlanillas f) => switch (f) {
  FiltroPlanillas.tramite => const ['borrador', 'en_firma', 'rechazada'].contains(estado),
  FiltroPlanillas.aprobadas => estado == 'aprobada_pago',
  FiltroPlanillas.pagadas => estado == 'pagada',
  FiltroPlanillas.anuladas => estado == 'anulada',
  FiltroPlanillas.todas => true,
};

class PlanillasTab extends StatefulWidget {
  const PlanillasTab({super.key, required this.ctx, this.onVerFirmas});
  final TesoreriaCtx ctx;
  final VoidCallback? onVerFirmas;

  @override
  State<PlanillasTab> createState() => _PlanillasTabState();
}

class _PlanillasTabState extends State<PlanillasTab> {
  late var _filtro = widget.ctx.planillas.any((p) =>
      _pasaFiltro(estadoPlanilla(p), FiltroPlanillas.tramite))
      ? FiltroPlanillas.tramite
      : widget.ctx.planillas.any((p) => estadoPlanilla(p) == 'aprobada_pago')
          ? FiltroPlanillas.aprobadas
          : FiltroPlanillas.tramite;
  var _q = '';
  var _ocupado = false;
  TesoreriaCtx get ctx => widget.ctx;

  @override
  void didUpdateWidget(covariant PlanillasTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_filtro != FiltroPlanillas.tramite) return;
    final enFirma = {
      for (final p in oldWidget.ctx.planillas)
        if (estadoPlanilla(p) == 'en_firma') p['id'],
    };
    if (ctx.planillas.any((p) =>
        enFirma.contains(p['id']) && estadoPlanilla(p) == 'aprobada_pago')) {
      _filtro = FiltroPlanillas.aprobadas;
    }
  }

  Future<void> _ejecutar(String exito, Future<void> Function() accion) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await accion();
      if (mounted && exito.isNotEmpty) avisoTesoreria(context, exito);
    } catch (e) {
      if (mounted) avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<String?> _motivo(String titulo, String mensaje, String aceptar) async {
    final control = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(mensaje),
              const SizedBox(height: 12),
              TextField(
                controller: control,
                decoration: const InputDecoration(labelText: 'Motivo (opcional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Volver')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(aceptar)),
        ],
      ),
    );
    return ok == true ? control.text.trim() : null;
  }

  Future<void> _agregar(TesoreriaDato p) async {
    final r = await dialogoPlanillaTesoreria(context, ctx, existente: p);
    if (r != null && mounted) avisoTesoreria(context, 'Líneas agregadas a la planilla ${folioPlanilla(r)}.');
  }

  Future<void> _editar(TesoreriaDato p) async {
    final nombre = TextEditingController(text: '${p['nombre']}');
    final opciones = ctx.opcionesBancoEmisor(p);
    var banco = ctx.seleccionBancoEmisor(p);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setLocal) => AlertDialog(
          title: Text('Planilla · ${folioPlanilla(p)}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombre,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: banco,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Banco emisor'),
                  items: [
                    for (final b in opciones.entries)
                      DropdownMenuItem(value: b.key, child: Text(b.value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setLocal(() => banco = v ?? banco),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _ejecutar('Planilla actualizada.', () async {
      await ctx.operar('editarPlanilla', {
        'id': p['id'],
        'nombre': nombre.text.trim().toUpperCase(),
        ...ctx.datosBancoEmisor(banco),
      });
      await ctx.recargar();
    });
  }

  Future<void> _liberar(TesoreriaDato p, Set<String> ids) async {
    final total = filasTesoreria(p['lineas']).length;
    if (ids.length >= total) {
      avisoTesoreria(
        context,
        'Para quitar todas las líneas, anula la planilla.',
        error: true,
      );
      return;
    }
    final ok = await confirmarTesoreria(
      context,
      titulo: 'Liberar ${ids.length} línea${ids.length == 1 ? '' : 's'}',
      mensaje: 'Las facturas liberadas vuelven a quedar pendientes para otra planilla.',
      aceptar: 'Liberar',
    );
    if (!ok) return;
    await _ejecutar('Líneas liberadas.', () async {
      await ctx.operar('editarPlanilla', {'id': p['id'], 'liberar': ids.toList()});
      await ctx.recargar();
    });
  }

  Future<void> _pdf(TesoreriaDato p) async {
    if (ctx.generarPdfFirma == null) return;
    await _ejecutar('Planilla enviada a Auditoría.', () async {
      await enviarPlanillaAuditoriaTesoreria(ctx, '${p['id']}');
      await ctx.recargar();
    });
  }

  Future<void> _devolver(TesoreriaDato p) async {
    final motivo = await _motivo(
      'Devolver a borrador',
      'El PDF en firma se anula y la planilla vuelve a borrador para corregirla.',
      'Devolver',
    );
    if (motivo == null) return;
    await _ejecutar('La planilla volvió a borrador.', () async {
      await ctx.operar('devolverBorrador', {'id': p['id'], 'motivo': motivo});
      await ctx.recargar();
    });
  }

  Future<void> _anular(TesoreriaDato p) async {
    final motivo = await _motivo(
      'Anular planilla · ${folioPlanilla(p)}',
      'Las facturas quedan pendientes de nuevo y, si había PDF en firma, se anula.',
      'Anular',
    );
    if (motivo == null) return;
    await _ejecutar('Planilla anulada; sus facturas quedaron pendientes.', () async {
      await ctx.operar('anularPlanilla', {'id': p['id'], 'motivo': motivo});
      await ctx.recargar();
    });
  }

  Future<void> _pagar(TesoreriaDato p) async {
    final fecha = await solicitarConfirmacionPagoTesoreria(
      context,
      hoyIso: ctx.hoyIso,
      numero: p['numero'],
      totalCentavos: p['totalCentavos'],
    );
    if (fecha == null || !mounted) return;
    await _ejecutar('Pago confirmado.', () async {
      await ctx.operar('confirmarPago', {'id': p['id'], 'fechaPago': fecha});
      await ctx.recargar();
    });
  }

  @override
  Widget build(BuildContext context) {
    final todas = ctx.planillas.toList()
      ..sort((a, b) => ((b['numero'] as num?) ?? 0).compareTo((a['numero'] as num?) ?? 0));
    final conteo = {
      for (final f in FiltroPlanillas.values)
        f: todas.where((p) => _pasaFiltro(estadoPlanilla(p), f)).length,
    };
    final q = _q.trim().toLowerCase();
    final lista = todas.where((p) {
      if (!_pasaFiltro(estadoPlanilla(p), _filtro)) return false;
      if (q.isEmpty) return true;
      return '${p['numero']} ${p['nombre']} ${p['banco']} '
              '${filasTesoreria(p['lineas']).map((l) => '${l['nit']} ${l['terceroNombre']} ${l['factura']}').join(' ')}'
          .toLowerCase()
          .contains(q);
    }).toList();
    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        return ListView(
          padding: EdgeInsets.all(amplia ? 24 : 16),
          children: [
            EncabezadoTesoreria(
              titulo: 'Planillas',
              ayuda:
                  'Crea la planilla desde Cuentas por pagar. En borrador puedes '
                  'agregar o liberar líneas. Generar PDF la '
                  'envía a Auditoría y firma de Gerencia (En firma). Firmada = '
                  'Aprobada para pago y suma al ejecutado. Confirmar el pago '
                  'actualiza los saldos de las facturas. El correo a los terceros '
                  'no sale solo: se envía con el botón de avisos. Si un número '
                  'de planilla tuvo un error, agrega las facturas a esa misma '
                  'planilla mientras esté en borrador.',
            ),
            if (_ocupado) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in FiltroPlanillas.values)
                  ChoiceChip(
                    selected: _filtro == f,
                    onSelected: (_) => setState(() => _filtro = f),
                    label: Text('${switch (f) {
                      FiltroPlanillas.tramite => 'En trámite',
                      FiltroPlanillas.aprobadas => 'Aprobadas para pago',
                      FiltroPlanillas.pagadas => 'Pagadas',
                      FiltroPlanillas.anuladas => 'Anuladas',
                      FiltroPlanillas.todas => 'Todas',
                    }} (${conteo[f]})'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar número, nombre, tercero o factura',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 12),
            if (lista.isEmpty)
              const VacioTesoreria('No hay planillas con este filtro.', icono: Icons.playlist_add_check)
            else
              PagedListSection<TesoreriaDato>(
                items: lista,
                etiqueta: 'planillas',
                itemBuilder: (context, p, _) => TarjetaPlanillaTesoreria(
                  key: ValueKey(p['id']),
                  ctx: ctx,
                  planilla: p,
                  amplia: amplia,
                  ocupado: _ocupado,
                  onAgregar: () => _agregar(p),
                  onEditar: () => _editar(p),
                  onLiberar: (ids) => _liberar(p, ids),
                  onPdf: () => _pdf(p),
                  onDevolver: () => _devolver(p),
                  onAnular: () => _anular(p),
                  onPagar: () => _pagar(p),
                  onAvisos: () => enviarAvisosTesoreria(context, ctx, p),
                  onVerFirmas: widget.onVerFirmas,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Planilla desplegable: encabezado con fecha, banco emisor, valor y estado;
/// al abrirla, el detalle por tercero, concepto y valor.
class TarjetaPlanillaTesoreria extends StatefulWidget {
  const TarjetaPlanillaTesoreria({
    super.key,
    required this.ctx,
    required this.planilla,
    required this.amplia,
    required this.ocupado,
    required this.onAgregar,
    required this.onEditar,
    required this.onLiberar,
    required this.onPdf,
    required this.onDevolver,
    required this.onAnular,
    required this.onPagar,
    required this.onAvisos,
    this.onVerFirmas,
  });

  final TesoreriaCtx ctx;
  final TesoreriaDato planilla;
  final bool amplia;
  final bool ocupado;
  final VoidCallback onAgregar;
  final VoidCallback onEditar;
  final ValueChanged<Set<String>> onLiberar;
  final VoidCallback onPdf;
  final VoidCallback onDevolver;
  final VoidCallback onAnular;
  final VoidCallback onPagar;
  final VoidCallback onAvisos;
  final VoidCallback? onVerFirmas;

  @override
  State<TarjetaPlanillaTesoreria> createState() => _TarjetaPlanillaTesoreriaState();
}

class _TarjetaPlanillaTesoreriaState extends State<TarjetaPlanillaTesoreria> {
  final _liberar = <String>{};

  @override
  Widget build(BuildContext context) {
    final p = widget.planilla;
    final ctx = widget.ctx;
    final estado = estadoPlanilla(p);
    final grupos = lineasPorTercero(p);
    final opera = ctx.puedeOperar && !widget.ocupado;
    final borrador = estado == 'borrador';
    final avisos = Map<String, dynamic>.from(p['avisos'] as Map? ?? const {});
    final enviados = avisos.values.where((a) => a is Map && a['estado'] == 'enviado').length;
    final anulada = estado == 'anulada';
    final estiloTenue = anulada ? const TextStyle(color: Colors.grey) : null;

    final titulo = Text(
      '${folioPlanilla(p)} · ${p['nombre']}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w800).merge(estiloTenue),
    );
    final datos = Text(
      '${fechaCorta(p['fecha'])} · ${p['banco']} · '
      '${grupos.length} tercero${grupos.length == 1 ? '' : 's'}'
      '${p['fechaPago'] != null ? ' · pagada ${fechaCorta(p['fechaPago'])}' : ''}'
      '${['aprobada_pago', 'pagada'].contains(estado) ? ' · avisos $enviados/${grupos.length}' : ''}',
      style: Theme.of(context).textTheme.bodySmall,
    );
    final valor = Text(
      copTesoreria(p['totalCentavos']),
      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16).merge(estiloTenue),
    );

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: widget.amplia
            ? Row(
                children: [
                  Expanded(flex: 4, child: titulo),
                  SizedBox(width: 110, child: Text(fechaCorta(p['fecha']))),
                  SizedBox(width: 120, child: Text('${p['banco']}')),
                  SizedBox(width: 160, child: Align(alignment: Alignment.centerRight, child: valor)),
                  const SizedBox(width: 16),
                  SizedBox(width: 160, child: Align(alignment: Alignment.centerLeft, child: EstadoTesoreriaChip(estado))),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titulo,
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [valor, EstadoTesoreriaChip(estado)],
                  ),
                ],
              ),
        subtitle: datos,
        children: [
          if (AnexoPlanilla.lista(p['anexos']).isNotEmpty)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Anexos de soporte', style: TextStyle(fontWeight: FontWeight.w700)),
                ListaAnexosPlanilla(anexos: AnexoPlanilla.lista(p['anexos']),
                  cargar: (a) => leerAnexoPlanilla(ctx.operar, a, id: '${p['id']}')),
              ])),
          for (final g in grupos.entries) ...[
            _Tercero(
              ctx: ctx,
              nit: g.key,
              lineas: g.value,
              aviso: avisos[g.key] is Map ? Map<String, dynamic>.from(avisos[g.key] as Map) : null,
              seleccionables: borrador && ctx.puedeOperar,
              seleccion: _liberar,
              onSeleccion: (id, v) => setState(() => v ? _liberar.add(id) : _liberar.remove(id)),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (borrador && ctx.puedeOperar)
                OutlinedButton.icon(onPressed: opera ? () => editarAnexosBorrador(context, ctx, p) : null,
                  icon: const Icon(Icons.attach_file), label: const Text('Anexos')),
              if (borrador && ctx.puedeOperar) ...[
                if (_liberar.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: opera
                        ? () {
                            widget.onLiberar({..._liberar});
                            setState(_liberar.clear);
                          }
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                    label: Text('Liberar (${_liberar.length})'),
                  ),
                OutlinedButton.icon(
                  onPressed: opera ? widget.onAgregar : null,
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar líneas'),
                ),
                OutlinedButton.icon(
                  onPressed: opera ? widget.onEditar : null,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Nombre y banco'),
                ),
                if (ctx.generarPdfFirma != null)
                  FilledButton.icon(
                    onPressed: opera ? widget.onPdf : null,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Generar PDF para firma'),
                  ),
              ],
              if (estado == 'en_firma' && widget.onVerFirmas != null)
                OutlinedButton.icon(
                  onPressed: widget.onVerFirmas,
                  icon: const Icon(Icons.draw_outlined),
                  label: const Text('Ver en firmas'),
                ),
              if (['en_firma', 'rechazada'].contains(estado) && ctx.puedeOperar)
                OutlinedButton.icon(
                  onPressed: opera ? widget.onDevolver : null,
                  icon: const Icon(Icons.undo),
                  label: const Text('Devolver a borrador'),
                ),
              if (planillaAnulable(estado) && ctx.puedeOperar)
                TextButton.icon(
                  onPressed: opera ? widget.onAnular : null,
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.block),
                  label: const Text('Anular'),
                ),
              if (estado == 'aprobada_pago' && ctx.puedeOperar)
                FilledButton.icon(
                  onPressed: opera ? widget.onPagar : null,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Confirmar pago'),
                ),
              if (['aprobada_pago', 'pagada'].contains(estado) && ctx.puedeOperar)
                FilledButton.tonalIcon(
                  onPressed: opera ? widget.onAvisos : null,
                  icon: const Icon(Icons.mail_outline),
                  label: Text(estado == 'pagada' ? 'Enviar avisos de pago' : 'Enviar avisos para pago'),
                ),
              if (ctx.puedeEliminar)
                TextButton.icon(
                  onPressed: widget.ocupado
                      ? null
                      : () => eliminarTesoreria(
                          context,
                          ctx,
                          tipo: 'planilla',
                          datos: {'id': p['id']},
                          que: 'la planilla ${folioPlanilla(p)}',
                          detalle: estado == 'pagada'
                              ? 'Sus facturas recuperan el saldo pagado y los anticipos cruzados vuelven. '
                              : 'Sus facturas vuelven a pendientes. ',
                        ),
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Eliminar'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tercero extends StatelessWidget {
  const _Tercero({
    required this.ctx,
    required this.nit,
    required this.lineas,
    required this.aviso,
    required this.seleccionables,
    required this.seleccion,
    required this.onSeleccion,
  });
  final TesoreriaCtx ctx;
  final String nit;
  final List<TesoreriaDato> lineas;
  final TesoreriaDato? aviso;
  final bool seleccionables;
  final Set<String> seleccion;
  final void Function(String id, bool v) onSeleccion;

  @override
  Widget build(BuildContext context) {
    final t = ctx.tercero(nit);
    final nombre = '${lineas.first['terceroNombre'] ?? lineas.first['proveedorNombre'] ?? t?['razonSocial'] ?? nit}';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre.isEmpty ? 'Tercero por verificar' : nombre,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                      if (nit.isNotEmpty) Text(
                        '$nit${t == null ? '' : ' · ${bancoTercero(t['bancoCodigo'])} · ${kTiposCuentaTercero['${t['tipoCuenta']}'] ?? ''} ${t['numeroCuenta'] ?? ''}'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (aviso != null) ...[
                  Tooltip(
                    message: '${aviso!['correo'] ?? ''}${aviso!['error'] != null ? '\n${aviso!['error']}' : ''}',
                    child: EstadoTesoreriaChip('${aviso!['estado']}'),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  copTesoreria(sumaCentavos(lineas)),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          for (final l in lineas)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Row(
                children: [
                  if (seleccionables)
                    Tooltip(
                      message: 'Seleccionar para liberar',
                      child: Checkbox(
                        value: seleccion.contains('${l['id']}'),
                        onChanged: (v) => onSeleccion('${l['id']}', v == true),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${l['factura']} · ${ctx.nombreConcepto(l['conceptoId'])}'
                          '${l['esAbono'] == true ? ' · abono' : ''}'
                          '${l['esAnticipo'] == true ? ' · anticipo' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (((l['retencionesCentavos'] as num?) ?? 0) > 0 ||
                            ((l['anticipoCentavos'] as num?) ?? 0) > 0)
                          Text(
                            'Aplicado ${copTesoreria(l['brutoCentavos'])}'
                            '${((l['retencionesCentavos'] as num?) ?? 0) > 0 ? ' − retenciones ${copTesoreria(l['retencionesCentavos'])}' : ''}'
                            '${((l['anticipoCentavos'] as num?) ?? 0) > 0 ? ' − anticipo ${copTesoreria(l['anticipoCentavos'])}' : ''}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                      ],
                    ),
                  ),
                  Text(copTesoreria(l['valorCentavos'])),
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

/// Selección de terceros para el correo de aviso de pago.
Future<void> enviarAvisosTesoreria(
  BuildContext context,
  TesoreriaCtx ctx,
  TesoreriaDato p,
) async {
  final grupos = lineasPorTercero(p);
  final avisos = Map<String, dynamic>.from(p['avisos'] as Map? ?? const {});
  final pagada = estadoPlanilla(p) == 'pagada';
  final tipo = pagada ? 'pago' : 'aprobacion';
  String estado(String nit) =>
      avisos[nit] is Map ? '${(avisos[nit] as Map)['estado'] ?? ''}' : '';
  bool enviado(String nit) =>
      estado(nit) == 'enviado' && ((avisos[nit] as Map)['tipo'] ?? 'pago') == tipo;
  final sel = <String>{
    for (final n in grupos.keys)
      if (!enviado(n) && estado(n) != 'enviando') n,
  };
  final configurado = ctx.config['correoConfigurado'] == true;
  var enviando = false;
  String? error;
  final r = await mostrarFormularioTesoreria<TesoreriaDato>(
    context,
    titulo: "Avisos ${pagada ? 'de' : 'para'} pago · N.º ${p['numero']}",
    ancho: 620,
    cuerpo: (dctx, setLocal) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                pagada
                    ? 'Informa a cada tercero que su pago ya se hizo, con sus facturas, retenciones y neto.'
                    : 'Informa a cada tercero que su pago está aprobado. La transferencia aún no se confirma.',
              ),
            ),
            const AyudaTesoreria(
              '1. Gerencia firma la planilla y queda aprobada para pago.\n\n'
              '2. Desde ese momento puedes enviar el aviso PARA pago: el pago '
              'está aprobado y la transferencia sigue pendiente.\n\n'
              '3. Al confirmar el pago con su fecha, el aviso pasa a ser DE '
              'pago y confirma la transferencia.\n\n'
              'Los correos no salen solos: tú eliges a quién y cuándo. Cada '
              'tercero recibe un solo correo con todas sus facturas de la '
              'planilla, en su correo de pagos. Quien ya lo recibió queda como '
              'Enviado y no se repite, salvo que lo selecciones de nuevo.',
              titulo: '¿Cómo se envían las confirmaciones?',
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!configurado)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Desarrollo debe elegir en Admin › Tesorería el buzón que envía los avisos.',
              style: TextStyle(color: Theme.of(dctx).colorScheme.error),
            ),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          tristate: true,
          value: sel.length == grupos.length ? true : (sel.isEmpty ? false : null),
          onChanged: (_) => setLocal(() {
            if (sel.length == grupos.length) {
              sel.clear();
            } else {
              sel.addAll(grupos.keys);
            }
          }),
          title: Text('Seleccionar todos (${grupos.length})'),
        ),
        const Divider(height: 1),
        PagedListSection<MapEntry<String, List<TesoreriaDato>>>(
          items: grupos.entries.toList(),
          etiqueta: 'terceros',
          itemBuilder: (context, g, _) {
            final t = ctx.tercero(g.key);
            final correo = '${t?['correoPagos'] ?? ''}';
            final e = estado(g.key);
            return CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: sel.contains(g.key),
              onChanged: (v) => setLocal(() => v == true ? sel.add(g.key) : sel.remove(g.key)),
              title: Text('${g.value.first['terceroNombre'] ?? t?['razonSocial'] ?? g.key}'),
              subtitle: Text(
                '${correo.isEmpty ? 'Sin correo de pagos' : correo} · ${copTesoreria(sumaCentavos(g.value))}',
              ),
              secondary: e.isEmpty ? null : EstadoTesoreriaChip(e),
            );
          },
        ),
        if (sel.any(enviado))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Algunos seleccionados ya recibieron el aviso: se les enviará de nuevo.',
              style: TextStyle(color: Colors.orange.shade800),
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
          ),
      ],
    ),
    acciones: (dctx, setLocal) => [
      TextButton(
        onPressed: enviando ? null : () => Navigator.pop(dctx),
        child: const Text('Cerrar'),
      ),
      FilledButton.icon(
        onPressed: !configurado || sel.isEmpty || enviando
            ? null
            : () async {
                setLocal(() {
                  enviando = true;
                  error = null;
                });
                try {
                  final r = await ctx.operar('enviarAvisosPago', {
                    'id': p['id'],
                    'nits': sel.toList(),
                    'reenviarNits': sel.where(enviado).toList(),
                    'estadoEsperado': estadoPlanilla(p),
                  });
                  await ctx.recargar();
                  if (dctx.mounted) Navigator.pop(dctx, r);
                } catch (e) {
                  error = mensajeErrorTesoreria(e);
                } finally {
                  if (dctx.mounted) setLocal(() => enviando = false);
                }
              },
        icon: enviando
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.send_outlined),
        label: Text('Enviar (${sel.length})'),
      ),
    ],
  );
  if (r != null && context.mounted) {
    final enviados = (r['enviados'] as num?)?.toInt() ?? 0;
    final fallidos = (r['fallidos'] as num?)?.toInt() ?? 0;
    avisoTesoreria(
      context,
      '$enviados aviso${enviados == 1 ? '' : 's'} enviado${enviados == 1 ? '' : 's'}'
      '${fallidos > 0 ? ' · $fallidos sin enviar (revisa el correo del tercero)' : ''}.',
      error: fallidos > 0 && enviados == 0,
    );
  }
}
