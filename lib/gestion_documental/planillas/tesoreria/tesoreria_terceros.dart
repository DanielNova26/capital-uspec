// Terceros de Tesorería: identidad de Compras + datos de pago.
//
// Solo se listan por defecto los que ya tienen banco o cuenta; los que tienen
// datos incompletos se filtran aparte para completarlos en un paso.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_excel.dart';
import 'tesoreria_logic.dart';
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

  TesoreriaCtx get ctx => widget.ctx;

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
    final todos = ctx.terceros;
    final lista = filtrarTerceros(todos, _filtro, _busqueda);
    final conteo = {
      for (final f in FiltroTerceros.values)
        f: filtrarTerceros(todos, f, '').length,
    };
    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        return ListView(
          padding: EdgeInsets.all(amplia ? 24 : 16),
          children: [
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
                OutlinedButton.icon(
                  onPressed: lista.isEmpty ? null : () => _informe(lista),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Informe Excel'),
                ),
              ],
            ),
            const SizedBox(height: 16),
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
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar por NIT, razón social, correo o banco',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _busqueda = v),
            ),
            const SizedBox(height: 12),
            if (lista.isEmpty)
              VacioTesoreria(
                _filtro == FiltroTerceros.porCompletar
                    ? 'Todos los terceros con datos de pago están completos.'
                    : 'No hay terceros con este filtro.',
                icono: Icons.people_outline,
              )
            else if (amplia)
              tablaHorizontal(
                PagedDataTable(
                  etiqueta: 'terceros',
                  tabla: DataTable(
                    showCheckboxColumn: false,
                    columnSpacing: 20,
                    columns: const [
                      DataColumn(label: Text('NIT / Documento')),
                      DataColumn(label: Text('Razón social')),
                      DataColumn(label: Text('Correo de pagos')),
                      DataColumn(label: Text('Banco')),
                      DataColumn(label: Text('Tipo de cuenta')),
                      DataColumn(label: Text('No. cuenta')),
                      DataColumn(label: Text('RUT')),
                      DataColumn(label: Text('Estado')),
                    ],
                    rows: [
                      for (final t in lista)
                        DataRow(
                          onSelectChanged: ctx.puedeOperar
                              ? (_) => _editar(t)
                              : null,
                          cells: [
                            DataCell(Text(_documento(t))),
                            DataCell(
                              SizedBox(
                                width: 260,
                                child: Text(
                                  '${t['razonSocial']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            DataCell(Text('${t['correoPagos'] ?? ''}')),
                            DataCell(Text(bancoTercero(t['bancoCodigo']))),
                            DataCell(
                              Text(
                                kTiposCuentaTercero['${t['tipoCuenta']}'] ??
                                    '',
                              ),
                            ),
                            DataCell(Text('${t['numeroCuenta'] ?? ''}')),
                            DataCell(_Rut(t['tieneRut'] == true)),
                            DataCell(_EstadoTercero(t)),
                          ],
                        ),
                    ],
                  ),
                ),
              )
            else
              PagedListSection<TesoreriaDato>(
                items: lista,
                etiqueta: 'terceros',
                itemBuilder: (context, t, _) => Card(
                  child: ListTile(
                    onTap: ctx.puedeOperar ? () => _editar(t) : null,
                    title: Text(
                      '${t['razonSocial']}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_documento(t)),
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
              ),
          ],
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
      color: tiene ? Colors.green.shade700 : Theme.of(context).colorScheme.outline,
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
    final color = faltan.isEmpty ? Colors.green.shade700 : Colors.orange.shade800;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        Tooltip(
          message: faltan.isEmpty ? 'Listo para pago' : 'Falta: ${faltan.join(', ')}',
          child: Text(
            faltan.isEmpty ? 'Completo' : 'Falta ${faltan.length} dato${faltan.length == 1 ? '' : 's'}',
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        ),
        if (pendienteCategoria)
          Tooltip(
            message: 'Compras aún no asigna la categoría',
            child: Icon(
              Icons.category_outlined,
              size: 18,
              color: Colors.orange.shade800,
            ),
          ),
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

  void completarDesde(TesoreriaDato t) {
    void poner(TextEditingController c, Object? v) {
      if (c.text.trim().isEmpty && '${v ?? ''}'.trim().isNotEmpty) c.text = '$v';
    }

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
      Future<void> leerRut() async {
        setLocal(() {
          leyendoRut = true;
          error = null;
        });
        try {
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
          final r = await ctx.operar('leerRut', {
            'pdfBase64': base64Encode(bytes),
          });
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
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: leyendoRut || guardando ? null : leerRut,
                    icon: leyendoRut
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file),
                    label: const Text('Leer datos del RUT (PDF)'),
                  ),
                ),
                const AyudaTesoreria(
                  'Sube el RUT en PDF descargado de la DIAN. Se leen NIT, '
                  'dígito de verificación, razón social, dirección, ciudad, '
                  'teléfono y correo. Revisa todo antes de guardar.',
                  titulo: 'RUT',
                ),
              ],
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
