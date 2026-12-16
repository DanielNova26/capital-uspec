// Cuentas por pagar: facturas por tercero y cartera por edades.
//
// Las facturas usadas (en planilla o pagadas) siguen visibles en gris. Las
// pendientes se seleccionan para preparar una planilla o agregarlas a una
// planilla en borrador.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_excel.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_planillas.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

enum FiltroCuentas { pendientes, enPlanilla, pagadas, todas }

enum VistaCuentas { facturas, edades, anticipos }

class CuentasTab extends StatefulWidget {
  const CuentasTab({super.key, required this.ctx, this.onIrPlanillas});
  final TesoreriaCtx ctx;
  final VoidCallback? onIrPlanillas;

  @override
  State<CuentasTab> createState() => _CuentasTabState();
}

class _CuentasTabState extends State<CuentasTab> {
  var _vista = VistaCuentas.facturas;
  var _anticiposConSaldo = true;
  var _filtro = FiltroCuentas.pendientes;
  var _agrupacion = AgrupacionCartera.edad;
  var _q = '';
  var _soloVencidas = false;
  var _ocupado = false;
  final _sel = <String>{};

  TesoreriaCtx get ctx => widget.ctx;
  List<TesoreriaDato> get _cuentas => ctx.filas('cuentas');

  Future<void> _ejecutar(Future<void> Function() accion) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await accion();
    } catch (e) {
      if (mounted) avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _guardarArchivo(String nombre, Uint8List bytes, {MimeType tipo = MimeType.microsoftExcel, String ext = 'xlsx'}) =>
      _ejecutar(() async {
        await FileSaver.instance.saveFile(
          name: nombre,
          bytes: bytes,
          fileExtension: ext,
          mimeType: tipo,
        );
      });

  Set<String> get _nombresEmpresa => {
    ctx.empresaId,
    ctx.empresaNombre,
    ...((ctx.data['nombresEmpresa'] as List?) ?? const []).map((n) => '$n'),
    if ('${ctx.config['empresaExcel'] ?? ''}'.isNotEmpty) '${ctx.config['empresaExcel']}',
  };

  Future<void> _importar() => _ejecutar(() async {
    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    final bytes = file?.files.single.bytes;
    if (bytes == null || !mounted) return;
    if (bytes.length > 15 * 1024 * 1024) {
      throw StateError('Usa un archivo de hasta 15 MB.');
    }
    final r = leerCuentasTesoreria(bytes, nombresEmpresa: _nombresEmpresa);
    final total = r.filas.fold<int>(0, (s, f) => s + (f['saldoCentavos'] as int));
    final totalAnticipos = r.anticipos.fold<int>(0, (s, f) => s + (f['valorCentavos'] as int));
    final desconocidos = r.filas.map((f) => '${f['nit']}').where((n) => ctx.tercero(n) == null).toSet();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: const Text('Revisar antes de cargar'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.filas.length} facturas · ${copTesoreria(total)}',
                  style: Theme.of(dctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (r.anticipos.isNotEmpty)
                  Text(
                    '${r.anticipos.length} saldos a favor · ${copTesoreria(totalAnticipos)}: '
                    'se cargan como anticipos para cruzarlos con sus facturas.',
                  ),
                if (r.incidencias.isNotEmpty)
                  Text('${r.incidencias.length} filas omitidas o con incidencias.'),
                if (desconocidos.isNotEmpty)
                  Text(
                    '${desconocidos.length} terceros aún no están en Terceros: se cargan para '
                    'el informe por edades; completa sus datos antes de pagarles.',
                    style: TextStyle(color: Colors.orange.shade800),
                  ),
                const Text('Las facturas ya cargadas se omiten; nunca se cambian sus saldos.'),
                const SizedBox(height: 12),
                for (final f in r.filas.take(10))
                  Text(
                    '${f['tercero'] ?? f['nit']} · ${f['factura']} · vence ${fechaCorta(f['vencimiento'])} · ${copTesoreria(f['saldoCentavos'])}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (r.filas.length > 10) Text('… y ${r.filas.length - 10} más.'),
                if (r.incidencias.isNotEmpty) ...[
                  const Divider(),
                  for (final i in r.incidencias.take(15)) Text(i, style: Theme.of(dctx).textTheme.bodySmall),
                  if (r.incidencias.length > 15) const Text('Descarga el informe para verlas todas.'),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (r.incidencias.isNotEmpty)
            TextButton(
              onPressed: () => FileSaver.instance.saveFile(
                name: 'incidencias_cuentas_por_pagar',
                bytes: Uint8List.fromList(utf8.encode(r.incidencias.join('\n'))),
                fileExtension: 'txt',
                mimeType: MimeType.text,
              ),
              child: const Text('Informe'),
            ),
          TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: r.filas.isEmpty && r.anticipos.isEmpty ? null : () => Navigator.pop(dctx, true),
            child: const Text('Cargar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var creadas = 0;
    var omitidas = 0;
    var anticipos = 0;
    try {
      for (var i = 0; i < r.filas.length; i += 150) {
        final res = await ctx.operar('importarCuentas', {
          'origen': 'excel',
          'filas': r.filas.skip(i).take(150).toList(),
        });
        creadas += (res['creadas'] as num).toInt();
        omitidas += (res['omitidas'] as num).toInt();
      }
      for (var i = 0; i < r.anticipos.length; i += 150) {
        final res = await ctx.operar('importarAnticipos', {
          'filas': r.anticipos.skip(i).take(150).toList(),
        });
        anticipos += (res['creados'] as num).toInt();
      }
    } catch (e) {
      throw StateError(
        'Se guardaron $creadas facturas antes del error: ${mensajeErrorTesoreria(e)} '
        'Puedes reintentar: no se duplican.',
      );
    } finally {
      await ctx.recargar();
    }
    if (mounted) {
      avisoTesoreria(
        context,
        '$creadas facturas cargadas · $omitidas ya existían'
        '${r.anticipos.isEmpty ? '' : ' · $anticipos anticipos nuevos'}.',
      );
    }
  });

  Future<void> _manual() async {
    TesoreriaDato? tercero;
    final factura = TextEditingController();
    final valor = TextEditingController();
    final saldo = TextEditingController();
    final centro = TextEditingController();
    var fechaFactura = ctx.hoyIso;
    var vencimiento = ctx.hoyIso;
    final form = GlobalKey<FormState>();
    var guardando = false;
    String? error;
    final r = await mostrarFormularioTesoreria<bool>(
      context,
      titulo: 'Registrar factura',
      cuerpo: (dctx, setLocal) {
        Widget fecha(String etiqueta, String valor, ValueChanged<String> fijar) => InputDecorator(
          decoration: InputDecoration(labelText: etiqueta),
          child: InkWell(
            onTap: () async {
              final f = await elegirFechaTesoreria(dctx, valor);
              if (f != null) setLocal(() => fijar(f));
            },
            child: Row(
              children: [
                Expanded(child: Text(fechaCorta(valor))),
                const Icon(Icons.calendar_month_outlined, size: 18),
              ],
            ),
          ),
        );
        return Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Autocomplete<TesoreriaDato>(
                displayStringForOption: (t) => '${t['razonSocial']} · ${t['documento']}',
                optionsBuilder: (v) {
                  final q = v.text.trim().toLowerCase();
                  if (q.length < 2) return const Iterable.empty();
                  return ctx.terceros
                      .where((t) => '${t['razonSocial']} ${t['documento']}'.toLowerCase().contains(q))
                      .take(30);
                },
                onSelected: (t) => setLocal(() => tercero = t),
                fieldViewBuilder: (c, control, foco, enviar) => TextFormField(
                  controller: control,
                  focusNode: foco,
                  decoration: const InputDecoration(
                    labelText: 'Tercero',
                    hintText: 'Escribe nombre o NIT',
                    prefixIcon: Icon(Icons.search),
                  ),
                  validator: (_) => tercero == null ? 'Elige el tercero de la lista' : null,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: factura,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Número de factura'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Escribe la factura' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: fecha('Fecha de factura', fechaFactura, (f) => fechaFactura = f)),
                  const SizedBox(width: 12),
                  Expanded(child: fecha('Fecha de vencimiento', vencimiento, (f) => vencimiento = f)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: valor,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      decoration: const InputDecoration(labelText: 'Valor factura', prefixText: r'$ '),
                      validator: (v) => (centavosDesdeTexto(v ?? '') ?? 0) > 0 ? null : 'Valor',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: saldo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      decoration: const InputDecoration(
                        labelText: 'Saldo por pagar',
                        prefixText: r'$ ',
                        helperText: 'Vacío = valor factura',
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty || (centavosDesdeTexto(v!) ?? 0) > 0
                          ? null
                          : 'Saldo',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: centro,
                decoration: const InputDecoration(labelText: 'Centro de costo (opcional)'),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
                ),
            ],
          ),
        );
      },
      acciones: (dctx, setLocal) => [
        TextButton(onPressed: guardando ? null : () => Navigator.pop(dctx), child: const Text('Cancelar')),
        FilledButton.icon(
          onPressed: guardando
              ? null
              : () async {
                  if (!form.currentState!.validate()) return;
                  setLocal(() {
                    guardando = true;
                    error = null;
                  });
                  try {
                    final v = centavosDesdeTexto(valor.text)!;
                    final s = saldo.text.trim().isEmpty ? v : centavosDesdeTexto(saldo.text)!;
                    final res = await ctx.operar('importarCuentas', {
                      'origen': 'manual',
                      'filas': [
                        {
                          'empresaOrigen': ctx.empresaNombre,
                          'nit': tercero!['documento'],
                          'tercero': tercero!['razonSocial'],
                          'factura': factura.text.trim().toUpperCase(),
                          'fechaFactura': fechaFactura,
                          'vencimiento': vencimiento,
                          'valorFacturaCentavos': v,
                          'saldoCentavos': s,
                          'centroCosto': centro.text.trim(),
                        },
                      ],
                    });
                    if ((res['creadas'] as num?) == 0) {
                      throw StateError('Esa factura ya estaba registrada para el tercero.');
                    }
                    await ctx.recargar();
                    if (dctx.mounted) Navigator.pop(dctx, true);
                  } catch (e) {
                    error = mensajeErrorTesoreria(e);
                  } finally {
                    if (dctx.mounted) setLocal(() => guardando = false);
                  }
                },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Registrar'),
        ),
      ],
    );
    if (r == true && mounted) avisoTesoreria(context, 'Factura registrada como pendiente.');
  }

  Future<void> _registrarAnticipo() async {
    TesoreriaDato? tercero;
    final valor = TextEditingController();
    final descripcion = TextEditingController();
    var fecha = ctx.hoyIso;
    var guardando = false;
    String? error;
    final r = await mostrarFormularioTesoreria<bool>(
      context,
      titulo: 'Registrar anticipo',
      cuerpo: (dctx, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Anticipo ya pagado al tercero por fuera de una planilla. Queda como '
            'saldo a favor para cruzarlo con sus facturas. Para pagar un anticipo '
            'nuevo, agrégalo como línea de anticipo en una planilla.',
          ),
          const SizedBox(height: 12),
          Autocomplete<TesoreriaDato>(
            displayStringForOption: (t) => '${t['razonSocial']} · ${t['documento']}',
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              if (q.length < 2) return const Iterable.empty();
              return ctx.terceros
                  .where((t) => '${t['razonSocial']} ${t['documento']}'.toLowerCase().contains(q))
                  .take(30);
            },
            onSelected: (t) => setLocal(() => tercero = t),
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: valor,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: const InputDecoration(labelText: 'Valor', prefixText: r'$ '),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Fecha'),
                  child: InkWell(
                    onTap: () async {
                      final f = await elegirFechaTesoreria(dctx, fecha, ultima: ctx.hoy);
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
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: descripcion,
            decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
            ),
        ],
      ),
      acciones: (dctx, setLocal) => [
        TextButton(onPressed: guardando ? null : () => Navigator.pop(dctx), child: const Text('Cancelar')),
        FilledButton.icon(
          onPressed: guardando
              ? null
              : () async {
                  final v = centavosDesdeTexto(valor.text) ?? 0;
                  if (tercero == null || v <= 0) {
                    setLocal(() => error = 'Elige el tercero y escribe el valor.');
                    return;
                  }
                  setLocal(() {
                    guardando = true;
                    error = null;
                  });
                  try {
                    await ctx.operar('registrarAnticipo', {
                      'nit': tercero!['documento'],
                      'tipoDocumento': tercero!['tipoDocumento'] ?? 'NIT',
                      'valorCentavos': v,
                      'fecha': fecha,
                      'descripcion': descripcion.text.trim(),
                    });
                    await ctx.recargar();
                    if (dctx.mounted) Navigator.pop(dctx, true);
                  } catch (e) {
                    error = mensajeErrorTesoreria(e);
                  } finally {
                    if (dctx.mounted) setLocal(() => guardando = false);
                  }
                },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Registrar'),
        ),
      ],
    );
    if (r == true && mounted) avisoTesoreria(context, 'Anticipo registrado.');
  }

  Future<void> _cruzar(TesoreriaDato a) async {
    final facturas = _cuentas
        .where((c) => c['nit'] == a['nit'] && c['estado'] == 'pendiente')
        .toList()
      ..sort((x, y) => '${x['vencimiento']}'.compareTo('${y['vencimiento']}'));
    if (facturas.isEmpty) {
      avisoTesoreria(context, 'El tercero no tiene facturas pendientes para cruzar.', error: true);
      return;
    }
    final disponible = (a['disponibleCentavos'] as num?)?.toInt() ?? 0;
    var factura = facturas.first;
    final valor = TextEditingController();
    void sugerir() {
      final saldo = (factura['saldoCentavos'] as num?)?.toInt() ?? 0;
      valor.text = copTesoreria(saldo < disponible ? saldo : disponible).replaceAll(r'$ ', '');
    }

    sugerir();
    var guardando = false;
    String? error;
    final r = await mostrarFormularioTesoreria<bool>(
      context,
      titulo: 'Cruzar anticipo con factura',
      cuerpo: (dctx, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${a['terceroNombre']} · disponible ${copTesoreria(disponible)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: '${factura['id']}',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Factura pendiente'),
            items: [
              for (final f in facturas)
                DropdownMenuItem(
                  value: '${f['id']}',
                  child: Text(
                    '${f['factura']} · vence ${fechaCorta(f['vencimiento'])} · ${copTesoreria(f['saldoCentavos'])}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setLocal(() {
              factura = facturas.firstWhere((f) => f['id'] == v);
              sugerir();
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: const InputDecoration(
              labelText: 'Valor a cruzar',
              prefixText: r'$ ',
              helperText: 'Baja el saldo de la factura y del anticipo; no genera transferencia.',
              helperMaxLines: 2,
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
            ),
        ],
      ),
      acciones: (dctx, setLocal) => [
        TextButton(onPressed: guardando ? null : () => Navigator.pop(dctx), child: const Text('Cancelar')),
        FilledButton.icon(
          onPressed: guardando
              ? null
              : () async {
                  final v = centavosDesdeTexto(valor.text) ?? 0;
                  if (v <= 0) {
                    setLocal(() => error = 'Escribe el valor a cruzar.');
                    return;
                  }
                  setLocal(() {
                    guardando = true;
                    error = null;
                  });
                  try {
                    await ctx.operar('cruzarAnticipo', {
                      'cuentaId': factura['id'],
                      'anticipoId': a['id'],
                      'valorCentavos': v,
                    });
                    await ctx.recargar();
                    if (dctx.mounted) Navigator.pop(dctx, true);
                  } catch (e) {
                    error = mensajeErrorTesoreria(e);
                  } finally {
                    if (dctx.mounted) setLocal(() => guardando = false);
                  }
                },
          icon: const Icon(Icons.compare_arrows),
          label: const Text('Cruzar'),
        ),
      ],
    );
    if (r == true && mounted) avisoTesoreria(context, 'Anticipo cruzado con la factura.');
  }

  Future<void> _prepararPlanilla({TesoreriaDato? existente}) async {
    final seleccion = _cuentas.where((c) => _sel.contains(c['id'])).toList();
    final r = await dialogoPlanillaTesoreria(context, ctx, existente: existente, cuentas: seleccion);
    if (r == null || !mounted) return;
    setState(_sel.clear);
    avisoTesoreria(
      context,
      existente == null
          ? 'Planilla N.º ${r['numero']} creada en borrador.'
          : 'Facturas agregadas a la planilla N.º ${existente['numero']}.',
    );
    widget.onIrPlanillas?.call();
  }

  bool _pasa(TesoreriaDato c) {
    final estado = '${c['estado']}';
    final okEstado = switch (_filtro) {
      FiltroCuentas.pendientes => estado == 'pendiente',
      FiltroCuentas.enPlanilla => estado == 'reservada',
      FiltroCuentas.pagadas => estado == 'pagada',
      FiltroCuentas.todas => true,
    };
    if (!okEstado) return false;
    if (_soloVencidas && diasVencidos(c['vencimiento'], ctx.hoy) <= 0) return false;
    final q = _q.trim().toLowerCase();
    return q.isEmpty ||
        '${c['nit']} ${c['proveedorNombre']} ${c['factura']} ${c['deudor']}'.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final amplia = anchoAmplio(c, context);
      return ListView(
        padding: EdgeInsets.all(amplia ? 24 : 16),
        children: [
          EncabezadoTesoreria(
            titulo: 'Cuentas por pagar',
            ayuda:
                'Carga el Excel de cuentas por pagar (plantilla o la hoja DATOS) '
                'o registra una factura. El concepto se elige al preparar la '
                'planilla. Las facturas en planilla o pagadas se ven en gris. '
                'Edades: CORRIENTE = aún no vence; luego 1-10, 11-20, 21-30, '
                '31-60 y más de 60 días vencida. Un pago parcial (abono) deja '
                'la factura pendiente con su nuevo saldo. Anticipos: saldo a '
                'favor del tercero (del Excel con saldo negativo, registrado o '
                'pagado en planilla) que se cruza con sus facturas.',
            acciones: [
              if (ctx.puedeOperar)
                FilledButton.icon(
                  onPressed: _ocupado ? null : _importar,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Cargar Excel'),
                ),
              if (ctx.puedeOperar)
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _manual,
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar factura'),
                ),
              PopupMenuButton<String>(
                tooltip: 'Descargas',
                onSelected: (v) => v == 'plantilla'
                    ? _guardarArchivo('plantilla_cuentas_por_pagar', plantillaCuentasTesoreria(ctx.empresaNombre))
                    : _guardarArchivo(
                        'cuentas_por_pagar_por_edades_${ctx.hoyIso}',
                        informeCarteraTesoreria(_cuentas, hoy: ctx.hoy, categoriaPorNit: ctx.categoriaPorNit),
                      ),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'plantilla', child: Text('Plantilla Excel')),
                  PopupMenuItem(value: 'edades', child: Text('Informe por edades (Excel)')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.download_outlined), SizedBox(width: 6), Text('Descargas')],
                  ),
                ),
              ),
            ],
          ),
          if (_ocupado) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          if (amplia && _vista == VistaCuentas.facturas) ...[
            FilaKpi([
              KpiTesoreria(
                titulo: 'Pendiente de pago',
                valor: copTesoreria(
                  sumaCentavos(
                    _cuentas.where((c) => c['estado'] == 'pendiente'),
                    'saldoCentavos',
                  ),
                ),
                icono: Icons.account_balance_wallet_outlined,
              ),
              KpiTesoreria(
                titulo: 'Saldo vencido pendiente',
                valor: copTesoreria(
                  sumaCentavos(
                    _cuentas.where(
                      (c) =>
                          c['estado'] == 'pendiente' &&
                          diasVencidos(c['vencimiento'], ctx.hoy) > 0,
                    ),
                    'saldoCentavos',
                  ),
                ),
                color: const Color(0xFFB45309),
                icono: Icons.event_busy_outlined,
              ),
              KpiTesoreria(
                titulo: 'Reservado en planillas',
                valor: copTesoreria(
                  sumaCentavos(
                    _cuentas.where((c) => c['estado'] == 'reservada'),
                    'saldoCentavos',
                  ),
                ),
                color: const Color(0xFF047857),
                icono: Icons.playlist_add_check,
              ),
            ]),
            const SizedBox(height: 16),
          ],
          // En pantallas angostas las tres vistas se acomodan en varias filas.
          if (amplia)
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<VistaCuentas>(
                segments: [
                  for (final v in VistaCuentas.values)
                    ButtonSegment(value: v, icon: Icon(_iconoVista(v)), label: Text(_nombreVista(v))),
                ],
                selected: {_vista},
                onSelectionChanged: (s) => setState(() => _vista = s.first),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in VistaCuentas.values)
                  ChoiceChip(
                    selected: _vista == v,
                    showCheckmark: false,
                    avatar: Icon(_iconoVista(v), size: 18),
                    label: Text(_nombreVista(v)),
                    onSelected: (_) => setState(() => _vista = v),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          ...switch (_vista) {
            VistaCuentas.facturas => _vistaFacturas(amplia),
            VistaCuentas.edades => [_vistaEdades(amplia)],
            VistaCuentas.anticipos => _vistaAnticipos(amplia),
          },
        ],
      );
    },
  );

  List<Widget> _vistaFacturas(bool amplia) {
    final todas = _cuentas;
    final lista = todas.where(_pasa).toList()
      ..sort((a, b) => '${a['vencimiento']}'.compareTo('${b['vencimiento']}'));
    final conteo = {
      for (final f in FiltroCuentas.values)
        f: todas.where((c) => switch (f) {
          FiltroCuentas.pendientes => c['estado'] == 'pendiente',
          FiltroCuentas.enPlanilla => c['estado'] == 'reservada',
          FiltroCuentas.pagadas => c['estado'] == 'pagada',
          FiltroCuentas.todas => true,
        }).length,
    };
    final seleccion = todas.where((c) => _sel.contains(c['id'])).toList();
    final borradores = ctx.planillas.where((p) => estadoPlanilla(p) == 'borrador').toList()
      ..sort((a, b) => ((b['numero'] as num?) ?? 0).compareTo((a['numero'] as num?) ?? 0));
    final gris = Theme.of(context).colorScheme.outline;

    Widget celda(TesoreriaDato c, String t, {bool negrita = false, double? ancho}) {
      final txt = Text(
        t,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: cuentaUsada(c) ? gris : null,
          fontWeight: negrita ? FontWeight.w700 : null,
        ),
      );
      return ancho == null ? txt : SizedBox(width: ancho, child: txt);
    }

    String dias(TesoreriaDato c) {
      final d = diasVencidos(c['vencimiento'], ctx.hoy);
      return d > 0 ? '$d vencida' : (d == 0 ? 'Vence hoy' : 'Faltan ${-d}');
    }

    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in FiltroCuentas.values)
            ChoiceChip(
              selected: _filtro == f,
              onSelected: (_) => setState(() => _filtro = f),
              label: Text('${switch (f) {
                FiltroCuentas.pendientes => 'Pendientes',
                FiltroCuentas.enPlanilla => 'En planilla',
                FiltroCuentas.pagadas => 'Pagadas',
                FiltroCuentas.todas => 'Todas',
              }} (${conteo[f]})'),
            ),
          FilterChip(
            selected: _soloVencidas,
            onSelected: (v) => setState(() => _soloVencidas = v),
            label: const Text('Solo vencidas'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        decoration: const InputDecoration(
          labelText: 'Buscar tercero, NIT o factura',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => setState(() => _q = v),
      ),
      const SizedBox(height: 12),
      if (ctx.puedeOperar && seleccion.isNotEmpty)
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  '${seleccion.length} factura${seleccion.length == 1 ? '' : 's'} · ${copTesoreria(sumaCentavos(seleccion, 'saldoCentavos'))}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _prepararPlanilla(),
                      icon: const Icon(Icons.playlist_add),
                      label: const Text('Nueva planilla'),
                    ),
                    if (borradores.isNotEmpty)
                      PopupMenuButton<TesoreriaDato>(
                        tooltip: 'Agregar a una planilla en borrador',
                        onSelected: (p) => _prepararPlanilla(existente: p),
                        itemBuilder: (_) => [
                          for (final p in borradores.take(20))
                            PopupMenuItem(
                              value: p,
                              child: Text('N.º ${p['numero']} · ${p['nombre']}'),
                            ),
                        ],
                        child: const Chip(
                          avatar: Icon(Icons.playlist_add_check, size: 18),
                          label: Text('Agregar a planilla N.º…'),
                        ),
                      ),
                    TextButton(onPressed: () => setState(_sel.clear), child: const Text('Limpiar')),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (lista.isEmpty)
        const VacioTesoreria('No hay facturas con este filtro.', icono: Icons.receipt_long_outlined)
      else if (amplia)
        tablaHorizontal(
          PagedDataTable(
            etiqueta: 'facturas',
            tabla: DataTable(
              columnSpacing: 18,
              showCheckboxColumn: ctx.puedeOperar,
              columns: [
                const DataColumn(label: Text('Tercero')),
                const DataColumn(label: Text('Factura')),
                const DataColumn(label: Text('Fecha factura')),
                const DataColumn(label: Text('Vencimiento')),
                const DataColumn(label: Text('Días')),
                const DataColumn(label: Text('Valor factura'), numeric: true),
                const DataColumn(label: Text('Saldo'), numeric: true),
                const DataColumn(label: Text('Estado')),
                if (ctx.puedeEliminar) const DataColumn(label: Text('')),
              ],
              rows: [
                for (final c in lista)
                  DataRow(
                    selected: _sel.contains(c['id']),
                    onSelectChanged: !ctx.puedeOperar || cuentaUsada(c)
                        ? null
                        : (v) => setState(() => v == true ? _sel.add('${c['id']}') : _sel.remove(c['id'])),
                    cells: [
                      DataCell(
                        SizedBox(
                          width: 240,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              celda(c, '${c['proveedorNombre']}', negrita: true),
                              Text(
                                '${c['nit']}${ctx.tercero(c['nit']) == null ? ' · sin datos de pago' : ''}',
                                style: TextStyle(fontSize: 11, color: gris),
                              ),
                            ],
                          ),
                        ),
                      ),
                      DataCell(celda(c, '${c['factura']}')),
                      DataCell(celda(c, fechaCorta(c['fechaFactura']))),
                      DataCell(celda(c, fechaCorta(c['vencimiento']))),
                      DataCell(celda(c, cuentaUsada(c) ? '' : dias(c))),
                      DataCell(celda(c, copTesoreria(c['valorFacturaCentavos'] ?? c['saldoCentavos']))),
                      DataCell(celda(c, copTesoreria(c['saldoCentavos']), negrita: true)),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            EstadoTesoreriaChip('${c['estado']}'),
                            if (abonadoCuenta(c) > 0)
                              Text('Abonado ${copTesoreria(abonadoCuenta(c))}', style: TextStyle(fontSize: 11, color: gris)),
                          ],
                        ),
                      ),
                      if (ctx.puedeEliminar) DataCell(_borrarFactura(c)),
                    ],
                  ),
              ],
            ),
          ),
        )
      else
        PagedListSection<TesoreriaDato>(
          items: lista,
          etiqueta: 'facturas',
          itemBuilder: (context, c, _) {
            final usada = cuentaUsada(c);
            final cuerpo = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                celda(c, '${c['proveedorNombre']}', negrita: true),
                Text(
                  '${c['factura']} · vence ${fechaCorta(c['vencimiento'])}${usada ? '' : ' · ${dias(c)}'}',
                  style: TextStyle(fontSize: 12, color: usada ? gris : null),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    celda(c, copTesoreria(c['saldoCentavos']), negrita: true),
                    EstadoTesoreriaChip('${c['estado']}'),
                    if (abonadoCuenta(c) > 0)
                      Text('Abonado ${copTesoreria(abonadoCuenta(c))}', style: TextStyle(fontSize: 12, color: gris)),
                    if (ctx.puedeEliminar) _borrarFactura(c),
                  ],
                ),
              ],
            );
            return Card(
              child: ctx.puedeOperar && !usada
                  ? CheckboxListTile(
                      value: _sel.contains(c['id']),
                      onChanged: (v) => setState(() => v == true ? _sel.add('${c['id']}') : _sel.remove(c['id'])),
                      title: cuerpo,
                    )
                  : Padding(padding: const EdgeInsets.all(12), child: cuerpo),
            );
          },
        ),
    ];
  }

  static String _nombreVista(VistaCuentas v) => switch (v) {
    VistaCuentas.facturas => 'Facturas',
    VistaCuentas.edades => 'Por edades',
    VistaCuentas.anticipos => 'Anticipos',
  };

  static IconData _iconoVista(VistaCuentas v) => switch (v) {
    VistaCuentas.facturas => Icons.receipt_long_outlined,
    VistaCuentas.edades => Icons.bar_chart,
    VistaCuentas.anticipos => Icons.savings_outlined,
  };

  Widget _borrarFactura(TesoreriaDato c) => BorrarTesoreria(
    onPressed: _ocupado
        ? null
        : () => eliminarTesoreria(
            context,
            ctx,
            tipo: 'cuenta',
            datos: {'id': c['id']},
            que: 'la factura ${c['factura']}',
          ),
  );

  List<Widget> _vistaAnticipos(bool amplia) {
    final todos = ctx.anticipos.toList()
      ..sort((a, b) => '${b['fecha']}'.compareTo('${a['fecha']}'));
    final lista = todos.where((a) => !_anticiposConSaldo || ((a['saldoCentavos'] as num?) ?? 0) > 0).toList();
    final saldo = sumaCentavos(todos, 'saldoCentavos');
    final disponible = sumaCentavos(todos, 'disponibleCentavos');
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceChip(
            selected: _anticiposConSaldo,
            onSelected: (_) => setState(() => _anticiposConSaldo = true),
            label: Text('Con saldo (${todos.where((a) => ((a['saldoCentavos'] as num?) ?? 0) > 0).length})'),
          ),
          ChoiceChip(
            selected: !_anticiposConSaldo,
            onSelected: (_) => setState(() => _anticiposConSaldo = false),
            label: Text('Todos (${todos.length})'),
          ),
          if (ctx.puedeOperar)
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _registrarAnticipo,
              icon: const Icon(Icons.add),
              label: const Text('Registrar anticipo'),
            ),
        ],
      ),
      const SizedBox(height: 12),
      FilaKpi([
        KpiTesoreria(titulo: 'Saldo a favor de terceros', valor: copTesoreria(saldo), icono: Icons.savings_outlined),
        KpiTesoreria(
          titulo: 'Disponible para cruzar',
          valor: copTesoreria(disponible),
          detalle: saldo > disponible ? '${copTesoreria(saldo - disponible)} reservado en planillas' : null,
          icono: Icons.compare_arrows,
          color: colorPresupuesto(context),
        ),
      ]),
      const SizedBox(height: 12),
      if (lista.isEmpty)
        const VacioTesoreria('No hay anticipos con este filtro.', icono: Icons.savings_outlined)
      else
        PagedListSection<TesoreriaDato>(
          items: lista,
          etiqueta: 'anticipos',
          itemBuilder: (context, a, _) {
            final libre = (a['disponibleCentavos'] as num?)?.toInt() ?? 0;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${a['terceroNombre']}',
                              style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                        Text(copTesoreria(a['saldoCentavos']), style: const TextStyle(fontWeight: FontWeight.w900)),
                      ],
                    ),
                    Text(
                      '${a['nit']} · ${fechaCorta(a['fecha'])} · valor ${copTesoreria(a['valorCentavos'])}'
                      '${'${a['descripcion'] ?? ''}'.isEmpty ? '' : ' · ${a['descripcion']}'}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        EstadoTesoreriaChip('${a['estado']}'),
                        if (libre < ((a['saldoCentavos'] as num?) ?? 0))
                          Text('Disponible ${copTesoreria(libre)}', style: Theme.of(context).textTheme.bodySmall),
                        if (ctx.puedeOperar && libre > 0)
                          TextButton.icon(
                            onPressed: _ocupado ? null : () => _cruzar(a),
                            icon: const Icon(Icons.compare_arrows, size: 18),
                            label: const Text('Cruzar con factura'),
                          ),
                        if (ctx.puedeEliminar)
                          BorrarTesoreria(
                            onPressed: _ocupado
                                ? null
                                : () => eliminarTesoreria(
                                    context,
                                    ctx,
                                    tipo: 'anticipo',
                                    datos: {'id': a['id']},
                                    que: 'el anticipo de ${a['terceroNombre']}',
                                    detalle: 'Los cruces directos vuelven al saldo de sus facturas. ',
                                  ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
    ];
  }

  Widget _vistaEdades(bool amplia) {
    final porEdad = agruparCartera(_cuentas, hoy: ctx.hoy, por: AgrupacionCartera.edad);
    final totales = totalesPorEdad(porEdad);
    final total = totales.values.fold<int>(0, (a, b) => a + b);
    final vencido = total - (totales[kEdadesCartera.first] ?? 0);
    final filas = agruparCartera(
      _cuentas,
      hoy: ctx.hoy,
      por: _agrupacion,
      categoriaPorNit: ctx.categoriaPorNit,
    );
    if (total == 0) {
      return const VacioTesoreria('No hay cuentas por pagar abiertas.', icono: Icons.bar_chart);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilaKpi([
          KpiTesoreria(titulo: 'Total por pagar', valor: copTesoreria(total), icono: Icons.account_balance_wallet_outlined),
          KpiTesoreria(
            titulo: 'Corriente (sin vencer)',
            valor: copTesoreria(totales[kEdadesCartera.first]),
            icono: Icons.schedule,
            color: colorPresupuesto(context),
          ),
          KpiTesoreria(
            titulo: 'Vencido',
            valor: copTesoreria(vencido),
            detalle: total == 0 ? null : '${porcentajeTesoreria(vencido, total)} del total',
            icono: Icons.warning_amber_outlined,
            color: colorCritico(context),
          ),
          KpiTesoreria(
            titulo: 'Más de 60 días',
            valor: copTesoreria(totales[kEdadesCartera.last]),
            icono: Icons.error_outline,
            color: colorCritico(context),
          ),
        ]),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cuentas por pagar por edades al ${fechaCorta(ctx.hoyIso)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                GraficoEdades(totales),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<AgrupacionCartera>(
            segments: const [
              ButtonSegment(value: AgrupacionCartera.edad, label: Text('Por edad')),
              ButtonSegment(value: AgrupacionCartera.categoria, label: Text('Por categoría')),
              ButtonSegment(value: AgrupacionCartera.tercero, label: Text('Por tercero')),
            ],
            selected: {_agrupacion},
            onSelectionChanged: (s) => setState(() => _agrupacion = s.first),
          ),
        ),
        const SizedBox(height: 12),
        if (_agrupacion == AgrupacionCartera.edad)
          Card(
            child: Column(
              children: [
                for (final f in porEdad)
                  ListTile(
                    dense: true,
                    title: Text(f.clave, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: LinearProgressIndicator(
                      value: total == 0 ? 0 : f.total / total,
                      minHeight: 6,
                      color: colorPresupuesto(context),
                    ),
                    trailing: Text(
                      '${copTesoreria(f.total)} · ${porcentajeTesoreria(f.total, total)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ListTile(
                  dense: true,
                  title: const Text('TOTAL', style: TextStyle(fontWeight: FontWeight.w900)),
                  trailing: Text(copTesoreria(total), style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          )
        else if (amplia)
          tablaHorizontal(
            PagedDataTable(
              etiqueta: _agrupacion == AgrupacionCartera.tercero ? 'terceros' : 'categorías',
              tabla: DataTable(
                columnSpacing: 16,
                columns: [
                  DataColumn(label: Text(_agrupacion == AgrupacionCartera.tercero ? 'Tercero' : 'Categoría')),
                  if (_agrupacion == AgrupacionCartera.tercero) const DataColumn(label: Text('Categoría')),
                  for (final e in kEdadesCartera) DataColumn(label: Text(e), numeric: true),
                  const DataColumn(label: Text('TOTAL'), numeric: true),
                ],
                rows: [
                  for (final f in filas)
                    DataRow(
                      cells: [
                        DataCell(SizedBox(width: 220, child: Text(f.clave, maxLines: 2, overflow: TextOverflow.ellipsis))),
                        if (_agrupacion == AgrupacionCartera.tercero) DataCell(Text(f.detalle)),
                        for (final e in kEdadesCartera)
                          DataCell(Text(f.porEdad[e] == 0 ? '' : copTesoreria(f.porEdad[e]))),
                        DataCell(Text(copTesoreria(f.total), style: const TextStyle(fontWeight: FontWeight.w800))),
                      ],
                    ),
                ],
              ),
            ),
          )
        else
          PagedListSection<FilaCartera>(
            items: filas,
            etiqueta: _agrupacion == AgrupacionCartera.tercero ? 'terceros' : 'categorías',
            itemBuilder: (context, f, _) => Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(f.clave, style: const TextStyle(fontWeight: FontWeight.w800))),
                        Text(copTesoreria(f.total), style: const TextStyle(fontWeight: FontWeight.w900)),
                      ],
                    ),
                    if (f.detalle.isNotEmpty) Text(f.detalle, style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        for (final e in kEdadesCartera)
                          if (f.porEdad[e]! > 0)
                            Text('$e: ${copTesoreria(f.porEdad[e])}', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
