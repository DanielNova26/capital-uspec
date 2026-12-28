// Cuentas por pagar: facturas por tercero y cartera por edades.
//
// Las facturas usadas (en planilla o pagadas) siguen visibles en gris. Las
// pendientes se seleccionan para preparar una planilla o agregarlas a una
// planilla en borrador.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';

import 'tesoreria_excel.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_listado.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_planillas.dart';
import 'tesoreria_reportes_pdf.dart';
import 'tesoreria_revision_cuentas.dart';
import 'tesoreria_service.dart';
import 'tesoreria_ventana_pdf.dart';
import 'tesoreria_widgets.dart';

enum FiltroCuentas { pendientes, enPlanilla, pagadas, todas }

enum VistaCuentas { facturas, edades, anticipos }

enum _OrdenFactura {
  tercero,
  factura,
  fecha,
  vencimiento,
  edad,
  valor,
  saldo,
  centro,
}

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
  var _anticiposMayorEdadPrimero = true;
  var _filtro = FiltroCuentas.pendientes;
  var _agrupacion = AgrupacionCartera.edad;
  final _busqueda = TextEditingController();
  var _edades = <String>{};
  var _edadesAnticipo = <String>{};
  var _ordenFactura = _OrdenFactura.vencimiento;
  var _ascFactura = true;
  var _ordenEdades = 'Edad';
  var _ascEdades = true;
  String? _categoria;
  String? _centro;
  var _ocupado = false;
  var _mostrandoPlanilla = false;
  final _sel = <String>{};

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  TesoreriaCtx get ctx => widget.ctx;
  List<TesoreriaDato> get _cuentas => ctx.filas('cuentas');
  List<TesoreriaDato> get _seleccionadas => _cuentas
      .where((c) => c['estado'] == 'pendiente' && _sel.contains(c['id']))
      .toList();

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

  Future<void> _guardarExcel(String nombre, Uint8List bytes) =>
      _ejecutar(() async {
        await FileSaver.instance.saveFile(
          name: nombre,
          bytes: bytes,
          fileExtension: 'xlsx',
          mimeType: MimeType.microsoftExcel,
        );
      });

  /// El reporte se abre aparte para no perder la pantalla de Tesorería.
  Future<void> _abrirPdf(
    String nombre,
    Future<Uint8List> Function() generar,
  ) async {
    if (_ocupado) return;
    final ventana = VentanaPdf();
    await _ejecutar(() async {
      try {
        final abrir = await ventana.mostrar(await generar(), nombre);
        if (abrir == null || !mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: const Text('Tu reporte está listo'),
            content: const Text(
              'El navegador bloqueó la ventana nueva. Ábrelo desde aquí.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dctx),
                child: const Text('Cerrar'),
              ),
              FilledButton.icon(
                onPressed: () {
                  abrir();
                  Navigator.pop(dctx);
                },
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir PDF'),
              ),
            ],
          ),
        );
      } catch (_) {
        ventana.cerrar();
        rethrow;
      }
    });
  }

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
    final datos = await ctx.operar('cargar');
    if (!mounted) return;
    final filas = await revisarFacturasTesoreria(
      context,
      r,
      cuentas: filasTesoreria(datos['cuentas']),
      terceros: filasTesoreria(datos['terceros']),
      centros: ctx.centrosActivos,
    );
    if (filas == null || !mounted) return;
    var creadas = 0;
    var omitidas = 0;
    var anticipos = 0;
    try {
      for (var i = 0; i < filas.length; i += 150) {
        final res = await ctx.operar('importarCuentas', {
          'origen': 'excel',
          'filas': filas.skip(i).take(150).toList(),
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
    var centroId = '';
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
                      inputFormatters: formatoPesosTesoreria,
                      decoration: const InputDecoration(labelText: 'Valor factura', prefixText: r'$ '),
                      validator: (v) => (centavosDesdeTexto(v ?? '') ?? 0) > 0 ? null : 'Valor',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: saldo,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: formatoPesosTesoreria,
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
              if (ctx.centrosActivos.isEmpty)
                TextFormField(
                  controller: centro,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Centro de costo o unidad de negocio (opcional)',
                    counterText: '',
                  ),
                )
              else
                CampoCentroCosto(
                  ctx: ctx,
                  centroId: centroId,
                  onChanged: (v) => centroId = v,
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
                          if (centroId.isNotEmpty) 'centroCostoId': centroId,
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
                  inputFormatters: formatoPesosTesoreria,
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
            inputFormatters: formatoPesosTesoreria,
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
    if (_ocupado || _mostrandoPlanilla) return;
    final seleccion = _seleccionadas;
    if (seleccion.length > 100) {
      avisoTesoreria(context, 'Selecciona hasta 100 facturas por planilla.', error: true);
      return;
    }
    _mostrandoPlanilla = true;
    TesoreriaDato? r;
    try {
      r = await dialogoPlanillaTesoreria(context, ctx, existente: existente, cuentas: seleccion);
    } finally {
      _mostrandoPlanilla = false;
    }
    if (r == null || !mounted) return;
    final guardada = r;
    await _ejecutar(() async {
      setState(_sel.clear);
      if (existente == null) {
        try {
          await enviarPlanillaAuditoriaTesoreria(ctx, '${guardada['id']}');
        } catch (e) {
          if (mounted) {
            widget.onIrPlanillas?.call();
            avisoTesoreria(context,
              'La planilla N.º ${guardada['numero']} quedó guardada. No se pudo completar el envío a Auditoría: '
              '${mensajeErrorTesoreria(e)} Retómala desde Planillas.', error: true);
          }
          return;
        }
        await ctx.recargar();
      }
      if (!mounted) return;
      widget.onIrPlanillas?.call();
      avisoTesoreria(context, existente == null
        ? 'Planilla N.º ${guardada['numero']} guardada y enviada a Auditoría.'
        : 'Facturas agregadas a la planilla ${folioPlanilla(guardada)}.');
    });
  }

  Future<void> _asignarCentro(List<TesoreriaDato> facturas) async {
    final ids = [for (final c in facturas) '${c['id']}'];
    var centroId = '${facturas.first['centroCostoId'] ?? ''}';
    if (facturas.any((c) => '${c['centroCostoId'] ?? ''}' != centroId)) centroId = '';
    var guardando = false;
    String? error;
    final r = await mostrarFormularioTesoreria<bool>(
      context,
      titulo: 'Centro de costo',
      cuerpo: (dctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ids.length == 1
                ? 'Factura ${facturas.single['factura']} · ${facturas.single['proveedorNombre']}'
                : '${ids.length} facturas seleccionadas',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          CampoCentroCosto(
            ctx: ctx,
            centroId: centroId,
            onChanged: (v) => centroId = v,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: TextStyle(color: Theme.of(dctx).colorScheme.error)),
            ),
        ],
      ),
      acciones: (dctx, setLocal) => [
        TextButton(
          onPressed: guardando ? null : () => Navigator.pop(dctx),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: guardando
              ? null
              : () async {
                  setLocal(() {
                    guardando = true;
                    error = null;
                  });
                  try {
                    for (var i = 0; i < ids.length; i += 150) {
                      await ctx.operar('asignarCentroCosto', {
                        'ids': ids.skip(i).take(150).toList(),
                        'centroCostoId': centroId,
                      });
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
          label: const Text('Guardar'),
        ),
      ],
    );
    if (r == true && mounted) {
      setState(_sel.clear);
      avisoTesoreria(context, 'Centro de costo actualizado.');
    }
  }

  bool get _puedeAsignarCentro =>
      ctx.puedeOperar && ctx.centrosActivos.isNotEmpty;

  List<TesoreriaDato> get _cuentasFiltradas {
    final categorias = ctx.categoriasPorNit;
    return _cuentas
        .where(
          (c) =>
              (_categoria == null ||
                  categoriasCartera(categorias, c['nit']).contains(_categoria)) &&
              (_centro == null || centroCartera(c) == _centro),
        )
        .toList();
  }

  /// Buscador, categoría y centro: juntos en una fila cuando hay ancho.
  List<Widget> _filtrosPrincipales(bool amplia) {
    // En el teléfono los dos selectores comparten fila, salvo con texto grande.
    final ancho = amplia
        ? 200.0
        : MediaQuery.textScalerOf(context).scale(14) > 17
        ? 340.0
        : ((MediaQuery.sizeOf(context).width - 24 - 8) / 2).clamp(150.0, 340.0);
    return [
    SizedBox(
      width: amplia ? 230 : double.infinity,
      child: _buscadorFacturas(),
    ),
    FiltroCategoriaCompras(
      ctx: ctx,
      categoria: _categoria,
      ancho: ancho,
      onChanged: (v) => setState(() {
        _categoria = v;
        _sel.clear();
      }),
    ),
    FiltroCentroCosto(
      ctx: ctx,
      centro: _centro,
      ancho: ancho,
      onChanged: (v) => setState(() {
        _centro = v;
        _sel.clear();
      }),
    ),
    _filtroEdad(),
    ];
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
    if (!_pasaEdad(c)) return false;
    return _pasaBusqueda(c);
  }

  bool _pasaBusqueda(TesoreriaDato c) {
    final q = _busqueda.text.trim().toLowerCase();
    return q.isEmpty ||
        '${c['nit']} ${c['proveedorNombre']} ${c['factura']} ${c['deudor']} ${c['centroCosto'] ?? ''}'
            .toLowerCase()
            .contains(q);
  }

  bool _pasaEdad(TesoreriaDato c) =>
      _edades.isEmpty ||
      _edades.contains(edadCartera(c['vencimiento'], ctx.hoy));

  String _nombreEdad(String e, {required bool anticipos}) =>
      anticipos && e == kEdadesCartera.first ? '0 DÍAS' : e;

  String _edadesTexto(Set<String> edades, {bool anticipos = false}) =>
      edades.isEmpty
      ? 'Todas las edades'
      : [...kEdadesCartera, 'SIN FECHA']
            .where(edades.contains)
            .map((e) => _nombreEdad(e, anticipos: anticipos))
            .join(', ');

  Widget _filtroEdad({bool anticipos = false}) {
    final edades = anticipos ? _edadesAnticipo : _edades;
    return OutlinedButton.icon(
      icon: const Icon(Icons.filter_alt_outlined),
      label: Text(
        edades.length > 2
            ? '${edades.length} edades'
            : _edadesTexto(edades, anticipos: anticipos),
      ),
      onPressed: () async {
        final seleccion = {...edades};
        final resultado = await showDialog<Set<String>>(
          context: context,
          builder: (dctx) => StatefulBuilder(
            builder: (dctx, cambiar) => AlertDialog(
              scrollable: true,
              title: Text(
                anticipos ? 'Antigüedad del anticipo' : 'Edades de cartera',
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final e in [
                      ...kEdadesCartera,
                      if (anticipos) 'SIN FECHA',
                    ])
                      CheckboxListTile(
                        dense: true,
                        value: seleccion.contains(e),
                        title: Text(_nombreEdad(e, anticipos: anticipos)),
                        onChanged: (v) => cambiar(
                          () => v == true
                              ? seleccion.add(e)
                              : seleccion.remove(e),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dctx, <String>{}),
                  child: const Text('Todas las edades'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dctx, seleccion),
                  child: const Text('Aplicar edades'),
                ),
              ],
            ),
          ),
        );
        if (resultado == null || !mounted) return;
        setState(() {
          if (anticipos) {
            _edadesAnticipo = resultado;
          } else {
            _edades = resultado;
          }
        });
      },
    );
  }

  Widget _botonPdf(VoidCallback? exportar) => OutlinedButton.icon(
    onPressed: _ocupado ? null : exportar,
    icon: const Icon(Icons.picture_as_pdf_outlined),
    label: const Text('Reporte PDF'),
  );

  List<String> get _filtrosCartera => [
    _categoria == null ? 'Todas las categorías' : 'Categoría: $_categoria',
    _centro == null ? 'Todos los centros de costo' : 'Centro de costo: $_centro',
    _edadesTexto(_edades),
    if (_busqueda.text.trim().isNotEmpty) 'Búsqueda: ${_busqueda.text.trim()}',
  ];

  void _marcarCuentas(Set<String> ids, bool marcar) => setState(() {
    if (marcar) {
      _sel.addAll(ids);
    } else {
      _sel.removeAll(ids);
    }
  });

  static String _tituloOrden(_OrdenFactura orden) => switch (orden) {
    _OrdenFactura.tercero => 'Tercero',
    _OrdenFactura.factura => 'Factura',
    _OrdenFactura.fecha => 'Fecha factura',
    _OrdenFactura.vencimiento => 'Vencimiento',
    _OrdenFactura.edad => 'Edad',
    _OrdenFactura.valor => 'Valor factura',
    _OrdenFactura.saldo => 'Saldo',
    _OrdenFactura.centro => 'Centro de costo',
  };

  Comparable<Object> _valorOrden(TesoreriaDato c) => switch (_ordenFactura) {
    _OrdenFactura.tercero => '${c['proveedorNombre']}'.toUpperCase(),
    _OrdenFactura.factura => '${c['factura']}',
    _OrdenFactura.fecha => '${c['fechaFactura'] ?? ''}',
    _OrdenFactura.vencimiento => '${c['vencimiento']}',
    _OrdenFactura.edad => diasVencidos(c['vencimiento'], ctx.hoy),
    _OrdenFactura.valor =>
      (c['valorFacturaCentavos'] ?? c['saldoCentavos'] ?? 0) as num,
    _OrdenFactura.saldo => (c['saldoCentavos'] ?? 0) as num,
    _OrdenFactura.centro => centroCartera(c),
  };

  Widget _ordenCompacto<T>(
    T actual,
    Map<T, String> opciones,
    bool ascendente,
    void Function(T opcion, bool ascendente) ordenar,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: SizedBox(
          width: 205,
          child: DropdownButtonFormField<T>(
            key: ValueKey(actual),
            initialValue: actual,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Ordenar por',
              isDense: true,
            ),
            items: [
              for (final opcion in opciones.entries)
                DropdownMenuItem(
                  value: opcion.key,
                  child: Text(opcion.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) ordenar(v, ascendente);
            },
          ),
        ),
      ),
      IconButton(
        tooltip: ascendente ? 'Orden descendente' : 'Orden ascendente',
        icon: Icon(ascendente ? Icons.arrow_upward : Icons.arrow_downward),
        onPressed: () => ordenar(actual, !ascendente),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final amplia = anchoAmplio(c, context);
      final mostrarSeleccion =
          ctx.puedeOperar &&
          _vista != VistaCuentas.anticipos && _seleccionadas.isNotEmpty;
      final padding = EdgeInsets.symmetric(
        horizontal: amplia ? 18 : 12,
        vertical: 8,
      );
      final encabezado = EncabezadoTesoreria(
        titulo: 'Cuentas por pagar',
        ayuda:
            'Carga el Excel de cuentas por pagar (plantilla o la hoja DATOS) '
            'o registra una factura. El concepto se elige al preparar la '
            'planilla. Las facturas en planilla o pagadas se ven en gris. '
            'Edades: CORRIENTE = aún no vence; luego 1-10, 11-20, 21-30, '
            '31-60 y más de 60 días vencida. Un pago parcial (abono) deja '
            'la factura pendiente con su nuevo saldo. Anticipos: saldo a '
            'favor del tercero (del Excel con saldo negativo, registrado o '
            'pagado en planilla) que se cruza con sus facturas. El centro de '
            'costo o unidad de negocio se asigna al registrar la factura, desde '
            'el Excel o tocándolo en la lista.',
        acciones: [
          if (ctx.puedeOperar)
            FilledButton.icon(
              onPressed: _ocupado ? null : _importar,
              icon: const Icon(Icons.upload_file),
              label: const Text('Cargar desde Excel'),
            ),
          if (ctx.puedeOperar)
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _manual,
              icon: const Icon(Icons.add),
              label: const Text('Registrar factura'),
            ),
          if (ctx.puedeOperar &&
              _vista == VistaCuentas.facturas &&
              !mostrarSeleccion)
            OutlinedButton.icon(
              onPressed: _ocupado ? null : () => _prepararPlanilla(),
              icon: const Icon(Icons.playlist_add),
              label: const Text('Nueva planilla'),
            ),
          PopupMenuButton<String>(
            tooltip: 'Descargas',
            onSelected: (v) => v == 'plantilla'
                ? _guardarExcel(
                    'plantilla_cuentas_por_pagar',
                    plantillaCuentasTesoreria(ctx.empresaNombre),
                  )
                : _guardarExcel(
                    'cuentas_por_pagar_por_edades_${ctx.hoyIso}',
                    informeCarteraTesoreria(
                          _cuentasFiltradas.where((c) => _pasaEdad(c) && _pasaBusqueda(c)).toList(),
                      hoy: ctx.hoy,
                      categoriasPorNit: ctx.categoriasPorNit,
                      categoria: _categoria,
                    ),
                  ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'plantilla', child: Text('Plantilla Excel')),
              PopupMenuItem(
                value: 'edades',
                child: Text('Informe por edades (Excel)'),
              ),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.download_outlined),
                  SizedBox(width: 6),
                  Text('Descargas'),
                ],
              ),
            ),
          ),
        ],
      );
      final vistasAmplias = Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<VistaCuentas>(
          segments: [
            for (final v in VistaCuentas.values)
              ButtonSegment(
                value: v,
                icon: Icon(_iconoVista(v)),
                label: Text(_nombreVista(v)),
              ),
          ],
          selected: {_vista},
          onSelectionChanged: (s) => setState(() => _vista = s.first),
        ),
      );
      final navegacion = <Widget>[
        if (!amplia) encabezado,
        if (_ocupado) const LinearProgressIndicator(),
        if (_vista == VistaCuentas.facturas) ...[
          _fichasCartera(),
          const SizedBox(height: 8),
        ],
        if (!amplia)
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
        const SizedBox(height: 8),
      ];
      final contenido = switch (_vista) {
        VistaCuentas.facturas => _vistaFacturas(amplia, navegacion, padding),
        VistaCuentas.edades => _vistaEdades(amplia, navegacion, padding),
        VistaCuentas.anticipos => _vistaAnticipos(navegacion, padding),
      };
      return Column(
        children: [
          if (amplia)
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [encabezado, vistasAmplias],
                ),
              ),
            ),
          Expanded(child: contenido),
          if (mostrarSeleccion)
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: amplia ? 24 : 12),
                child: _barraSeleccion(),
              ),
            ),
        ],
      );
    },
  );

  Widget _fichasCartera() {
    final pendientes = _cuentas.where((c) => c['estado'] == 'pendiente');
    final vencidas = pendientes.where(
      (c) => diasVencidos(c['vencimiento'], ctx.hoy) > 0,
    );
    final reservadas = _cuentas.where((c) => c['estado'] == 'reservada');
    return FilaKpi([
      KpiTesoreria(
        titulo: 'Pendiente de pago',
        compacto: true,
        valor: copTesoreria(
          sumaCentavos(pendientes, 'saldoCentavos'),
          entero: true,
        ),
        icono: Icons.account_balance_wallet_outlined,
      ),
      KpiTesoreria(
        titulo: 'Vencido pendiente',
        compacto: true,
        valor: copTesoreria(
          sumaCentavos(vencidas, 'saldoCentavos'),
          entero: true,
        ),
        icono: Icons.event_busy_outlined,
        color: const Color(0xFFB45309),
      ),
      KpiTesoreria(
        titulo: 'Reservado en planillas',
        compacto: true,
        valor: copTesoreria(
          sumaCentavos(reservadas, 'saldoCentavos'),
          entero: true,
        ),
        icono: Icons.playlist_add_check,
        color: const Color(0xFF047857),
      ),
      KpiTesoreria(
        titulo: 'Última actualización',
        compacto: true,
        valor: fechaActualizacionCartera(
          ctx.data['cuentasActualizadasEn'] as String?,
        ),
        icono: Icons.update,
      ),
    ], minimo: 180);
  }

  Widget _barraSeleccion() {
    final seleccion = _seleccionadas;
    final borradores =
        ctx.planillas.where((p) => estadoPlanilla(p) == 'borrador').toList()
          ..sort(
            (a, b) => ((b['numero'] as num?) ?? 0).compareTo(
              (a['numero'] as num?) ?? 0,
            ),
          );
    return Card(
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
              '${seleccion.length} factura${seleccion.length == 1 ? '' : 's'} · ${copTesoreria(sumaCentavos(seleccion, 'saldoCentavos'), entero: true)}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _ocupado ? null : () => _prepararPlanilla(),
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
                          child: Text('${folioPlanilla(p)} · ${p['nombre']}'),
                        ),
                    ],
                    child: const Chip(
                      avatar: Icon(Icons.playlist_add_check, size: 18),
                      label: Text('Agregar a planilla N.º…'),
                    ),
                  ),
                if (_puedeAsignarCentro)
                  OutlinedButton.icon(
                    onPressed: () => _asignarCentro(seleccion),
                    icon: const Icon(Icons.account_tree_outlined),
                    label: const Text('Centro de costo'),
                  ),
                TextButton(
                  onPressed: () => setState(_sel.clear),
                  child: const Text('Limpiar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buscadorFacturas() => TextField(
    controller: _busqueda,
    decoration: const InputDecoration(
      isDense: true,
      labelText: 'Buscar tercero, NIT, factura o centro',
      prefixIcon: Icon(Icons.search),
    ),
    onChanged: (_) => setState(() {}),
  );

  static String _nombreFiltroFactura(FiltroCuentas filtro) => switch (filtro) {
    FiltroCuentas.pendientes => 'Pendientes',
    FiltroCuentas.enPlanilla => 'En planilla',
    FiltroCuentas.pagadas => 'Pagadas',
    FiltroCuentas.todas => 'Todas',
  };

  Widget _vistaFacturas(
    bool amplia,
    List<Widget> navegacion,
    EdgeInsets padding,
  ) {
    final todas = _cuentasFiltradas;
    final lista = todas.where(_pasa).toList()
      ..sort(
        (a, b) => _ascFactura
            ? _valorOrden(a).compareTo(_valorOrden(b))
            : _valorOrden(b).compareTo(_valorOrden(a)),
      );
    final conteo = {
      for (final f in FiltroCuentas.values)
        f: todas
            .where(
              (c) => switch (f) {
                FiltroCuentas.pendientes => c['estado'] == 'pendiente',
                FiltroCuentas.enPlanilla => c['estado'] == 'reservada',
                FiltroCuentas.pagadas => c['estado'] == 'pagada',
                FiltroCuentas.todas => true,
              },
            )
            .length,
    };
    final gris = Theme.of(context).colorScheme.outline;
    bool enMora(TesoreriaDato c) =>
        c['estado'] != 'pagada' && diasVencidos(c['vencimiento'], ctx.hoy) > 30;

    Widget celda(
      TesoreriaDato c,
      String t, {
      bool negrita = false,
      bool alerta = false,
    }) {
      final txt = Text(
        t,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: alerta && enMora(c)
              ? colorCritico(context)
              : cuentaUsada(c)
              ? gris
              : null,
          fontWeight: negrita ? FontWeight.w700 : null,
        ),
      );
      return txt;
    }

    String dias(TesoreriaDato c) {
      final d = diasVencidos(c['vencimiento'], ctx.hoy);
      return d > 0 ? '$d vencida' : (d == 0 ? 'Vence hoy' : 'Faltan ${-d}');
    }

    void ordenar(_OrdenFactura orden, bool asc) => setState(() {
      _ordenFactura = orden;
      _ascFactura = asc;
    });
    final controles = [
      ...navegacion,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ..._filtrosPrincipales(amplia),
          _botonPdf(
            lista.isEmpty
                ? null
                : () => _abrirPdf(
                    'facturas_por_pagar_${ctx.hoyIso}',
                    () => informeCarteraPdf(
                      empresa: ctx.empresaNombre,
                      corte: ctx.hoy,
                      facturas: lista,
                      filtros: [
                        ..._filtrosCartera,
                        'Estado: ${_nombreFiltroFactura(_filtro)}',
                      ],
                    ),
                  ),
          ),
          if (!amplia)
            _ordenCompacto(
              _ordenFactura,
              {for (final o in _OrdenFactura.values) o: _tituloOrden(o)},
              _ascFactura,
              ordenar,
            ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final f in FiltroCuentas.values)
            ChoiceChip(
              selected: _filtro == f,
              onSelected: (_) => setState(() => _filtro = f),
              label: Text('${_nombreFiltroFactura(f)} (${conteo[f]})'),
            ),
        ],
      ),
      const SizedBox(height: 8),
    ];
    return ListadoTesoreria(
      key: const ValueKey('facturas'),
      criterio: (
        _filtro,
        _edadesTexto(_edades),
        _categoria,
        _centro,
        _busqueda.text,
        _ordenFactura,
        _ascFactura,
      ),
      items: lista,
      etiqueta: 'facturas',
      padding: padding,
      controles: controles,
      vacio: const VacioTesoreria(
        'No hay facturas con este filtro.',
        icono: Icons.receipt_long_outlined,
      ),
      contenido: (pagina) => amplia
          ? TablaTesoreriaFija(
              anchos: [
                210,
                94,
                96,
                98,
                97,
                120,
                120,
                120,
                100,
                90,
                if (ctx.puedeEliminar) 48,
              ],
              seleccion: ctx.puedeOperar,
              altoFila: 44,
              columnaOrden: _ordenFactura.index,
              ascendente: _ascFactura,
              columnas: [
                for (final orden in _OrdenFactura.values)
                  DataColumn(
                    label: Text(
                      _tituloOrden(orden),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    tooltip: _tituloOrden(orden),
                    numeric:
                        orden == _OrdenFactura.valor ||
                        orden == _OrdenFactura.saldo,
                    onSort: (_, asc) => ordenar(orden, asc),
                  ),
                const DataColumn(label: Text('Estado')),
                const DataColumn(label: Text('Observación')),
                if (ctx.puedeEliminar)
                  const DataColumn(label: SizedBox.shrink()),
              ],
              filas: [
                for (final c in pagina)
                  DataRow(
                    selected: _sel.contains(c['id']),
                    onSelectChanged: !ctx.puedeOperar || cuentaUsada(c)
                        ? null
                        : (v) => setState(
                            () => v == true
                                ? _sel.add('${c['id']}')
                                : _sel.remove(c['id']),
                          ),
                    cells: [
                      DataCell(
                        TextoCeldaTesoreria(
                          '${c['proveedorNombre']} · ${c['nit']}'
                          '${ctx.tercero(c['nit']) == null ? ' · sin datos de pago' : ''}',
                          estilo: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cuentaUsada(c) ? gris : null,
                          ),
                        ),
                      ),
                      DataCell(celda(c, '${c['factura']}')),
                      DataCell(celda(c, fechaCorta(c['fechaFactura']))),
                      DataCell(
                        celda(c, fechaCorta(c['vencimiento']), alerta: true),
                      ),
                      DataCell(
                        Tooltip(
                          message: dias(c),
                          child: celda(
                            c,
                            edadCartera(c['vencimiento'], ctx.hoy),
                            alerta: true,
                          ),
                        ),
                      ),
                      DataCell(
                        celda(
                          c,
                          copTesoreria(
                            c['valorFacturaCentavos'] ?? c['saldoCentavos'],
                          ),
                        ),
                      ),
                      DataCell(
                        celda(
                          c,
                          copTesoreria(c['saldoCentavos']),
                          negrita: true,
                          alerta: true,
                        ),
                      ),
                      DataCell(
                        TextoCeldaTesoreria(
                          centroCartera(c),
                          estilo: TextStyle(
                            color: cuentaUsada(c) || centroCartera(c) == sinCentroCartera
                                ? gris
                                : null,
                          ),
                        ),
                        onTap: _puedeAsignarCentro && !_ocupado
                            ? () => _asignarCentro([c])
                            : null,
                      ),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            EstadoTesoreriaChip('${c['estado']}'),
                            if (abonadoCuenta(c) > 0)
                              TextoCeldaTesoreria(
                                'Abonado ${copTesoreria(abonadoCuenta(c))}',
                                estilo: TextStyle(fontSize: 11, color: gris),
                              ),
                          ],
                        ),
                      ),
                      DataCell(
                        TextoCeldaTesoreria('${c['observacion'] ?? ''}'),
                      ),
                      if (ctx.puedeEliminar) DataCell(_borrarFactura(c)),
                    ],
                  ),
              ],
            )
          : ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final c in pagina)
                  Builder(
                    builder: (context) {
                      final usada = cuentaUsada(c);
                      final cuerpo = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          celda(c, '${c['proveedorNombre']}', negrita: true),
                          Text(
                            '${c['factura']} · vence ${fechaCorta(c['vencimiento'])}${usada ? '' : ' · ${dias(c)}'}',
                            style: TextStyle(
                              fontSize: 12,
                              color: enMora(c)
                                  ? colorCritico(context)
                                  : usada
                                  ? gris
                                  : null,
                            ),
                          ),
                          if (_puedeAsignarCentro)
                            InkWell(
                              onTap: _ocupado ? null : () => _asignarCentro([c]),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.account_tree_outlined, size: 16),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        centroCartera(c),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if ('${c['centroCosto'] ?? ''}'.isNotEmpty)
                            Text(
                              centroCartera(c),
                              style: const TextStyle(fontSize: 12),
                            ),
                          if ('${c['observacion'] ?? ''}'.isNotEmpty)
                            Text('Observación · ${c['observacion']}'),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              celda(
                                c,
                                copTesoreria(c['saldoCentavos']),
                                negrita: true,
                                alerta: true,
                              ),
                              EstadoTesoreriaChip('${c['estado']}'),
                              if (abonadoCuenta(c) > 0)
                                Text(
                                  'Abonado ${copTesoreria(abonadoCuenta(c))}',
                                  style: TextStyle(fontSize: 12, color: gris),
                                ),
                              if (ctx.puedeEliminar) _borrarFactura(c),
                            ],
                          ),
                        ],
                      );
                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        child: ctx.puedeOperar && !usada
                            ? CheckboxListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                value: _sel.contains(c['id']),
                                onChanged: (v) => setState(
                                  () => v == true
                                      ? _sel.add('${c['id']}')
                                      : _sel.remove(c['id']),
                                ),
                                title: cuerpo,
                              )
                            : Padding(
                                padding: const EdgeInsets.all(12),
                                child: cuerpo,
                              ),
                      );
                    },
                  ),
              ],
            ),
    );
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

  Widget _vistaAnticipos(List<Widget> navegacion, EdgeInsets padding) {
    final todos = ctx.anticipos.toList()
      ..sort((a, b) {
        final primero = diasAnticipo(a, ctx.hoy);
        final segundo = diasAnticipo(b, ctx.hoy);
        if (primero == null) return segundo == null ? 0 : 1;
        if (segundo == null) return -1;
        return _anticiposMayorEdadPrimero
            ? segundo.compareTo(primero)
            : primero.compareTo(segundo);
      });
    final lista = todos
        .where(
          (a) =>
              (!_anticiposConSaldo ||
                  ((a['saldoCentavos'] as num?) ?? 0) > 0) &&
              (_edadesAnticipo.isEmpty ||
                  _edadesAnticipo.contains(edadAnticipo(a, ctx.hoy))),
        )
        .toList();
    final saldo = sumaCentavos(lista, 'saldoCentavos');
    final disponible = sumaCentavos(lista, 'disponibleCentavos');
    final controles = [
      ...navegacion,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceChip(
            selected: _anticiposConSaldo,
            onSelected: (_) => setState(() => _anticiposConSaldo = true),
            label: Text(
              'Con saldo (${todos.where((a) => ((a['saldoCentavos'] as num?) ?? 0) > 0).length})',
            ),
          ),
          ChoiceChip(
            selected: !_anticiposConSaldo,
            onSelected: (_) => setState(() => _anticiposConSaldo = false),
            label: Text('Todos (${todos.length})'),
          ),
          _filtroEdad(anticipos: true),
          TextButton.icon(
            onPressed: () => setState(
              () => _anticiposMayorEdadPrimero = !_anticiposMayorEdadPrimero,
            ),
            icon: Icon(
              _anticiposMayorEdadPrimero
                  ? Icons.arrow_downward
                  : Icons.arrow_upward,
            ),
            label: Text(
              _anticiposMayorEdadPrimero
                  ? 'Más antiguos primero'
                  : 'Más recientes primero',
            ),
          ),
          _botonPdf(
            lista.isEmpty
                ? null
                : () => _abrirPdf(
                    'anticipos_por_antiguedad_${ctx.hoyIso}',
                    () => informeAnticiposPdf(
                      empresa: ctx.empresaNombre,
                      corte: ctx.hoy,
                      anticipos: lista,
                      filtros: [
                        _anticiposConSaldo
                            ? 'Con saldo'
                            : 'Todos los anticipos',
                        _edadesTexto(_edadesAnticipo, anticipos: true),
                      ],
                    ),
                  ),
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
        KpiTesoreria(
          titulo: 'Saldo a favor de terceros',
          valor: copTesoreria(saldo),
          icono: Icons.savings_outlined,
        ),
        KpiTesoreria(
          titulo: 'Disponible para cruzar',
          valor: copTesoreria(disponible),
          detalle: saldo > disponible
              ? '${copTesoreria(saldo - disponible)} reservado en planillas'
              : null,
          icono: Icons.compare_arrows,
          color: colorPresupuesto(context),
        ),
      ]),
      const SizedBox(height: 12),
    ];
    return ListadoTesoreria(
      key: const ValueKey('anticipos'),
      criterio: (
        _anticiposConSaldo,
        _edadesTexto(_edadesAnticipo),
        _anticiposMayorEdadPrimero,
      ),
      items: lista,
      etiqueta: 'anticipos',
      padding: padding,
      controles: controles,
      vacio: const VacioTesoreria(
        'No hay anticipos con este filtro.',
        icono: Icons.savings_outlined,
      ),
      contenido: (pagina) => ListView(
        padding: EdgeInsets.zero,
        children: [
          for (final a in pagina)
            Builder(
              builder: (context) {
                final libre = (a['disponibleCentavos'] as num?)?.toInt() ?? 0;
                final edad = diasAnticipo(a, ctx.hoy);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${a['terceroNombre']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              copTesoreria(a['saldoCentavos']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${a['nit']} · ${fechaCorta(a['fecha'])} · valor ${copTesoreria(a['valorCentavos'])}'
                          '${'${a['descripcion'] ?? ''}'.isEmpty ? '' : ' · ${a['descripcion']}'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          edad == null
                              ? 'Antigüedad sin fecha'
                              : '$edad día${edad == 1 ? '' : 's'} de antigüedad',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: (edad ?? 0) > 30
                                ? colorCritico(context)
                                : null,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            EstadoTesoreriaChip('${a['estado']}'),
                            if (libre < ((a['saldoCentavos'] as num?) ?? 0))
                              Text(
                                'Disponible ${copTesoreria(libre)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (ctx.puedeOperar && libre > 0)
                              TextButton.icon(
                                onPressed: _ocupado ? null : () => _cruzar(a),
                                icon: const Icon(
                                  Icons.compare_arrows,
                                  size: 18,
                                ),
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
                                        que:
                                            'el anticipo de ${a['terceroNombre']}',
                                        detalle:
                                            'Los cruces directos vuelven al saldo de sus facturas. ',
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
        ],
      ),
    );
  }

  Widget _vistaEdades(
    bool amplia,
    List<Widget> navegacion,
    EdgeInsets padding,
  ) {
    final cuentas = _cuentasFiltradas
        .where(
          (c) =>
              _pasaEdad(c) &&
              _pasaBusqueda(c) &&
              (c['estado'] == 'pendiente' || c['estado'] == 'reservada'),
        )
        .toList();
    final categorias = ctx.categoriasPorNit;
    final porEdad = agruparCartera(
      cuentas,
      hoy: ctx.hoy,
      por: AgrupacionCartera.edad,
    );
    final totales = totalesPorEdad(porEdad);
    final total = totales.values.fold<int>(0, (a, b) => a + b);
    final corriente = totales[kEdadesCartera.first] ?? 0;
    final vencido = total - corriente;
    final porTercero = _agrupacion == AgrupacionCartera.tercero;
    final porTramo = _agrupacion == AgrupacionCartera.edad;
    final titulo = switch (_agrupacion) {
      AgrupacionCartera.edad => 'Edad',
      AgrupacionCartera.categoria => 'Categoría',
      AgrupacionCartera.centro => 'Centro de costo',
      AgrupacionCartera.tercero => 'Tercero',
    };
    const participacion = '% del total';
    final encabezados = [
      titulo,
      if (porTercero) 'Categoría',
      if (!porTramo) ...kEdadesCartera,
      'Total',
      participacion,
    ];
    final filas =
        (porTramo
                ? porEdad
                : agruparCartera(
                    cuentas,
                    hoy: ctx.hoy,
                    por: _agrupacion,
                    categoriasPorNit: categorias,
                  ))
            .where(
              (f) =>
                  _agrupacion != AgrupacionCartera.categoria ||
                  _categoria == null ||
                  f.clave == _categoria,
            )
            .toList();
    final orden = encabezados.contains(_ordenEdades) ? _ordenEdades : 'Total';
    Comparable<Object> valor(FilaCartera fila) {
      if (orden == 'Total' || orden == participacion) return fila.total;
      if (orden == 'Edad') return kEdadesCartera.indexOf(fila.clave);
      if (orden == 'Tercero' || orden == 'Centro de costo') {
        return fila.clave.toUpperCase();
      }
      if (orden == 'Categoría') {
        return porTercero
            ? fila.detalle.toUpperCase()
            : fila.clave.toUpperCase();
      }
      return fila.porEdad[orden] ?? 0;
    }

    filas.sort(
      (a, b) => _ascEdades
          ? valor(a).compareTo(valor(b))
          : valor(b).compareTo(valor(a)),
    );
    void ordenar(String campo, bool asc) => setState(() {
      _ordenEdades = campo;
      _ascEdades = asc;
    });

    final idsPorGrupo = <String, Set<String>>{};
    for (final c in cuentas.where((c) => c['estado'] == 'pendiente')) {
      final claves = switch (_agrupacion) {
        AgrupacionCartera.edad => [edadCartera(c['vencimiento'], ctx.hoy)],
        AgrupacionCartera.centro => [centroCartera(c)],
        AgrupacionCartera.tercero => ['${c['nit'] ?? ''}'],
        AgrupacionCartera.categoria => categoriasCartera(categorias, c['nit']),
      };
      for (final clave in claves) {
        idsPorGrupo.putIfAbsent(clave, () => {}).add('${c['id']}');
      }
    }
    Set<String> ids(FilaCartera f) =>
        idsPorGrupo[f.documento ?? f.clave] ?? const {};
    final seleccionables = idsPorGrupo.values.expand((grupo) => grupo).toSet();
    bool? estadoGrupo(Set<String> grupo) => !grupo.any(_sel.contains)
        ? false
        : _sel.containsAll(grupo)
        ? true
        : null;
    TextStyle? resalte(String tramo) => edadMayor30(tramo)
        ? TextStyle(color: colorCritico(context), fontWeight: FontWeight.w700)
        : null;

    final controles = [
      ...navegacion,
      FilaKpi([
        KpiTesoreria(
          titulo: 'Total por pagar',
          valor: copTesoreria(total, entero: true),
          icono: Icons.account_balance_wallet_outlined,
          compacto: true,
        ),
        KpiTesoreria(
          titulo: 'Corriente',
          valor: copTesoreria(corriente, entero: true),
          icono: Icons.schedule,
          compacto: true,
        ),
        KpiTesoreria(
          titulo: 'Vencido',
          valor: copTesoreria(vencido, entero: true),
          icono: Icons.warning_amber_outlined,
          color: colorCritico(context),
          compacto: true,
        ),
        KpiTesoreria(
          titulo: 'Más de 30 días',
          valor: copTesoreria(totales.entries.where((e) => edadMayor30(e.key))
              .fold<int>(0, (total, e) => total + e.value), entero: true),
          icono: Icons.error_outline,
          color: colorCritico(context),
          compacto: true,
        ),
      ], minimo: 180),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ..._filtrosPrincipales(amplia),
          if (!amplia)
            _ordenCompacto(
              orden,
              {for (final etiqueta in encabezados) etiqueta: etiqueta},
              _ascEdades,
              ordenar,
            ),
        ],
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final grupo in AgrupacionCartera.values)
            ChoiceChip(
              label: Text(switch (grupo) {
                AgrupacionCartera.edad => 'Por edad',
                AgrupacionCartera.categoria => 'Por categoría',
                AgrupacionCartera.centro => 'Por centro de costo',
                AgrupacionCartera.tercero => 'Por tercero',
              }),
              selected: _agrupacion == grupo,
              onSelected: (_) => setState(() {
                _agrupacion = grupo;
                _ordenEdades = grupo == AgrupacionCartera.edad
                    ? 'Edad'
                    : 'Total';
                _ascEdades = grupo == AgrupacionCartera.edad;
              }),
            ),
          _botonPdf(
            filas.isEmpty
                ? null
                : () => _abrirPdf(
                    'cartera_por_edades_${ctx.hoyIso}',
                    () => informeCarteraPdf(
                      empresa: ctx.empresaNombre,
                      corte: ctx.hoy,
                      facturas: cuentas,
                      filtros: _filtrosCartera,
                      agrupacion: _agrupacion,
                      grupos: filas,
                    ),
                  ),
          ),
        ],
      ),
      if (total > 0)
        Card(
          child: ExpansionTile(
            key: const PageStorageKey('grafico-cartera-edades'),
            initiallyExpanded: true,
            title: const Text('Cartera por edades'),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [GraficoEdades(totales, alto: amplia ? 155 : 135)],
          ),
        ),
      if (ctx.puedeOperar && seleccionables.isNotEmpty)
        CheckboxListTile(
          dense: true,
          tristate: true,
          title: Text(
            'Seleccionar cartera pendiente (${seleccionables.length} facturas)',
          ),
          value: estadoGrupo(seleccionables),
          onChanged: (_) => _marcarCuentas(
            seleccionables,
            estadoGrupo(seleccionables) != true,
          ),
        ),
      if (_agrupacion == AgrupacionCartera.categoria && _categoria == null)
        const Text(
          'Una factura puede figurar en varias categorías. El total general la cuenta una vez.',
        ),
      const SizedBox(height: 8),
    ];
    return ListadoTesoreria(
      key: const ValueKey('edades'),
      criterio: (
        _agrupacion,
        _categoria,
        _centro,
        _edadesTexto(_edades),
        _busqueda.text,
        orden,
        _ascEdades,
      ),
      items: filas,
      etiqueta: switch (_agrupacion) {
        AgrupacionCartera.edad => 'edades',
        AgrupacionCartera.categoria => 'categorías',
        AgrupacionCartera.centro => 'centros',
        AgrupacionCartera.tercero => 'terceros',
      },
      padding: padding,
      controles: controles,
      vacio: const VacioTesoreria(
        'No hay cuentas por pagar abiertas con este filtro.',
        icono: Icons.bar_chart,
      ),
      contenido: (pagina) => amplia
          ? TablaTesoreriaFija(
              anchos: [
                porTramo ? 220 : 194,
                if (porTercero) 130,
                if (!porTramo) ...List.filled(kEdadesCartera.length, 103.0),
                120,
                100,
              ],
              columnaOrden: encabezados.indexOf(orden),
              seleccion: ctx.puedeOperar,
              ascendente: _ascEdades,
              columnas: [
                for (final e in encabezados)
                  DataColumn(
                    label: Text(
                      e,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    tooltip: e,
                    numeric:
                        e == 'Total' ||
                        e == participacion ||
                        kEdadesCartera.contains(e),
                    onSort: (_, asc) => ordenar(e, asc),
                  ),
              ],
              filas: [
                for (final f in pagina)
                  DataRow(
                    selected: estadoGrupo(ids(f)) == true,
                    onSelectChanged: ctx.puedeOperar && ids(f).isNotEmpty
                        ? (marcar) => _marcarCuentas(ids(f), marcar == true)
                        : null,
                    cells: [
                      DataCell(
                        TextoCeldaTesoreria(
                          f.clave,
                          estilo: porTramo ? resalte(f.clave) : null,
                        ),
                      ),
                      if (porTercero) DataCell(TextoCeldaTesoreria(f.detalle)),
                      if (!porTramo)
                        for (final e in kEdadesCartera)
                          DataCell(
                            TextoCeldaTesoreria(
                              f.porEdad[e] == 0
                                  ? ''
                                  : copTesoreria(f.porEdad[e], entero: true),
                              estilo: resalte(e),
                            ),
                          ),
                      DataCell(
                        TextoCeldaTesoreria(
                          copTesoreria(f.total, entero: true),
                          estilo:
                              (porTramo ? resalte(f.clave) : null) ??
                              const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      DataCell(
                        TextoCeldaTesoreria(
                          porcentajeTesoreria(f.total, total),
                          estilo:
                              (porTramo ? resalte(f.clave) : null) ??
                              const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
              ],
            )
          : ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final f in pagina)
                  Card(
                    child: ListTile(
                      dense: true,
                      title: TextoCeldaTesoreria(
                        f.clave,
                        estilo:
                            (porTramo ? resalte(f.clave) : null) ??
                            const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      trailing: ctx.puedeOperar && ids(f).isNotEmpty
                          ? Checkbox(
                              tristate: true,
                              value: estadoGrupo(ids(f)),
                              onChanged: (_) => _marcarCuentas(
                                ids(f),
                                estadoGrupo(ids(f)) != true,
                              ),
                            )
                          : null,
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${copTesoreria(f.total, entero: true)} · ${porcentajeTesoreria(f.total, total)}',
                            style: porTramo ? resalte(f.clave) : null,
                          ),
                          if (f.detalle.isNotEmpty) Text(f.detalle),
                          if (!porTramo)
                            for (final e in kEdadesCartera)
                              if (f.porEdad[e]! > 0)
                                Text(
                                  '$e · ${copTesoreria(f.porEdad[e], entero: true)}',
                                  style: resalte(e),
                                ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
