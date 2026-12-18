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
  });

  final String empresaId;
  final String firmaId;

  @override
  State<AvisosFirmaTesoreria> createState() => _AvisosFirmaTesoreriaState();
}

class _AvisosFirmaTesoreriaState extends State<AvisosFirmaTesoreria> {
  late final _servicio = TesoreriaService(widget.empresaId);
  late Future<TesoreriaDato> _detalle = _cargar();
  final _seleccionados = <String>{};
  bool _enviando = false;

  Future<TesoreriaDato> _cargar() =>
      _servicio.operar('detalleAvisosFirma', {'firmaId': widget.firmaId});

  Future<void> _enviar(TesoreriaDato p, {required bool pagada}) async {
    final confirmar = await confirmarTesoreria(
      context,
      titulo: pagada ? 'Enviar aviso de pago' : 'Enviar aviso para pago',
      mensaje: pagada
          ? 'Se enviará la confirmación y el detalle de la transferencia a ${_seleccionados.length} tercero(s).'
          : 'Se informará a ${_seleccionados.length} tercero(s) que Gerencia aprobó los documentos para pago.',
      aceptar: 'Enviar correo',
    );
    if (!confirmar || !mounted || _enviando) return;
    setState(() => _enviando = true);
    try {
      final avisos = p['avisos'] as Map? ?? const {};
      final tipo = pagada ? 'pago' : 'aprobacion';
      final r = await _servicio.operar('enviarAvisosPago', {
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
    return ExpansionTile(
      key: PageStorageKey(g.key),
      tilePadding: EdgeInsets.zero,
      title: Text(titulo.isEmpty ? g.key : titulo),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${g.key} · ${copTesoreria(sumaCentavos(g.value))}'),
          Text(correo.isEmpty ? 'Sin correo de pagos' : correo),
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
        if (opera)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _seleccionados.contains(g.key),
            title: Text(
              estado == 'enviado'
                  ? 'Seleccionar para enviar otro aviso'
                  : 'Seleccionar para enviar aviso',
            ),
            onChanged:
                _enviando || !correoValido(correo) || estado == 'enviando'
                ? null
                : (v) => setState(
                    () => v == true
                        ? _seleccionados.add(g.key)
                        : _seleccionados.remove(g.key),
                  ),
          ),
      ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${grupos.length} terceros · ${copTesoreria(sumaCentavos(filasTesoreria(p['lineas'])))}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(pagada ? 'Pago confirmado' : 'Aprobada para pago'),
        if (incompletas > 0)
          Text(
            'Hay $incompletas filas sin documento o valor verificable. Contrasta el detalle con el PDF.',
          ),
        if (grupos.isEmpty)
          const Text('Este PDF no tiene un detalle Excel utilizable.'),
        if (p['puedeEnviar'] == true && !configurado)
          const Text('Selecciona el buzón de avisos en Admin → Tesorería.'),
        if (opera && disponibles.isNotEmpty)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Seleccionar avisos pendientes'),
            value: _seleccionados.containsAll(disponibles),
            onChanged: _enviando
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
            itemBuilder: (_, g, _) => _tercero(g, p, opera),
          ),
        if (opera && grupos.isNotEmpty)
          FilledButton.tonalIcon(
            onPressed: _enviando || _seleccionados.isEmpty
                ? null
                : () => _enviar(p, pagada: pagada),
            icon: const Icon(Icons.mail_outline),
            label: Text(
              _enviando
                  ? 'Enviando…'
                  : 'Enviar avisos (${_seleccionados.length})',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Verificación y avisos de pago',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          FutureBuilder<TesoreriaDato>(
            future: _detalle,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mensajeErrorTesoreria(snapshot.error!)),
                    TextButton(
                      onPressed: () => setState(() => _detalle = _cargar()),
                      child: const Text('Actualizar detalle'),
                    ),
                  ],
                );
              }
              return _contenido(snapshot.data!);
            },
          ),
        ],
      ),
    ),
  );
}
