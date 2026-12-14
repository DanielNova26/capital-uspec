import 'dart:typed_data';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/guarded_module_page.dart';
import '../pp_beneficiarios_screen.dart';
import 'tesoreria_excel.dart';
import 'tesoreria_service.dart';

class PpTesoreriaScreen extends StatelessWidget {
  const PpTesoreriaScreen({
    super.key,
    required this.userId,
    required this.empresaId,
  });
  final String userId;
  final String empresaId;

  @override
  Widget build(BuildContext context) => GuardedModulePage(
    userIdentity: userId,
    appId: 'planillaspagodashboard',
    pageTitle: 'Presupuesto y tesorería',
    fallbackEmpresaId: empresaId,
    child: _TesoreriaLoader(userId: userId, empresaId: empresaId),
  );
}

class _TesoreriaLoader extends StatefulWidget {
  const _TesoreriaLoader({required this.userId, required this.empresaId});
  final String userId;
  final String empresaId;
  @override
  State<_TesoreriaLoader> createState() => _TesoreriaLoaderState();
}

class _TesoreriaLoaderState extends State<_TesoreriaLoader> {
  late final _service = TesoreriaService(widget.empresaId);
  late Future<TesoreriaDato> _data = _service.operar('cargar');
  Future<void> _reload() async {
    final future = _service.operar('cargar');
    setState(() => _data = future);
    await future;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<TesoreriaDato>(
    future: _data,
    builder: (context, snap) {
      if (snap.hasData) {
        return TesoreriaWorkspace(
          key: ValueKey(widget.empresaId),
          empresaId: widget.empresaId,
          data: snap.data!,
          onOperate: _service.operar,
          onReload: _reload,
          onBeneficiarios: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PpBeneficiariosScreen(
                empresaId: widget.empresaId,
                userId: widget.userId,
              ),
            ),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Presupuesto y tesorería')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: snap.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'No se pudo abrir presupuesto y tesorería. Comprueba el acceso de Planillas en Admin.',
                      ),
                      const SizedBox(height: 12),
                      Text('${snap.error}'),
                      TextButton(
                        onPressed: _reload,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    },
  );
}

/// Composición por espacio lógico. Mismos datos/permisos; panel lateral y tablas
/// en escritorio, selector por tarea y tarjetas en un área compacta.
class TesoreriaWorkspace extends StatefulWidget {
  const TesoreriaWorkspace({
    super.key,
    required this.empresaId,
    required this.data,
    required this.onOperate,
    required this.onReload,
    this.onBeneficiarios,
  });
  final String empresaId;
  final TesoreriaDato data;
  final Future<TesoreriaDato> Function(String, [TesoreriaDato]) onOperate;
  final Future<void> Function() onReload;
  final VoidCallback? onBeneficiarios;
  @override
  State<TesoreriaWorkspace> createState() => _TesoreriaWorkspaceState();
}

class _TesoreriaWorkspaceState extends State<TesoreriaWorkspace> {
  static const _secciones = [
    'Resumen',
    'Presupuesto',
    'Cuentas por pagar',
    'Planillas',
    'Proveedores',
    'Conceptos',
  ];
  static const _iconos = [
    Icons.insights_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.receipt_long_outlined,
    Icons.playlist_add_check_outlined,
    Icons.store_outlined,
    Icons.category_outlined,
  ];
  var _seccion = 0;
  var _periodo = DateFormat('yyyy-MM').format(DateTime.now());
  var _busqueda = '';
  var _soloVencidas = false;
  var _busy = false;
  var _working = false;
  final _seleccion = <String>{};
  String get _nivel => '${widget.data['nivel'] ?? ''}';
  bool get _edita => tesoreriaEditaPresupuesto(
    _nivel,
    gerenciaAutorizada: widget.data['puedeEditarPresupuesto'] == true,
  );
  bool get _opera => tesoreriaPreparaPagos(_nivel);
  List<TesoreriaDato> _filas(String key) => filasTesoreria(widget.data[key]);
  String _cop(Object? n) => NumberFormat.currency(
    locale: 'es_CO',
    symbol: r'$',
    decimalDigits: 2,
  ).format(((n as num?) ?? 0) / 100);
  String _nombreConcepto(Object? id) =>
      _filas('conceptos')
          .where((c) => c['id'] == id)
          .map((c) => '${c['codigo']} · ${c['nombre']}')
          .firstOrNull ??
      'Sin concepto';
  void _aviso(String mensaje) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(mensaje)));

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) _aviso('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<TesoreriaDato> _save(String accion, TesoreriaDato datos) async {
    setState(() => _working = true);
    try {
      final result = await widget.onOperate(accion, datos);
      if (!mounted) return result;
      await widget.onReload();
      if (mounted) _aviso('Cambios guardados en la empresa activa.');
      return result;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<Map<String, String>?> _form(
    String titulo,
    Map<String, String> campos, {
    Map<String, Map<String, String>> opciones = const {},
    Set<String> opcionales = const {},
    String? nota,
  }) async {
    final values = Map<String, String>.from(campos);
    final form = GlobalKey<FormState>();
    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (nota != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(nota),
                    ),
                  for (final campo in campos.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: opciones.containsKey(campo.key)
                          ? DropdownButtonFormField<String>(
                              initialValue:
                                  opciones[campo.key]!.containsKey(campo.value)
                                  ? campo.value
                                  : null,
                              isExpanded: true,
                              decoration: InputDecoration(labelText: campo.key),
                              items: [
                                for (final o in opciones[campo.key]!.entries)
                                  DropdownMenuItem(
                                    value: o.key,
                                    child: Text(
                                      o.value,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => values[campo.key] = v ?? '',
                              validator: (v) => (v ?? '').isEmpty
                                  ? 'Selecciona una opción'
                                  : null,
                            )
                          : TextFormField(
                              initialValue: campo.value,
                              decoration: InputDecoration(labelText: campo.key),
                              onChanged: (v) => values[campo.key] = v.trim(),
                              validator: (v) =>
                                  !opcionales.contains(campo.key) &&
                                      (v ?? '').trim().isEmpty
                                  ? 'Completa este campo'
                                  : null,
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, values);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Map<String, String> get _conceptosSalida => {
    for (final c in _filas(
      'conceptos',
    ).where((c) => c['tipo'] == 'salida' && c['activo'] != false))
      '${c['id']}': '${c['codigo']} · ${c['nombre']}',
  };

  Future<void> _concepto([TesoreriaDato? actual]) => _run(() async {
    final f = await _form(
      actual == null ? 'Nuevo concepto' : 'Editar concepto',
      {
        'Código': '${actual?['codigo'] ?? ''}',
        'Nombre': '${actual?['nombre'] ?? ''}',
        'Tipo': '${actual?['tipo'] ?? 'salida'}',
        'Estado': actual?['activo'] == false ? 'inactivo' : 'activo',
      },
      opciones: {
        'Tipo': actual == null
            ? {'entrada': 'Entrada', 'salida': 'Salida'}
            : {'${actual['tipo']}': '${actual['tipo']}'},
        'Estado': {'activo': 'Activo', 'inactivo': 'Inactivo'},
      },
      nota:
          'Gerencia define conceptos de entrada y salida. Para renombrar, conserva el código.',
    );
    if (f == null || !mounted) return;
    if (actual != null && f['Código'] != actual['codigo']) {
      throw StateError(
        'Para editar conserva el código. Usa Nuevo concepto para otro código.',
      );
    }
    await _save('guardarConcepto', {
      'codigo': f['Código'],
      'nombre': f['Nombre'],
      'tipo': f['Tipo'],
      'activo': f['Estado'] == 'activo',
    });
  });

  Future<void> _presupuesto(TesoreriaDato c) => _run(() async {
    final actual = _filas('presupuesto')
        .where((p) => p['conceptoId'] == c['id'] && p['periodo'] == _periodo)
        .firstOrNull;
    final f = await _form(
      'Ajustar ${c['nombre']}',
      {
        'Valor COP': (((actual?['valorCentavos'] as num?) ?? 0) / 100)
            .toStringAsFixed(2),
        'Motivo': '',
      },
      nota:
          'Período $_periodo. Pesos COP, sin separadores de miles. El ajuste conserva historial y no cambia pagos realizados.',
    );
    if (f == null || !mounted) return;
    await _save('guardarPresupuesto', {
      'conceptoId': c['id'],
      'periodo': _periodo,
      'valorCentavos': leerCentavosTesoreria(f['Valor COP']!),
      'motivo': f['Motivo'],
      'revision': actual?['revision'] ?? 0,
    });
  });

  Future<void> _manual() => _run(() async {
    final proveedores = _filas(
      'proveedores',
    ).where((p) => p['activo'] != false).toList();
    if (proveedores.isEmpty || _conceptosSalida.isEmpty) {
      throw StateError(
        'Crea el proveedor en Compras y un concepto de salida antes de registrar facturas.',
      );
    }
    final f = await _form(
      'Registrar cuenta por pagar',
      {
        'Proveedor': '',
        'Factura': '',
        'Vencimiento AAAA-MM-DD': DateFormat(
          'yyyy-MM-dd',
        ).format(DateTime.now()),
        'Saldo COP': '',
        'Concepto': '',
        'Centro de costo / referencia': '',
      },
      opciones: {
        'Proveedor': {
          for (final p in proveedores)
            '${p['id']}': '${p['nit']} · ${p['razonSocial']}',
        },
        'Concepto': _conceptosSalida,
      },
      nota:
          'La factura queda pendiente. Su registro no ejecuta presupuesto ni confirma un pago.',
      opcionales: {'Centro de costo / referencia'},
    );
    if (f == null || !mounted) return;
    final proveedor = proveedores.singleWhere((p) => p['id'] == f['Proveedor']);
    await _save('importarCuentas', {
      'origen': 'manual',
      'filas': [
        {
          'empresaOrigen': widget.empresaId,
          'nit': proveedor['nit'],
          'factura': f['Factura'],
          'vencimiento': f['Vencimiento AAAA-MM-DD'],
          'saldoCentavos': leerCentavosTesoreria(f['Saldo COP']!),
          'conceptoId': f['Concepto'],
          'centroCosto': f['Centro de costo / referencia'],
        },
      ],
    });
  });

  Future<void> _importar() => _run(() async {
    final concepto = await _form(
      'Concepto para el Excel',
      {'Concepto por defecto': ''},
      opciones: {'Concepto por defecto': _conceptosSalida},
      nota:
          'Solo se usa si la fila no trae CONCEPTO_CODIGO. Se mostrará una revisión antes de cargar.',
    );
    if (concepto == null || !mounted) return;
    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (file == null || !mounted) return;
    final bytes = file.files.single.bytes;
    if (bytes == null) throw StateError('No se pudo leer el archivo.');
    if (bytes.length > 15 * 1024 * 1024) {
      throw StateError('Usa un archivo de hasta 15 MB.');
    }
    final config = Map<String, dynamic>.from(
      widget.data['config'] as Map? ?? {},
    );
    final resultado = leerCuentasTesoreria(
      bytes,
      nombresEmpresa: {
        widget.empresaId,
        ...((widget.data['nombresEmpresa'] as List?) ?? []).map((n) => '$n'),
        if ('${config['empresaExcel'] ?? ''}'.isNotEmpty)
          '${config['empresaExcel']}',
      },
      conceptos: _filas('conceptos'),
      conceptoDefecto: concepto['Concepto por defecto'],
    );
    if (!mounted) return;
    final total = resultado.filas.fold<int>(
      0,
      (s, f) => s + (f['saldoCentavos'] as int),
    );
    final aprobado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revisar cuentas antes de cargar'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${resultado.filas.length} facturas válidas · ${_cop(total)}',
                ),
                Text(
                  '${resultado.incidencias.length} filas omitidas o con incidencias.',
                ),
                const Text(
                  'Los NIT deben existir activos en Compras. Las facturas existentes se omiten; no se actualizan.',
                ),
                const SizedBox(height: 12),
                for (final f in resultado.filas.take(12))
                  Text(
                    '${f['nit']} · ${f['factura']} · ${_cop(f['saldoCentavos'])}',
                  ),
                if (resultado.incidencias.isNotEmpty) ...[
                  const Divider(),
                  for (final i in resultado.incidencias.take(20)) Text(i),
                  if (resultado.incidencias.length > 20)
                    const Text(
                      'Descarga el informe para revisar todas las incidencias.',
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (resultado.incidencias.isNotEmpty)
            TextButton(
              onPressed: () async => FileSaver.instance.saveFile(
                name: 'incidencias_cxp',
                bytes: Uint8List.fromList(
                  _utf8(resultado.incidencias.join('\n')),
                ),
                fileExtension: 'txt',
                mimeType: MimeType.text,
              ),
              child: const Text('Informe'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: resultado.filas.isEmpty
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('Cargar válidas'),
          ),
        ],
      ),
    );
    if (aprobado != true || !mounted) return;
    var creadas = 0;
    var omitidas = 0;
    try {
      for (var i = 0; i < resultado.filas.length; i += 150) {
        if (!mounted) return;
        final res = await widget.onOperate('importarCuentas', {
          'origen': 'excel',
          'filas': resultado.filas.skip(i).take(150).toList(),
        });
        creadas += (res['creadas'] as num).toInt();
        omitidas += (res['omitidas'] as num).toInt();
      }
    } catch (e) {
      throw StateError(
        'Se guardaron $creadas facturas antes del error: $e. Puedes reintentar: no se duplican.',
      );
    } finally {
      if (mounted) await widget.onReload();
    }
    if (mounted) _aviso('$creadas facturas cargadas · $omitidas ya existían.');
  });

  Future<void> _borrador() => _run(() async {
    final f = await _form(
      'Preparar planilla',
      {'Nombre': '', 'Banco de salida': 'Bancolombia'},
      opciones: {
        'Banco de salida': {
          'Bancolombia': 'Bancolombia',
          'Bogotá': 'Bogotá',
          'BBVA': 'BBVA',
        },
      },
      nota:
          '${_seleccion.length} facturas · período $_periodo. Se reservan una sola vez. El borrador aún no se envía a firma ni al banco.',
    );
    if (f == null || !mounted) return;
    await _save('crearBorrador', {
      'nombre': f['Nombre'],
      'banco': f['Banco de salida'],
      'periodo': _periodo,
      'cuentaIds': _seleccion.toList(),
    });
    if (mounted) {
      setState(() {
        _seleccion.clear();
        _seccion = 3;
      });
    }
  });

  Future<void> _descargar(bool proveedor) => _run(() async {
    await FileSaver.instance.saveFile(
      name: proveedor
          ? 'maestro_proveedores_tesoreria'
          : 'plantilla_cuentas_por_pagar',
      bytes: proveedor
          ? plantillaProveedorTesoreria(_filas('proveedores'))
          : plantillaCuentasTesoreria(widget.empresaId, _filas('conceptos')),
      fileExtension: 'xlsx',
      mimeType: MimeType.microsoftExcel,
    );
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final amplia = constraints.maxWidth >= 1000 * scale;
      return Scaffold(
        appBar: AppBar(
          title: const Text(
            'Presupuesto y tesorería',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              onPressed: _busy ? null : () => _run(widget.onReload),
              tooltip: 'Actualizar',
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_working) const LinearProgressIndicator(),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (amplia)
                      SizedBox(
                        width: 230,
                        child: Material(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerLow,
                          child: ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text(
                                  'TESORERÍA',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              for (var i = 0; i < _secciones.length; i++)
                                ListTile(
                                  selected: _seccion == i,
                                  leading: Icon(_iconos[i]),
                                  title: Text(_secciones[i]),
                                  onTap: () => setState(() => _seccion = i),
                                ),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        children: [
                          if (!amplia)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(_seccion),
                                initialValue: _seccion,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Qué quieres hacer',
                                ),
                                items: [
                                  for (var i = 0; i < _secciones.length; i++)
                                    DropdownMenuItem(
                                      value: i,
                                      child: Text(
                                        _secciones[i],
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _seccion = v);
                                },
                              ),
                            ),
                          Expanded(
                            child: ListView(
                              key: ValueKey('tesoreria_seccion_$_seccion'),
                              padding: EdgeInsets.all(amplia ? 24 : 16),
                              children: [
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Chip(
                                      label: const Text('En ejecución'),
                                      avatar: const Icon(
                                        Icons.construction,
                                        size: 18,
                                      ),
                                    ),
                                    Text('Empresa: ${widget.empresaId}'),
                                    Text('Nivel: $_nivel'),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _seccion == 0
                                      ? 'Del presupuesto a la programación del pago'
                                      : _secciones[_seccion],
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (_seccion == 0) ...[
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Presupuesto mensual en pesos COP. Las planillas preparadas son reservas: la ejecución real se incorporará al confirmar el pago bancario.',
                                  ),
                                ],
                                const SizedBox(height: 20),
                                if ([0, 1, 3].contains(_seccion))
                                  _selectorPeriodo(),
                                const SizedBox(height: 12),
                                switch (_seccion) {
                                  0 => _resumen(),
                                  1 => _presupuestos(amplia),
                                  2 => _cuentas(amplia),
                                  3 => _planillas(),
                                  4 => _proveedores(amplia),
                                  _ => _conceptos(),
                                },
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _selectorPeriodo() => Wrap(
    spacing: 12,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        'Período $_periodo',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      OutlinedButton.icon(
        onPressed: _busy
            ? null
            : () => _run(() async {
                final f = await _form('Período de presupuesto', {
                  'AAAA-MM': _periodo,
                });
                if (f == null || !mounted) return;
                if (!RegExp(
                  r'^20\d{2}-(0[1-9]|1[0-2])$',
                ).hasMatch(f['AAAA-MM']!)) {
                  throw const FormatException('Usa AAAA-MM.');
                }
                setState(() => _periodo = f['AAAA-MM']!);
              }),
        icon: const Icon(Icons.calendar_month_outlined),
        label: const Text('Cambiar mes'),
      ),
    ],
  );

  Widget _panel(
    String titulo,
    String texto, {
    List<Widget> acciones = const [],
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(texto),
          if (acciones.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 8, children: acciones),
          ],
        ],
      ),
    ),
  );

  Widget _resumen() {
    final r = resumenTesoreria(
      periodo: _periodo,
      conceptos: _filas('conceptos'),
      presupuesto: _filas('presupuesto'),
      cuentas: _filas('cuentas'),
      borradores: _filas('borradores'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) => Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final item in <String, String>{
                'Entradas previstas': 'entradas',
                'Salidas presupuestadas': 'salidas',
                'Flujo previsto': 'flujo',
                'Reservado en planillas': 'reservado',
              }.entries)
                SizedBox(
                  width: c.maxWidth < 560 ? c.maxWidth : (c.maxWidth - 12) / 2,
                  child: _panel(item.key, _cop(r[item.value])),
                ),
            ],
          ),
        ),
        _panel(
          'Cartera por pagar · todos los vencimientos',
          _cop(r['pendiente']),
          acciones: [
            TextButton(
              onPressed: () => setState(() => _seccion = 2),
              child: const Text('Ver cuentas por pagar'),
            ),
          ],
        ),
        _panel(
          'Ejecución real',
          'Aún sin integración de pagos confirmados. No se muestra un porcentaje de ejecución hasta tener esa fuente; las reservas no se cuentan como pagos.',
        ),
        _panel(
          'Ruta del pago',
          'Proveedor de Compras → cuenta por pagar → selección de facturas → borrador → auditoría y firma → plano bancario → pago confirmado → aviso al proveedor.',
        ),
      ],
    );
  }

  Widget _presupuestos(bool amplia) {
    final conceptos = _filas('conceptos');
    if (conceptos.isEmpty) {
      return _panel(
        'Define los conceptos',
        'Empieza por separar entradas y salidas.',
        acciones: [
          if (_edita)
            FilledButton(
              onPressed: _busy ? null : _concepto,
              child: const Text('Crear concepto'),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Solo Gerencia y Desarrollo pueden crear o ajustar importes. Todo cambio exige motivo y conserva la revisión anterior.',
        ),
        const SizedBox(height: 12),
        if (amplia)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Concepto')),
                DataColumn(label: Text('Tipo')),
                DataColumn(label: Text('Presupuesto COP'), numeric: true),
                DataColumn(label: Text('Acción')),
              ],
              rows: [
                for (final c in conceptos)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          '${c['codigo']} · ${c['nombre']}${c['activo'] == false ? ' · Inactivo' : ''}',
                        ),
                      ),
                      DataCell(Text('${c['tipo']}')),
                      DataCell(Text(_cop(_valorConcepto(c['id'])))),
                      DataCell(
                        _edita && c['activo'] != false
                            ? TextButton(
                                onPressed: _busy ? null : () => _presupuesto(c),
                                child: const Text('Ajustar'),
                              )
                            : const Text('Consulta'),
                      ),
                    ],
                  ),
              ],
            ),
          )
        else
          for (final c in conceptos)
            _panel(
              '${c['codigo']} · ${c['nombre']}',
              '${c['tipo']} · ${_cop(_valorConcepto(c['id']))}${c['activo'] == false ? ' · Inactivo' : ''}',
              acciones: [
                if (_edita && c['activo'] != false)
                  TextButton(
                    onPressed: _busy ? null : () => _presupuesto(c),
                    child: const Text('Ajustar presupuesto'),
                  ),
              ],
            ),
      ],
    );
  }

  Object? _valorConcepto(Object? id) => _filas('presupuesto')
      .where((p) => p['conceptoId'] == id && p['periodo'] == _periodo)
      .map((p) => p['valorCentavos'])
      .firstOrNull;

  Widget _cuentas(bool amplia) {
    final hoy = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final filas =
        _filas('cuentas')
            .where(
              (c) =>
                  '${c['nit']} ${c['factura']} ${c['proveedorNombre']}'
                      .toLowerCase()
                      .contains(_busqueda.toLowerCase()) &&
                  (!_soloVencidas || '${c['vencimiento']}'.compareTo(hoy) < 0),
            )
            .toList()
          ..sort(
            (a, b) => '${a['vencimiento']}'.compareTo('${b['vencimiento']}'),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (_opera)
              FilledButton.icon(
                onPressed: _busy ? null : _manual,
                icon: const Icon(Icons.add),
                label: const Text('Registrar factura'),
              ),
            if (_opera)
              OutlinedButton.icon(
                onPressed: _busy ? null : _importar,
                icon: const Icon(Icons.upload_file),
                label: const Text('Cargar Excel'),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _descargar(false),
              icon: const Icon(Icons.download),
              label: const Text('Plantilla Excel'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Buscar proveedor, NIT o factura',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => _busqueda = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Solo vencidas'),
          value: _soloVencidas,
          onChanged: (v) => setState(() => _soloVencidas = v),
        ),
        if (_opera)
          _panel(
            '${_seleccion.length} facturas seleccionadas',
            _cop(
              _filas('cuentas')
                  .where((c) => _seleccion.contains(c['id']))
                  .fold<int>(
                    0,
                    (s, c) => s + (c['saldoCentavos'] as num).toInt(),
                  ),
            ),
            acciones: [
              FilledButton(
                onPressed: _busy || _seleccion.isEmpty ? null : _borrador,
                child: const Text('Preparar planilla'),
              ),
              TextButton(
                onPressed: () => setState(_seleccion.clear),
                child: const Text('Limpiar selección'),
              ),
            ],
          ),
        if (filas.isEmpty)
          _panel(
            'Sin cuentas por pagar',
            'Registra una factura o importa el Excel de la empresa activa.',
          ),
        if (amplia && filas.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Factura')),
                DataColumn(label: Text('Proveedor')),
                DataColumn(label: Text('Vencimiento')),
                DataColumn(label: Text('Saldo COP'), numeric: true),
                DataColumn(label: Text('Estado')),
              ],
              rows: [
                for (final f in filas)
                  DataRow(
                    selected: _seleccion.contains(f['id']),
                    onSelectChanged: !_opera || f['estado'] != 'pendiente'
                        ? null
                        : (v) => _seleccionar(f, v == true),
                    cells: [
                      DataCell(Text('${f['factura']}')),
                      DataCell(
                        SizedBox(
                          width: 230,
                          child: Text('${f['proveedorNombre']}'),
                        ),
                      ),
                      DataCell(Text('${f['vencimiento']}')),
                      DataCell(Text(_cop(f['saldoCentavos']))),
                      DataCell(Text('${f['estado']}')),
                    ],
                  ),
              ],
            ),
          )
        else
          for (final f in filas)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_opera)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${f['factura']}'),
                        subtitle: Text('${f['proveedorNombre']}'),
                        value: _seleccion.contains(f['id']),
                        onChanged: f['estado'] != 'pendiente'
                            ? null
                            : (v) => _seleccionar(f, v == true),
                      )
                    else
                      Text('${f['factura']} · ${f['proveedorNombre']}'),
                    Text(
                      '${_cop(f['saldoCentavos'])} · Vence ${f['vencimiento']} · ${f['estado']}',
                    ),
                    Text(_nombreConcepto(f['conceptoId'])),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  void _seleccionar(TesoreriaDato f, bool selected) {
    if (selected && _seleccion.length >= 100) {
      _aviso('Prepara hasta 100 facturas por planilla.');
      return;
    }
    setState(() {
      if (selected) {
        _seleccion.add('${f['id']}');
      } else {
        _seleccion.remove(f['id']);
      }
    });
  }

  Widget _planillas() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _panel(
        'Planillas desde el software',
        'Selecciona varias facturas en Cuentas por pagar. La reserva impide incluirlas en otro borrador. El Excel de Planillas sigue disponible en la pantalla anterior.',
      ),
      for (final b in _filas(
        'borradores',
      ).where((b) => b['periodo'] == _periodo))
        _panel(
          '${b['nombre']}',
          '${b['banco']} · ${b['estado']} · ${_cop(b['totalCentavos'])}\n${filasTesoreria(b['lineas']).map((l) => '${l['factura']} · ${l['proveedorNombre']}').join('\n')}',
          acciones: [
            if (_opera && b['estado'] == 'borrador')
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        final aceptar = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Anular borrador'),
                            content: const Text(
                              'Las facturas quedarán disponibles para otra planilla.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Volver'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Anular'),
                              ),
                            ],
                          ),
                        );
                        if (aceptar == true && mounted) {
                          await _save('anularBorrador', {'id': b['id']});
                        }
                      }),
                child: const Text('Anular y liberar facturas'),
              ),
          ],
        ),
      _panel(
        'Firmas',
        'El circuito vigente de Planillas conserva revisión de Auditoría y firma de Gerencia. Pendiente: conectar estos borradores con su PDF y ese circuito de firmas.',
      ),
      _panel(
        'Confirmación por correo',
        'Pendiente: registrar pago confirmado y soporte, preparar el correo para el proveedor y registrar envío. No se envían correos desde este borrador.',
      ),
      _panel(
        'Archivos planos · Bancolombia, Bogotá y BBVA',
        'Pendiente: validar el convenio y formato de cada banco y conectar las facturas firmadas al generador. Elegir un banco en el borrador todavía no genera un archivo bancario.',
      ),
    ],
  );

  Widget _proveedores(bool amplia) {
    final lista = _filas('proveedores');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(
          'Un solo maestro de proveedores',
          'Identidad y contacto vienen de Compras. Banco, tipo y número de cuenta vienen del maestro de beneficiarios de Planillas. Gerencia no recibe ni exporta números de cuenta.',
          acciones: [
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _descargar(true),
              icon: const Icon(Icons.download),
              label: const Text('Descargar maestro'),
            ),
            if (_opera && widget.onBeneficiarios != null)
              OutlinedButton(
                onPressed: widget.onBeneficiarios,
                child: const Text('Datos de pago'),
              ),
          ],
        ),
        if (lista.isEmpty)
          _panel(
            'Sin proveedores',
            'Compras crea y mantiene los proveedores de esta empresa.',
          ),
        if (amplia && lista.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Documento')),
                DataColumn(label: Text('Razón social')),
                DataColumn(label: Text('Correo RUT')),
                DataColumn(label: Text('Correo pagos')),
                DataColumn(label: Text('Estado')),
              ],
              rows: [
                for (final p in lista)
                  DataRow(
                    cells: [
                      DataCell(Text('${p['nit']}')),
                      DataCell(
                        SizedBox(
                          width: 240,
                          child: Text('${p['razonSocial']}'),
                        ),
                      ),
                      DataCell(Text('${p['correoRut'] ?? ''}')),
                      DataCell(Text('${p['correoPagos'] ?? ''}')),
                      DataCell(
                        Text(p['activo'] == false ? 'Inactivo' : 'Activo'),
                      ),
                    ],
                  ),
              ],
            ),
          )
        else
          for (final p in lista)
            _panel(
              '${p['razonSocial']}',
              '${p['nit']} · ${p['correoRut'] ?? ''}\nPagos: ${p['correoPagos'] ?? 'Sin registrar'}',
            ),
      ],
    );
  }

  Widget _conceptos() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_edita)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _busy ? null : _concepto,
            icon: const Icon(Icons.add),
            label: const Text('Nuevo concepto'),
          ),
        ),
      for (final c in _filas('conceptos'))
        _panel(
          '${c['codigo']} · ${c['nombre']}',
          '${c['tipo']} · ${c['activo'] == false ? 'Inactivo' : 'Activo'}',
          acciones: [
            if (_edita)
              TextButton(
                onPressed: _busy ? null : () => _concepto(c),
                child: const Text('Editar concepto'),
              ),
          ],
        ),
    ],
  );
}

// Se usa UTF-8 para que el informe descargado conserve tildes.
List<int> _utf8(String texto) => const Utf8Encoder().convert(texto);
