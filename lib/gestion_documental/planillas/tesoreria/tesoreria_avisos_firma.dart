import 'package:flutter/material.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

class AvisosFirmaTesoreria extends StatefulWidget {
  const AvisosFirmaTesoreria({
    super.key,
    required this.empresaId,
    required this.firmaId,
    this.onPagoConfirmado,
    this.operar,
    this.abiertoInicialmente = false,
  });

  final String empresaId;
  final String firmaId;
  final Future<void> Function()? onPagoConfirmado;
  final OperarTesoreria? operar;
  final bool abiertoInicialmente;

  @override
  State<AvisosFirmaTesoreria> createState() => _AvisosFirmaTesoreriaState();
}

class _AvisosFirmaTesoreriaState extends State<AvisosFirmaTesoreria> {
  late final _servicio = TesoreriaService(widget.empresaId);
  OperarTesoreria get _operar => widget.operar ?? _servicio.operar;
  late Future<TesoreriaDato> _detalle = _cargar();
  final _seleccionados = <String>{};
  var _enviando = false;
  var _confirmando = false;
  late var _abierto = widget.abiertoInicialmente;
  bool get _ocupado => _enviando || _confirmando;

  Future<TesoreriaDato> _cargar() =>
      _operar('detalleAvisosFirma', {'firmaId': widget.firmaId});

  Future<void> _confirmarPago(TesoreriaDato p) async {
    final id = (p['solicitud'] as Map?)?['id'];
    if (_ocupado || id is! String || id.isEmpty) return;
    final fecha = await solicitarConfirmacionPagoTesoreria(
      context,
      hoyIso: '${p['hoy'] ?? ''}',
      numero: p['numero'],
      totalCentavos: sumaCentavos(filasTesoreria(p['lineas'])),
    );
    if (fecha == null || !mounted || _ocupado) return;
    setState(() => _confirmando = true);
    try {
      await _operar('confirmarPago', {'id': id, 'fechaPago': fecha});
      if (!mounted) return;
      avisoTesoreria(
        context,
        'Pago confirmado. Puedes enviar el aviso por correo.',
      );
      setState(() {
        _seleccionados.clear();
        _detalle = _cargar();
      });
      try {
        await widget.onPagoConfirmado?.call();
      } catch (e) {
        if (mounted) {
          avisoTesoreria(
            context,
            'Pago registrado. Actualiza Tesorería para ver el saldo vigente.',
            error: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _confirmando = false);
    }
  }

  Future<void> _enviar(TesoreriaDato p, {required bool pagada}) async {
    final confirmar = await confirmarTesoreria(
      context,
      titulo: pagada ? 'Enviar aviso de pago' : 'Enviar aviso para pago',
      mensaje: pagada
          ? 'Se enviará la confirmación y el detalle de la transferencia a ${_seleccionados.length} tercero(s).'
          : 'Se informará a ${_seleccionados.length} tercero(s) que Gerencia aprobó los documentos para pago.',
      aceptar: 'Enviar correo',
    );
    if (!confirmar || !mounted || _ocupado) return;
    setState(() => _enviando = true);
    try {
      final avisos = p['avisos'] as Map? ?? const {};
      final tipo = pagada ? 'pago' : 'aprobacion';
      final r = await _operar('enviarAvisosPago', {
        ...Map<String, dynamic>.from(p['solicitud'] as Map),
        'nits': _seleccionados.toList(),
        'estadoEsperado': p['estadoVisible'],
        'reenviarNits': [
          for (final nit in _seleccionados)
            if ((avisos[nit] as Map?)?['estado'] == 'enviado' &&
                ((avisos[nit] as Map?)?['tipo'] ?? 'pago') == tipo)
              nit,
        ],
      });
      if (!mounted) return;
      avisoTesoreria(
        context,
        "${r['enviados']} enviados · ${r['fallidos']} fallidos · ${r['omitidos']} omitidos.",
        error: r['fallidos'] != 0,
      );
      setState(() {
        _seleccionados.clear();
        _detalle = _cargar();
      });
    } catch (e) {
      if (mounted) {
        avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _tercero(
    MapEntry<String, List<TesoreriaDato>> g,
    TesoreriaDato p,
    bool opera,
  ) {
    final correo = '${(p['correos'] as Map?)?[g.key] ?? ''}';
    final aviso = (p['avisos'] as Map?)?[g.key] as Map?;
    final estado = '${aviso?['estado'] ?? ''}';
    final titulo = '${g.value.first['terceroNombre'] ?? ''}'.trim();
    final seleccionado = _seleccionados.contains(g.key);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      color: seleccionado
          ? Theme.of(context).colorScheme.primaryContainer
          : null,
      child: ExpansionTile(
        key: PageStorageKey(g.key),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: opera
            ? Checkbox(
                semanticLabel:
                    'Seleccionar correo de ${titulo.isEmpty ? g.key : titulo}',
                value: seleccionado,
                onChanged:
                    _ocupado || !correoValido(correo) || estado == 'enviando'
                    ? null
                    : (v) => setState(
                        () => v == true
                            ? _seleccionados.add(g.key)
                            : _seleccionados.remove(g.key),
                      ),
              )
            : null,
        title: Text(
          titulo.isEmpty ? g.key : titulo,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('${g.key} · ${copTesoreria(sumaCentavos(g.value))}'),
                Text(correo.isEmpty ? 'Sin correo de pagos' : correo),
              ],
            ),
            if (estado.isNotEmpty) ...[
              const SizedBox(height: 4),
              EstadoTesoreriaChip(estado),
              if (aviso?['tipo'] == 'aprobacion') const Text('Aviso para pago'),
              if ('${aviso?['error'] ?? ''}'.isNotEmpty)
                Text('${aviso!['error']}'),
            ],
          ],
        ),
        children: [
          for (final l in g.value)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${l['factura']}'.trim().isEmpty
                    ? 'Documento sin referencia'
                    : '${l['factura']}',
              ),
              subtitle: Text('Neto · ${copTesoreria(l['valorCentavos'])}'),
            ),
        ],
      ),
    );
  }

  Widget _contenido(TesoreriaDato p) {
    final grupos = lineasPorTercero(p);
    final correos = p['correos'] as Map? ?? const {};
    final avisos = p['avisos'] as Map? ?? const {};
    final incompletas = (p['filasIncompletas'] as num?)?.toInt() ?? 0;
    final pagada = estadoPlanilla(p) == 'pagada';
    final configurado = p['correoConfigurado'] == true;
    final opera = p['puedeEnviar'] == true && configurado && incompletas == 0;
    final disponibles = {
      for (final nit in grupos.keys)
        if (correoValido('${correos[nit] ?? ''}') &&
            (avisos[nit] as Map?)?['estado'] != 'enviando' &&
            !((avisos[nit] as Map?)?['estado'] == 'enviado' &&
                ((avisos[nit] as Map?)?['tipo'] ?? 'pago') ==
                    (pagada ? 'pago' : 'aprobacion')))
          nit,
    };
    final tema = Theme.of(context);
    final estadoPago = pagada ? 'Pago confirmado' : 'Aprobada para pago';
    final fechaPago = '${p['fechaPago'] ?? ''}';
    final resumen = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: [
        Chip(
          avatar: Icon(
            pagada ? Icons.verified_outlined : Icons.fact_check_outlined,
            size: 17,
          ),
          label: Text(
            fechaPago.isEmpty
                ? estadoPago
                : '$estadoPago · ${fechaCorta(fechaPago)}',
          ),
          backgroundColor: pagada
              ? tema.colorScheme.tertiaryContainer
              : tema.colorScheme.primaryContainer,
        ),
        Text(
          '${grupos.length} terceros · ${copTesoreria(sumaCentavos(filasTesoreria(p['lineas'])))}',
          style: tema.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
    final acciones = Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (p['puedeConfirmarPago'] == true)
          FilledButton.icon(
            onPressed: _ocupado ? null : () => _confirmarPago(p),
            icon: const Icon(Icons.check_circle_outline),
            label: Text(_confirmando ? 'Confirmando…' : 'Confirmar pago'),
          ),
        if (p['puedeEnviar'] == true && grupos.isNotEmpty)
          OutlinedButton.icon(
            onPressed: !opera || _ocupado || _seleccionados.isEmpty
                ? null
                : () => _enviar(p, pagada: pagada),
            icon: const Icon(Icons.mail_outline),
            label: Text(
              _enviando
                  ? 'Enviando…'
                  : 'Enviar correo (${_seleccionados.length})',
            ),
          ),
      ],
    );
    final detalle = [
      if (incompletas > 0)
        Text(
          'Hay $incompletas filas sin documento o valor verificable. Contrasta el detalle con el PDF.',
        ),
      if (grupos.isEmpty)
        const Text('Este PDF no tiene un detalle Excel utilizable.'),
      if (p['puedeEnviar'] == true && !configurado)
        const Text('Falta asignar el buzón remitente de esta empresa en Admin → Tesorería.'),
      if (opera && disponibles.isNotEmpty)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Seleccionar avisos pendientes'),
          value: _seleccionados.containsAll(disponibles),
          onChanged: _ocupado
              ? null
              : (v) => setState(() {
                  if (v == true) {
                    _seleccionados.addAll(disponibles);
                  } else {
                    _seleccionados.removeAll(disponibles);
                  }
                }),
        ),
      if (grupos.isNotEmpty)
        PagedListSection<MapEntry<String, List<TesoreriaDato>>>(
          items: grupos.entries.toList(),
          etiqueta: 'terceros',
          barraArriba: true,
          itemBuilder: (_, g, _) => _tercero(g, p, opera),
        ),
    ];
    if (!_abierto) return SingleChildScrollView(child: resumen);
    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context, 960) && c.maxHeight >= 135;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (amplia)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 6,
                children: [resumen, acciones],
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (!amplia) ...[
                    resumen,
                    const SizedBox(height: 6),
                    acciones,
                  ],
                  ...detalle,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    elevation: 5,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 3, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.fact_check_outlined,
                color: Theme.of(context).colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Verificación de pagos',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: _abierto
                    ? 'Plegar verificación de pagos'
                    : 'Mostrar verificación de pagos',
                icon: Icon(_abierto ? Icons.expand_more : Icons.expand_less),
                onPressed: () => setState(() => _abierto = !_abierto),
              ),
            ],
          ),
          Flexible(
            child: FutureBuilder<TesoreriaDato>(
              future: _detalle,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(mensajeErrorTesoreria(snapshot.error!)),
                        TextButton(
                          onPressed: () => setState(() => _detalle = _cargar()),
                          child: const Text('Actualizar detalle'),
                        ),
                      ],
                    ),
                  );
                }
                return _contenido(snapshot.data!);
              },
            ),
          ),
        ],
      ),
    ),
  );
}
