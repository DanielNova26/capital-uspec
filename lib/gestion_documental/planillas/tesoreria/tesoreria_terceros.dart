// Terceros de Tesorería: identidad de Compras + datos de pago.
//
// Solo se listan por defecto los que ya tienen banco o cuenta; los que tienen
// datos incompletos se filtran aparte para completarlos en un paso.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tesoreria_excel.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_listado.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

enum FiltroTerceros { conDatos, porCompletar, todos }

List<TesoreriaDato> filtrarTerceros(
  List<TesoreriaDato> terceros,
  FiltroTerceros filtro,
  String busqueda,
) {
  final q = busqueda.trim().toLowerCase();
  return terceros.where((t) {
    final conDatos = t['conDatosPago'] == true;
    final completo = ((t['faltantes'] as List?) ?? const []).isEmpty;
    final pasa = switch (filtro) {
      FiltroTerceros.conDatos => conDatos,
      FiltroTerceros.porCompletar => conDatos && !completo,
      FiltroTerceros.todos => true,
    };
    if (!pasa) return false;
    if (q.isEmpty) return true;
    return '${t['documento']} ${t['razonSocial']} ${t['correoPagos']} '
            '${bancoTercero(t['bancoCodigo'])}'
        .toLowerCase()
        .contains(q);
  }).toList();
}

class TercerosTab extends StatefulWidget {
  const TercerosTab({super.key, required this.ctx});
  final TesoreriaCtx ctx;

  @override
  State<TercerosTab> createState() => _TercerosTabState();
}

class _TercerosTabState extends State<TercerosTab> {
  var _filtro = FiltroTerceros.conDatos;
  var _busqueda = '';
  String? _categoria;
  var _completando = false;

  TesoreriaCtx get ctx => widget.ctx;

  /// Terceros con RUT en su expediente de Compras y datos aún vacíos que el
  /// RUT puede aportar (no los bancarios).
  List<TesoreriaDato> get _conRutPorCompletar => [
    for (final t in ctx.terceros)
      if (t['tieneRut'] == true &&
          ['${t['direccion'] ?? ''}', '${t['telefono'] ?? ''}', '${t['correoPagos'] ?? ''}', '${t['ciudad'] ?? ''}']
              .any((v) => v.trim().isEmpty))
        t,
  ];

  Future<void> _completarDesdeRut() async {
    final pendientes = _conRutPorCompletar;
    final ok = await confirmarTesoreria(
      context,
      titulo: 'Traer datos de los RUT de Compras',
      mensaje:
          'Se leen los RUT del expediente de ${pendientes.length} tercero'
          '${pendientes.length == 1 ? '' : 's'} y se completan solo los datos vacíos '
          '(dirección, teléfono, ciudad, correo y DV). Nunca se reemplaza un dato '
          'existente ni los datos bancarios.',
      aceptar: 'Traer datos',
    );
    if (!ok || !mounted) return;
    setState(() => _completando = true);
    var completados = 0;
    final errores = <String>[];
    try {
      for (var i = 0; i < pendientes.length; i += 10) {
        final r = await ctx.operar('completarDesdeRut', {
          'documentos': [for (final t in pendientes.skip(i).take(10)) t['documento']],
        });
        completados += (r['completados'] as num?)?.toInt() ?? 0;
        for (final x in filasTesoreria(r['resultados'])) {
          if ('${x['error'] ?? ''}'.isNotEmpty) errores.add('${x['documento']}: ${x['error']}');
        }
      }
    } catch (e) {
      errores.add(mensajeErrorTesoreria(e));
    } finally {
      await ctx.recargar();
      if (mounted) setState(() => _completando = false);
    }
    if (!mounted) return;
    if (errores.isEmpty) {
      avisoTesoreria(context, '$completados tercero${completados == 1 ? '' : 's'} completado${completados == 1 ? '' : 's'} desde su RUT.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: Text('$completados completados · ${errores.length} sin leer'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No se pudieron completar los terceros indicados. Revisa el '
                  'motivo de cada uno y vuelve a intentar. Si el PDF no tiene '
                  'texto, completa sus datos a mano o carga el PDF de la DIAN.',
                ),
                const SizedBox(height: 8),
                for (final e in errores.take(30)) Text('· $e', style: Theme.of(dctx).textTheme.bodySmall),
                if (errores.length > 30) Text('… y ${errores.length - 30} más.'),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('Cerrar'))],
      ),
    );
  }

  Future<void> _informe(List<TesoreriaDato> lista) async {
    try {
      await FileSaver.instance.saveFile(
        name: 'terceros_${ctx.empresaId}',
        bytes: informeTercerosTesoreria(lista),
        fileExtension: 'xlsx',
        mimeType: MimeType.microsoftExcel,
      );
    } catch (e) {
      if (mounted) avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
    }
  }

  Future<void> _editar([TesoreriaDato? t]) async {
    final r = await editarTerceroTesoreria(context, ctx, actual: t);
    if (r == null || !mounted) return;
    final notificados = (r['comprasNotificados'] as num?)?.toInt() ?? 0;
    avisoTesoreria(
      context,
      r['nuevo'] == true
          ? 'Tercero creado. ${notificados > 0 ? 'Compras recibió el aviso para asignar su categoría.' : 'Compras deberá asignar su categoría.'}'
          : 'Datos del tercero guardados.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final categorias = ctx.categoriasPorNit;
    final todos = ctx.terceros
        .where(
          (t) =>
              _categoria == null ||
              categoriasCartera(
                categorias,
                t['documento'],
              ).contains(_categoria),
        )
        .toList();
    final lista = filtrarTerceros(todos, _filtro, _busqueda);
    final conteo = {
      for (final f in FiltroTerceros.values)
        f: filtrarTerceros(todos, f, '').length,
    };
    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        return ListadoTesoreria<TesoreriaDato>(
          items: lista,
          etiqueta: 'terceros',
          criterio: (_filtro, _categoria, _busqueda),
          padding: EdgeInsets.symmetric(
            horizontal: amplia ? 18 : 12,
            vertical: 8,
          ),
          controles: [
            EncabezadoTesoreria(
              titulo: 'Terceros',
              ayuda:
                  'Personas y empresas a las que se les paga. La razón social y '
                  'la categoría vienen de Compras; banco, cuenta y correo de '
                  'pagos se registran aquí. El correo de pagos es el mismo del '
                  'RUT. Un tercero nuevo creado aquí llega a Compras para que '
                  'le asignen su categoría.',
              acciones: [
                if (ctx.puedeOperar)
                  FilledButton.icon(
                    onPressed: () => _editar(),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: const Text('Nuevo tercero'),
                  ),
                if (ctx.puedeOperar && _conRutPorCompletar.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _completando ? null : _completarDesdeRut,
                    icon: _completando
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.document_scanner_outlined),
                    label: Text(
                      'Traer datos de RUT (${_conRutPorCompletar.length})',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: lista.isEmpty ? null : () => _informe(lista),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Informe Excel'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (amplia) ...[
              FilaKpi([
                KpiTesoreria(
                  titulo: 'Listos para pago',
                  valor:
                      '${todos.where((t) => t['conDatosPago'] == true && ((t['faltantes'] as List?) ?? []).isEmpty).length}',
                  color: const Color(0xFF047857),
                  icono: Icons.verified_outlined,
                ),
                KpiTesoreria(
                  titulo: 'Datos de pago por completar',
                  valor: '${conteo[FiltroTerceros.porCompletar]}',
                  color: const Color(0xFFB45309),
                  icono: Icons.person_search_outlined,
                ),
                KpiTesoreria(
                  titulo: 'Con RUT para completar datos',
                  valor: '${_conRutPorCompletar.length}',
                  icono: Icons.document_scanner_outlined,
                ),
              ]),
              const SizedBox(height: 16),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in FiltroTerceros.values)
                  ChoiceChip(
                    selected: _filtro == f,
                    onSelected: (_) => setState(() => _filtro = f),
                    label: Text(switch (f) {
                      FiltroTerceros.conDatos =>
                        'Con datos de pago (${conteo[f]})',
                      FiltroTerceros.porCompletar =>
                        'Por completar (${conteo[f]})',
                      FiltroTerceros.todos => 'Todos (${conteo[f]})',
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FiltroCategoriaCompras(
                ctx: ctx,
                categoria: _categoria,
                onChanged: (v) => setState(() => _categoria = v),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar por NIT, razón social, correo o banco',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _busqueda = v),
            ),
            const SizedBox(height: 12),
          ],
          vacio: VacioTesoreria(
            _filtro == FiltroTerceros.porCompletar
                ? 'Todos los terceros con datos de pago están completos.'
                : 'No hay terceros con este filtro.',
            icono: Icons.people_outline,
          ),
          contenido: (pagina) => amplia
              ? TablaTesoreriaFija(
                  anchos: const [116, 225, 116, 190, 111, 121, 110, 47, 110],
                  columnas: const [
                    DataColumn(label: Text('NIT / Documento')),
                    DataColumn(label: Text('Razón social')),
                    DataColumn(label: Text('Categorías')),
                    DataColumn(label: Text('Correo de pagos')),
                    DataColumn(label: Text('Banco')),
                    DataColumn(label: Text('Tipo de cuenta')),
                    DataColumn(label: Text('No. cuenta')),
                    DataColumn(label: Text('RUT')),
                    DataColumn(label: Text('Estado')),
                  ],
                  filas: [
                    for (final t in pagina)
                      DataRow(
                        onSelectChanged: ctx.puedeOperar
                            ? (_) => _editar(t)
                            : null,
                        cells: [
                          DataCell(TextoCeldaTesoreria(_documento(t))),
                          DataCell(TextoCeldaTesoreria('${t['razonSocial']}')),
                          DataCell(
                            TextoCeldaTesoreria(
                              categoriasCartera(
                                categorias,
                                t['documento'],
                              ).join(', '),
                            ),
                          ),
                          DataCell(
                            TextoCeldaTesoreria('${t['correoPagos'] ?? ''}'),
                          ),
                          DataCell(
                            TextoCeldaTesoreria(bancoTercero(t['bancoCodigo'])),
                          ),
                          DataCell(
                            TextoCeldaTesoreria(
                              kTiposCuentaTercero['${t['tipoCuenta']}'] ?? '',
                            ),
                          ),
                          DataCell(
                            TextoCeldaTesoreria('${t['numeroCuenta'] ?? ''}'),
                          ),
                          DataCell(_Rut(t['tieneRut'] == true)),
                          DataCell(_EstadoTercero(t)),
                        ],
                      ),
                  ],
                )
              : ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final t in pagina)
                      Card(
                        child: ListTile(
                          onTap: ctx.puedeOperar ? () => _editar(t) : null,
                          title: Text(
                            '${t['razonSocial']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_documento(t)),
                              Text(
                                categoriasCartera(
                                  categorias,
                                  t['documento'],
                                ).join(', '),
                              ),
                              if ('${t['bancoCodigo'] ?? ''}'.isNotEmpty)
                                Text(
                                  '${bancoTercero(t['bancoCodigo'])} · '
                                  '${kTiposCuentaTercero['${t['tipoCuenta']}'] ?? ''} '
                                  '${t['numeroCuenta'] ?? ''}',
                                ),
                              if ('${t['correoPagos'] ?? ''}'.isNotEmpty)
                                Text('${t['correoPagos']}'),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  _EstadoTercero(t),
                                  _Rut(t['tieneRut'] == true),
                                ],
                              ),
                            ],
                          ),
                          trailing: ctx.puedeOperar
                              ? const Icon(Icons.edit_outlined)
                              : null,
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  String _documento(TesoreriaDato t) {
    final tipo = '${t['tipoDocumento'] ?? 'NIT'}';
    final dv = '${t['dv'] ?? ''}';
    return tipo == 'NIT' && dv.isNotEmpty
        ? '${t['documento']}-$dv'
        : '$tipo ${t['documento']}';
  }
}

class _Rut extends StatelessWidget {
  const _Rut(this.tiene);
  final bool tiene;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tiene ? 'RUT cargado en Compras' : 'Sin RUT en Compras',
    child: Icon(
      tiene ? Icons.description : Icons.description_outlined,
      size: 20,
      color: tiene
          ? Colors.green.shade700
          : Theme.of(context).colorScheme.outline,
    ),
  );
}

class _EstadoTercero extends StatelessWidget {
  const _EstadoTercero(this.t);
  final TesoreriaDato t;

  @override
  Widget build(BuildContext context) {
    final faltan = ((t['faltantes'] as List?) ?? const []).map((e) => '$e');
    final pendienteCategoria = t['pendienteCategoria'] == true;
    final color = faltan.isEmpty
        ? Colors.green.shade700
        : Colors.orange.shade800;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Tooltip(
            message: faltan.isEmpty
                ? 'Listo para pago'
                : 'Falta: ${faltan.join(', ')}',
            child: Text(
              faltan.isEmpty
                  ? 'Completo'
                  : 'Falta ${faltan.length} dato${faltan.length == 1 ? '' : 's'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (pendienteCategoria) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: 'Compras aún no asigna la categoría',
            child: Icon(
              Icons.category_outlined,
              size: 18,
              color: Colors.orange.shade800,
            ),
          ),
        ],
      ],
    );
  }
}

/// Formulario de tercero. Devuelve la respuesta del servidor si se guardó.
Future<TesoreriaDato?> editarTerceroTesoreria(
  BuildContext context,
  TesoreriaCtx ctx, {
  TesoreriaDato? actual,
  String? documentoInicial,
}) {
  final editando = actual != null;
  var tipoDocumento = '${actual?['tipoDocumento'] ?? 'NIT'}';
  if (!kTiposDocumentoTercero.containsKey(tipoDocumento)) tipoDocumento = 'NIT';
  final documento = TextEditingController(
    text: '${actual?['documento'] ?? documentoInicial ?? ''}',
  );
  final razon = TextEditingController(text: '${actual?['razonSocial'] ?? ''}');
  final correo = TextEditingController(text: '${actual?['correoPagos'] ?? ''}');
  final numero = TextEditingController(
    text: ctx.verNumeroCuenta ? '${actual?['numeroCuenta'] ?? ''}' : '',
  );
  final direccion = TextEditingController(text: '${actual?['direccion'] ?? ''}');
  final telefono = TextEditingController(text: '${actual?['telefono'] ?? ''}');
  final ciudad = TextEditingController(text: '${actual?['ciudad'] ?? ''}');
  final contacto = TextEditingController(text: '${actual?['contacto'] ?? ''}');
  String? banco = '${actual?['bancoCodigo'] ?? ''}'.trim().isEmpty
      ? null
      : '${actual!['bancoCodigo']}'.padLeft(4, '0');
  if (banco != null && !kBancosTercero.containsKey(banco)) banco = null;
  String? tipoCuenta = kTiposCuentaTercero.containsKey('${actual?['tipoCuenta']}')
      ? '${actual!['tipoCuenta']}'
      : null;
  final form = GlobalKey<FormState>();
  var guardando = false;
  var leyendoRut = false;
  String? error;
  String? existente;
  // RUT subido en este formulario: se guarda en el expediente de Compras si
  // el tercero aún no tiene uno.
  String? rutBase64;
  String? rutNombre;
  var rutEnCompras = actual?['tieneRut'] == true;

  void completarDesde(TesoreriaDato t) {
    void poner(TextEditingController c, Object? v) {
      if (c.text.trim().isEmpty && '${v ?? ''}'.trim().isNotEmpty) c.text = '$v';
    }

    rutEnCompras = t['tieneRut'] == true;
    poner(razon, t['razonSocial']);
    poner(correo, t['correoPagos']);
    poner(direccion, t['direccion']);
    poner(telefono, t['telefono']);
    poner(ciudad, t['ciudad']);
    if (ctx.verNumeroCuenta) poner(numero, t['numeroCuenta']);
    final b = '${t['bancoCodigo'] ?? ''}'.padLeft(4, '0');
    if (banco == null && kBancosTercero.containsKey(b)) banco = b;
    if (tipoCuenta == null &&
        kTiposCuentaTercero.containsKey('${t['tipoCuenta']}')) {
      tipoCuenta = '${t['tipoCuenta']}';
    }
  }

  InputDecoration deco(String label, {String? ayuda, Widget? sufijo}) =>
      InputDecoration(labelText: label, helperText: ayuda, suffixIcon: sufijo);

  return mostrarFormularioTesoreria<TesoreriaDato>(
    context,
    titulo: editando ? 'Editar tercero' : 'Nuevo tercero',
    cuerpo: (dctx, setLocal) {
      final dv = digitoTercero(tipoDocumento, documento.text.trim());
      Future<void> leerRut({bool expediente = false}) async {
        setLocal(() {
          leyendoRut = true;
          error = null;
        });
        try {
          final TesoreriaDato r;
          if (expediente) {
            r = await ctx.operar('leerRut', {'documento': documento.text.trim()});
          } else {
            final file = await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: ['pdf'],
              withData: true,
            );
            final bytes = file?.files.single.bytes;
            if (bytes == null) return;
            if (bytes.length > 6 * 1024 * 1024) {
              throw StateError('El RUT debe pesar máximo 6 MB.');
            }
            final b64 = base64Encode(bytes);
            r = await ctx.operar('leerRut', {'pdfBase64': b64});
            rutBase64 = b64;
            rutNombre = file!.files.single.name;
          }
          void fijar(TextEditingController c, Object? v) {
            final s = '${v ?? ''}'.trim();
            if (s.isNotEmpty) c.text = s;
          }

          if (!editando) {
            if (kTiposDocumentoTercero.containsKey('${r['tipoDocumento']}')) {
              tipoDocumento = '${r['tipoDocumento']}';
            }
            fijar(documento, r['documento']);
          } else if ('${r['documento'] ?? ''}'.isNotEmpty &&
              r['documento'] != documento.text.trim()) {
            throw StateError(
              'El RUT es del documento ${r['documento']}, no de este tercero.',
            );
          }
          fijar(razon, r['razonSocial']);
          fijar(correo, r['correo']);
          fijar(direccion, r['direccion']);
          fijar(telefono, r['telefono']);
          fijar(ciudad, r['ciudad']);
          if (dctx.mounted) {
            avisoTesoreria(
              dctx,
              r['textoLeido'] == true
                  ? 'Datos del RUT cargados. Revísalos antes de guardar.'
                  : 'El PDF no tiene texto legible (puede ser escaneado). Diligencia los datos.',
            );
          }
        } catch (e) {
          error = mensajeErrorTesoreria(e);
        } finally {
          setLocal(() => leyendoRut = false);
        }
      }

      return Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (rutEnCompras)
                        FilledButton.tonalIcon(
                          onPressed: leyendoRut || guardando
                              ? null
                              : () => leerRut(expediente: true),
                          icon: leyendoRut
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.folder_shared_outlined),
                          label: const Text('Leer RUT del expediente de Compras'),
                        ),
                      OutlinedButton.icon(
                        onPressed: leyendoRut || guardando ? null : () => leerRut(),
                        icon: const Icon(Icons.upload_file),
                        label: Text(rutEnCompras ? 'Subir otro RUT (PDF)' : 'Leer datos del RUT (PDF)'),
                      ),
                    ],
                  ),
                ),
                const AyudaTesoreria(
                  'Lee el RUT que ya está en el expediente del proveedor en '
                  'Compras, o sube el RUT en PDF descargado de la DIAN. Se leen '
                  'NIT, dígito de verificación, razón social, dirección, ciudad, '
                  'teléfono y correo. Revisa todo antes de guardar. Si el tercero '
                  'no tiene RUT en Compras, el que subas queda en su expediente '
                  'para revisión de Calidad.',
                  titulo: 'RUT',
                ),
              ],
            ),
            if (rutBase64 != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  rutEnCompras
                      ? 'El tercero ya tiene RUT en Compras: el PDF subido solo se usó para leer los datos.'
                      : 'Al guardar, este RUT queda en el expediente de Compras (pendiente de revisión de Calidad).',
                  style: Theme.of(dctx).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: tipoDocumento,
                    isExpanded: true,
                    decoration: deco('Tipo'),
                    items: [
                      for (final e in kTiposDocumentoTercero.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.key == 'NIT' ? 'NIT' : e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: editando
                        ? null
                        : (v) => setLocal(() => tipoDocumento = v ?? 'NIT'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: documento,
                    readOnly: editando,
                    keyboardType: tipoDocumento == 'PA'
                        ? TextInputType.text
                        : TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        tipoDocumento == 'PA' ? RegExp('[A-Za-z0-9]') : RegExp(r'\d'),
                      ),
                      LengthLimitingTextInputFormatter(15),
                    ],
                    decoration: deco(
                      'Documento',
                      ayuda: 'Sin puntos ni dígito de verificación',
                    ),
                    onChanged: (v) => setLocal(() {
                      final t = ctx.tercero(v.trim());
                      existente = t == null ? null : '${t['razonSocial']}';
                      if (t != null) completarDesde(t);
                    }),
                    validator: (v) {
                      final s = (v ?? '').trim();
                      if (tipoDocumento == 'PA') {
                        return RegExp(r'^[A-Za-z0-9]{5,15}$').hasMatch(s)
                            ? null
                            : 'De 5 a 15 caracteres';
                      }
                      return RegExp(r'^\d{5,15}$').hasMatch(s)
                          ? null
                          : 'De 5 a 15 dígitos';
                    },
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 64,
                  child: InputDecorator(
                    decoration: deco('DV'),
                    child: Text(dv.isEmpty ? '—' : dv),
                  ),
                ),
              ],
            ),
            if (!editando && existente != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Ya existe: $existente. Se completarán sus datos.',
                  style: TextStyle(color: Colors.orange.shade800),
                ),
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: razon,
              textCapitalization: TextCapitalization.characters,
              decoration: deco('Razón social o nombre completo'),
              validator: (v) =>
                  (v ?? '').trim().length < 3 ? 'Escribe la razón social' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: correo,
              keyboardType: TextInputType.emailAddress,
              decoration: deco('Correo de pagos', ayuda: 'El mismo correo del RUT'),
              validator: (v) =>
                  correoValido(v ?? '') ? null : 'Escribe un correo válido',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: banco,
              isExpanded: true,
              decoration: deco('Banco'),
              items: [
                for (final e in kBancosTercero.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text('${e.key} · ${e.value}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setLocal(() => banco = v),
              validator: (v) => v == null ? 'Selecciona el banco' : null,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: tipoCuenta,
                    isExpanded: true,
                    decoration: deco('Tipo de cuenta'),
                    items: [
                      for (final e in kTiposCuentaTercero.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setLocal(() => tipoCuenta = v),
                    validator: (v) => v == null ? 'Selecciona el tipo' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: numero,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(20),
                    ],
                    decoration: deco(
                      'Número de cuenta',
                      ayuda: editando && !ctx.verNumeroCuenta
                          ? 'Escríbelo de nuevo para cambiarlo'
                          : null,
                    ),
                    validator: (v) => RegExp(r'^\d{4,20}$').hasMatch((v ?? '').trim())
                        ? null
                        : 'De 4 a 20 dígitos',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: direccion,
              decoration: deco('Dirección'),
              validator: (v) =>
                  (v ?? '').trim().length < 3 ? 'Escribe la dirección' : null,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: telefono,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(15),
                    ],
                    decoration: deco('Teléfono'),
                    validator: (v) => (v ?? '').trim().length < 7
                        ? 'De 7 a 15 dígitos'
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: ciudad,
                    decoration: deco('Ciudad (opcional)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: contacto,
              decoration: deco('Contacto (opcional)'),
            ),
            if (actual != null && actual['pendienteCategoria'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Compras aún no asigna la categoría de este tercero.',
                  style: TextStyle(color: Colors.orange.shade800),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(dctx).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    },
    acciones: (dctx, setLocal) => [
      if (editando && ctx.puedeEliminar)
        TextButton(
          onPressed: guardando
              ? null
              : () async {
                  final ok = await eliminarTesoreria(
                    dctx,
                    ctx,
                    tipo: 'tercero',
                    datos: {'documento': actual['documento']},
                    que: 'el tercero ${actual['razonSocial']}',
                    detalle: actual['origen'] == 'tesoreria'
                        ? 'Se borran sus datos de pago y su ficha de Compras creada desde Tesorería. '
                        : 'Se borran sus datos de pago; su ficha de Compras se conserva. ',
                  );
                  if (ok && dctx.mounted) Navigator.pop(dctx);
                },
          style: TextButton.styleFrom(foregroundColor: Theme.of(dctx).colorScheme.error),
          child: const Text('Eliminar'),
        ),
      TextButton(
        onPressed: guardando ? null : () => Navigator.pop(dctx),
        child: const Text('Cancelar'),
      ),
      FilledButton.icon(
        onPressed: guardando || leyendoRut
            ? null
            : () async {
                if (!form.currentState!.validate()) return;
                setLocal(() {
                  guardando = true;
                  error = null;
                });
                try {
                  final r = await ctx.operar('guardarTercero', {
                    'tipoDocumento': tipoDocumento,
                    'documento': documento.text.trim(),
                    'dv': digitoTercero(tipoDocumento, documento.text.trim()),
                    'razonSocial': razon.text.trim(),
                    'correoPagos': correo.text.trim(),
                    'bancoCodigo': banco,
                    'tipoCuenta': tipoCuenta,
                    'numeroCuenta': numero.text.trim(),
                    'direccion': direccion.text.trim(),
                    'telefono': telefono.text.trim(),
                    'ciudad': ciudad.text.trim(),
                    'contacto': contacto.text.trim(),
                    if (rutBase64 != null && !rutEnCompras) ...{
                      'rutPdfBase64': rutBase64,
                      'rutNombre': rutNombre ?? 'RUT.pdf',
                    },
                  });
                  await ctx.recargar();
                  if (dctx.mounted) Navigator.pop(dctx, r);
                } catch (e) {
                  error = mensajeErrorTesoreria(e);
                } finally {
                  if (dctx.mounted) setLocal(() => guardando = false);
                }
              },
        icon: guardando
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.save_outlined),
        label: const Text('Guardar tercero'),
      ),
    ],
  );
}
