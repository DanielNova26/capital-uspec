// Módulo de Tesorería: pestañas Maestros (Terceros y Conceptos), Presupuesto,
// Recibos de caja, Cuentas por pagar, Planillas, Firmas y Resumen, con el nombre de la empresa activa como
// título.
//
// Todo dato y permiso viene del servidor (`ppTesoreriaOperar`); las pestañas
// solo cambian su composición entre Web amplia y teléfono.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/guarded_module_page.dart';
import '../pp_archivo_plano.dart' show nombreBanco;
import '../pp_dashboard_screen.dart';
import '../pp_models.dart';
import '../pp_role_access.dart';
import '../pp_service.dart';
import 'tesoreria_conceptos.dart';
import 'tesoreria_cuentas.dart';
import 'tesoreria_bancos.dart';
import 'tesoreria_entradas.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_planillas.dart';
import 'tesoreria_presupuesto.dart';
import 'tesoreria_resumen.dart';
import 'tesoreria_service.dart';
import 'tesoreria_terceros.dart';
import 'tesoreria_widgets.dart';

/// Entrada directa (Admin y enlaces antiguos).
class PpTesoreriaScreen extends StatelessWidget {
  const PpTesoreriaScreen({
    super.key,
    required this.userId,
    required this.empresaId,
    this.abrirConceptos = false,
  });
  final String userId;
  final String empresaId;
  final bool abrirConceptos;

  @override
  Widget build(BuildContext context) => GuardedModulePage(
    userIdentity: userId,
    appId: 'planillaspagodashboard',
    pageTitle: 'Tesorería',
    fallbackEmpresaId: empresaId,
    child: TesoreriaInicio(
      userId: userId,
      empresaId: empresaId,
      abrirConceptos: abrirConceptos,
    ),
  );
}

/// Carga Tesorería. Si la persona no tiene Tesorería habilitada en la
/// empresa, muestra `sinTesoreria` (las firmas de planillas de siempre).
class TesoreriaInicio extends StatefulWidget {
  const TesoreriaInicio({
    super.key,
    required this.userId,
    required this.empresaId,
    this.onOpenIdentity,
    this.sinTesoreria,
    this.abrirConceptos = false,
  });
  final String userId;
  final String empresaId;
  final VoidCallback? onOpenIdentity;
  final WidgetBuilder? sinTesoreria;
  final bool abrirConceptos;

  @override
  State<TesoreriaInicio> createState() => _TesoreriaInicioState();
}

class _TesoreriaInicioState extends State<TesoreriaInicio> {
  late final _service = TesoreriaService(widget.empresaId);
  final _pp = PpService();
  TesoreriaDato? _data;
  Object? _error;
  var _sinAcceso = false;
  final _firmas =
      <String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>{};
  var _estadosFirmas = <String, Object?>{};
  Timer? _actualizarFirmas;
  int _solicitud = 0;

  @override
  void initState() {
    super.initState();
    _recargar();
  }

  Future<void> _recargar() async {
    final solicitud = ++_solicitud;
    try {
      final d = await _service.operar('cargar');
      if (mounted && solicitud == _solicitud) {
        setState(() {
          _data = d;
          _error = null;
        });
        _escucharFirmas();
      }
    } on FirebaseFunctionsException catch (e) {
      if (!mounted || solicitud != _solicitud) return;
      setState(() {
        if (['permission-denied', 'failed-precondition'].contains(e.code)) {
          _sinAcceso = true;
          _data = null;
        }
        _error = e;
      });
      if (_data == null) _escucharFirmas();
      if (_data != null) rethrow;
    } catch (e) {
      if (!mounted || solicitud != _solicitud) return;
      setState(() => _error = e);
      if (_data != null) rethrow;
    }
  }

  void _escucharFirmas() {
    _estadosFirmas = {
      for (final p in filasTesoreria(_data?['borradores']))
        if (estadoPlanilla(p) == 'en_firma' &&
            '${p['firmaPlanillaId'] ?? ''}'.isNotEmpty)
          '${p['firmaPlanillaId']}': p['firmaEstado'],
    };
    for (final id in _firmas.keys.toList()) {
      if (!_estadosFirmas.containsKey(id)) {
        unawaited(_firmas.remove(id)?.cancel());
      }
    }
    for (final id in _estadosFirmas.keys) {
      _firmas.putIfAbsent(
        id,
        () => FirebaseFirestore.instance
            .collection('TBL_PP_PLANILLAS')
            .doc(id)
            .snapshots(includeMetadataChanges: true)
            .listen(
              (snapshot) {
                if (snapshot.metadata.isFromCache ||
                    snapshot.metadata.hasPendingWrites ||
                    !_estadosFirmas.containsKey(id)) {
                  return;
                }
                final firma = snapshot.data();
                final estado =
                    firma != null && firma['empresaId'] == widget.empresaId
                    ? firma['estado']
                    : 'anulada';
                if (estado == _estadosFirmas[id]) return;
                _actualizarFirmas?.cancel();
                _actualizarFirmas = Timer(
                  const Duration(milliseconds: 250),
                  () {
                    unawaited(_recargar().catchError((Object _) {}));
                  },
                );
              },
              onError: (Object _) {
                // El botón Actualizar sigue disponible si se interrumpe la escucha.
              },
            ),
      );
    }
  }

  @override
  void dispose() {
    _actualizarFirmas?.cancel();
    for (final firma in _firmas.values) {
      unawaited(firma.cancel());
    }
    super.dispose();
  }

  /// PDF de firma con el formato consolidado de Planillas. El documento queda
  /// marcado con la planilla de Tesorería para que el servidor lo vincule.
  Future<String> _generarPdf(TesoreriaDato p) async {
    final data = _data!;
    final db = FirebaseFirestore.instance;
    final user = (await db.collection('TBL_USUARIOS').doc(widget.userId).get())
        .data();
    final rol = resolvePpPlanillasRole(user, widget.empresaId);
    if (rol == null || !PpRoles.puedeEjecutar('confirmar_carga', rol)) {
      throw StateError(
        'Tu rol de Planillas no permite generar el PDF para firma.',
      );
    }
    final nombreActor = '${user?['nombres'] ?? user?['nombre'] ?? ''}'.trim();
    final terceros = {
      for (final t in filasTesoreria(p['tercerosFirma'])) '${t['documento']}': t,
    };
    final conceptos = {
      for (final c in filasTesoreria(data['conceptos'])) '${c['id']}': c,
    };
    final lineas = filasTesoreria(p['lineas']);
    final filas = [
      for (var i = 0; i < lineas.length; i++)
        () {
          final l = lineas[i];
          final t = terceros['${l['nit']}'];
          if (t == null) {
            throw StateError('Prepara los datos de pago del tercero antes de generar el PDF.');
          }
          final tipo = kTiposCuentaTercero['${t['tipoCuenta']}'] ?? '';
          return PpExcelFila(
            rowIndex: i,
            excelRowNumber: i + 2,
            nombrePlanilla: '${p['numero']}',
            fecha: '${p['fecha']}',
            valor: ((l['valorCentavos'] as num?) ?? 0) / 100,
            extras: {
              'nit': '${l['nit']}',
              'proveedor': '${l['terceroNombre'] ?? t['razonSocial'] ?? ''}',
              'no_factura_orden_de_compra':
                  '${l['factura'] ?? ''}${l['esAbono'] == true ? ' (ABONO)' : ''}',
              'tipo_de_cuenta': tipo.toUpperCase(),
              'no_cuenta': '${t['numeroCuenta'] ?? ''}',
              // Para el archivo plano: código exacto del banco, tipo de
              // documento y DV del tercero; una transferencia por cuenta.
              'codigo_banco': '${t['bancoCodigo'] ?? ''}',
              'tipo_id': t['tipoDocumento'] == 'NIT' ? '2' : '1',
              'dv': '${t['dv'] ?? ''}',
              'origen': 'tesoreria',
              'banco': '${t['bancoCodigo'] ?? ''}'.isEmpty
                  ? ''
                  : (kBancosTercero['${t['bancoCodigo']}'.padLeft(4, '0')] ??
                        nombreBanco('${t['bancoCodigo']}')),
              'detalle': '${conceptos['${l['conceptoId']}']?['nombre'] ?? ''}',
              'pagador': '${p['banco'] ?? ''}',
            },
          );
        }(),
    ];
    final loteId = await _pp.crearPlanillasConsolidadasDesdeExcel(
      empresaId: widget.empresaId,
      actorId: widget.userId,
      rolPlanillas: rol,
      nombreActor: nombreActor.isEmpty ? null : nombreActor,
      descripcion: 'Tesorería · planilla N.º ${p['numero']}',
      tesoreriaPlanillaId: '${p['id']}',
      planillas: [
        (
          consolidado: '${p['numero']}',
          filas: filas,
          nombrePdf: 'Planilla ${p['numero']} ${p['nombre']}',
        ),
      ],
    );
    final q = await db
        .collection('TBL_PP_PLANILLAS')
        .where('empresaId', isEqualTo: widget.empresaId)
        .where('loteId', isEqualTo: loteId)
        .limit(1)
        .get();
    if (q.docs.isEmpty) {
      throw StateError('El PDF se generó pero no se encontró. Recarga Firmas.');
    }
    return q.docs.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) {
      return TesoreriaWorkspace(
        // Un cambio de nivel rehace las pestañas.
        key: ValueKey('${widget.empresaId}_${data['nivel'] == PpRoles.socio}'),
        empresaId: widget.empresaId,
        data: data,
        onOperate: _service.operar,
        onReload: _recargar,
        onOpenIdentity: widget.onOpenIdentity,
        generarPdfFirma: _generarPdf,
        abrirConceptos: widget.abrirConceptos,
        firmasBuilder: (_) => PpDashboardScreen(
          userId: widget.userId,
          empresaId: widget.empresaId,
          embedded: true,
          onPagoConfirmado: _recargar,
        ),
      );
    }
    if (_sinAcceso && widget.sinTesoreria != null) {
      return widget.sinTesoreria!(context);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Tesorería')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _sinAcceso
                          ? 'Tesorería no está habilitada para ti en esta empresa.'
                          : 'No se pudo abrir Tesorería.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      mensajeErrorTesoreria(_error!),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _recargar();
                      },
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Pestana {
  const _Pestana(this.clave, this.titulo, this.icono);
  final String clave;
  final String titulo;
  final IconData icono;
}

/// Espacio de trabajo con pestañas. Recibe los datos ya cargados para poder
/// probarse sin Firebase.
class TesoreriaWorkspace extends StatefulWidget {
  const TesoreriaWorkspace({
    super.key,
    required this.empresaId,
    required this.data,
    required this.onOperate,
    required this.onReload,
    this.onOpenIdentity,
    this.generarPdfFirma,
    this.firmasBuilder,
    this.abrirConceptos = false,
  });

  final String empresaId;
  final TesoreriaDato data;
  final OperarTesoreria onOperate;
  final Future<void> Function() onReload;
  final VoidCallback? onOpenIdentity;
  final Future<String> Function(TesoreriaDato planilla)? generarPdfFirma;
  final WidgetBuilder? firmasBuilder;
  final bool abrirConceptos;

  @override
  State<TesoreriaWorkspace> createState() => _TesoreriaWorkspaceState();
}

class _TesoreriaWorkspaceState extends State<TesoreriaWorkspace>
    with SingleTickerProviderStateMixin {
  late final _esSocio = widget.data['nivel'] == PpRoles.socio;
  late final List<_Pestana> _pestanas = [
    if (!_esSocio) ...[
      const _Pestana('maestros', 'Maestros', Icons.folder_shared_outlined),
      const _Pestana(
        'presupuesto',
        'Presupuesto',
        Icons.account_balance_wallet_outlined,
      ),
      const _Pestana('entradas', 'Recibos de caja', Icons.add_card_outlined),
      const _Pestana('cuentas', 'Cuentas por pagar', Icons.receipt_long_outlined),
      const _Pestana('planillas', 'Planillas', Icons.playlist_add_check),
      if (widget.firmasBuilder != null)
        const _Pestana('firmas', 'Firmas', Icons.draw_outlined),
    ],
    const _Pestana('resumen', 'Resumen', Icons.insights_outlined),
  ];
  late final TabController _tabs = TabController(
    length: _pestanas.length,
    vsync: this,
    initialIndex: _pestanas.indexWhere(
      (p) => p.clave == (widget.abrirConceptos && !_esSocio ? 'maestros' : 'resumen'),
    ),
  )..addListener(_alCambiarPestana);
  late var _maestro = widget.abrirConceptos ? 'conceptos' : 'terceros';
  var _recargando = false;

  /// Pestañas visitadas: "atrás" del navegador o de Android vuelve por ellas
  /// antes de salir al inicio.
  final _visitadas = <int>[];
  var _actual = 0;

  @override
  void initState() {
    super.initState();
    _actual = _tabs.index;
  }

  void _alCambiarPestana() {
    if (_tabs.index == _actual) return;
    setState(() {
      _visitadas
        ..remove(_tabs.index)
        ..add(_actual);
      _actual = _tabs.index;
    });
  }

  void _volver() {
    final anterior = _visitadas.removeLast();
    setState(() => _actual = anterior);
    _tabs.animateTo(anterior);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _irA(String clave) {
    final maestro = clave == 'terceros' || clave == 'conceptos';
    if (maestro) setState(() => _maestro = clave);
    final i = _pestanas.indexWhere(
      (p) => p.clave == (maestro ? 'maestros' : clave),
    );
    if (i >= 0) _tabs.animateTo(i);
  }

  Future<void> _recargar() async {
    setState(() => _recargando = true);
    try {
      await widget.onReload();
    } finally {
      if (mounted) setState(() => _recargando = false);
    }
  }

  Future<TesoreriaDato> _operar(
    String accion, [
    TesoreriaDato datos = const {},
  ]) => widget.onOperate(accion, datos);

  @override
  Widget build(BuildContext context) {
    final ctx = TesoreriaCtx(
      empresaId: widget.empresaId,
      data: widget.data,
      operar: _operar,
      recargar: _recargar,
      generarPdfFirma: widget.data['puedeOperar'] == true
          ? widget.generarPdfFirma
          : null,
    );
    Widget pestana(_Pestana p) => _MantenerVivo(
      child: switch (p.clave) {
        'maestros' => _Maestros(
          ctx: ctx,
          actual: _maestro,
          onChanged: (m) => setState(() => _maestro = m),
        ),
        'presupuesto' => PresupuestoTab(ctx: ctx),
        'entradas' => EntradasTab(ctx: ctx),
        'cuentas' => CuentasTab(
          ctx: ctx,
          onIrPlanillas: () => _irA('planillas'),
        ),
        'planillas' => PlanillasTab(
          ctx: ctx,
          onVerFirmas: () => _irA('firmas'),
        ),
        'firmas' => widget.firmasBuilder!(context),
        _ => ResumenTab(ctx: ctx, irA: _irA),
      },
    );
    final escala = MediaQuery.textScalerOf(context);
    final altoTitulo = escala.scale(17) * 1.25 + escala.scale(12) * 1.4 + 16;
    // En iPhone el gesto lateral cierra el módulo: bloquearlo lo dejaría sin
    // salida natural. La flecha de arriba siempre sale del módulo.
    final gestoIos =
        !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS;
    final contenido = Theme(
      data: temaTesoreria(Theme.of(context)),
      child: Scaffold(
        appBar: AppBar(
          leading: ModalRoute.of(context)?.canPop == true
              ? BackButton(onPressed: () => Navigator.of(context).pop())
              : null,
          toolbarHeight: altoTitulo > kToolbarHeight
              ? altoTitulo
              : kToolbarHeight,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                ctx.empresaNombre.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              Text(
                'Tesorería',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          actions: [
            if (widget.onOpenIdentity != null && !_esSocio)
              IconButton(
                tooltip: 'Mi identidad digital',
                onPressed: widget.onOpenIdentity,
                icon: const Icon(Icons.draw_outlined),
              ),
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _recargando
                  ? null
                  : () => _recargar().catchError((Object e) {
                      if (context.mounted) {
                        avisoTesoreria(
                          context,
                          mensajeErrorTesoreria(e),
                          error: true,
                        );
                      }
                    }),
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight((_esSocio ? 0 : kTextTabBarHeight) + 4),
            child: Column(
              children: [
                if (!_esSocio) TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (final p in _pestanas)
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(p.icono, size: 18),
                            const SizedBox(width: 6),
                            Text(p.titulo),
                          ],
                        ),
                      ),
                  ],
                ),
                SizedBox(
                  height: 4,
                  child: _recargando ? const LinearProgressIndicator() : null,
                ),
              ],
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: TabBarView(
            controller: _tabs,
            // Las tablas se desplazan de lado: deslizar no cambia de pestaña.
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final p in _pestanas) pestana(p)],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: _visitadas.isEmpty || gestoIos,
      onPopInvokedWithResult: (salio, _) {
        if (!salio && _visitadas.isNotEmpty) _volver();
      },
      child: contenido,
    );
  }
}

/// Terceros y Conceptos bajo una sola pestaña; cada uno conserva sus filtros.
class _Maestros extends StatelessWidget {
  const _Maestros({
    required this.ctx,
    required this.actual,
    required this.onChanged,
  });
  final TesoreriaCtx ctx;
  final String actual;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (clave, titulo, icono) in const [
              ('terceros', 'Terceros', Icons.people_alt_outlined),
              ('conceptos', 'Conceptos', Icons.category_outlined),
              ('bancos', 'Bancos', Icons.account_balance_outlined),
            ])
              ChoiceChip(
                key: ValueKey('maestro_$clave'),
                selected: actual == clave,
                showCheckmark: false,
                avatar: Icon(icono, size: 18),
                label: Text(titulo),
                onSelected: (_) => onChanged(clave),
              ),
          ],
        ),
      ),
      Expanded(
        child: IndexedStack(
          sizing: StackFit.expand,
          index: actual == 'terceros' ? 0 : actual == 'conceptos' ? 1 : 2,
          children: [TercerosTab(ctx: ctx), ConceptosTab(ctx: ctx), BancosTesoreriaTab(ctx: ctx)],
        ),
      ),
    ],
  );
}

class _MantenerVivo extends StatefulWidget {
  const _MantenerVivo({required this.child});
  final Widget child;

  @override
  State<_MantenerVivo> createState() => _MantenerVivoState();
}

class _MantenerVivoState extends State<_MantenerVivo>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
