// lib/gestion_documental/planillas/pp_dashboard_screen.dart
//
// Dashboard principal del subflujo Planillas de Pago.
// Bandejas de planillas en trámite y firmadas.
// Accede desde GdDashboardScreen → botón "Planillas de Pago".

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../gestion_documental/widgets/gd_ui_widgets.dart';
import '../../widgets/internal_module_layout.dart';
import 'pp_generar_desde_excel_screen.dart';
import 'pp_beneficiarios_screen.dart';
import 'pp_models.dart';
import 'pp_role_access.dart';
import 'pp_subir_pdf_screen.dart';
import 'pp_planilla_detail_screen.dart';
import 'pp_service.dart';
import 'tesoreria/tesoreria_screen.dart';
import '../../utils/user_company.dart';
import '../../core/busqueda_con_retardo.dart';

enum _AccionFechaFirma { desde, hasta, limpiar }

class PpDashboardScreen extends StatefulWidget {
  final String userId;
  final String empresaId;
  final VoidCallback? onOpenIdentity;
  final FirebaseFirestore? firestore;
  final PpService? service;
  final Future<void> Function()? onPagoConfirmado;

  /// Dentro de la pestaña Firmas de Tesorería: sin volver ni título propio.
  final bool embedded;

  const PpDashboardScreen({
    super.key,
    required this.userId,
    required this.empresaId,
    this.onOpenIdentity,
    this.firestore,
    this.service,
    this.onPagoConfirmado,
    this.embedded = false,
  });

  @override
  State<PpDashboardScreen> createState() => _PpDashboardScreenState();
}

class _PpDashboardScreenState extends State<PpDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final _db = widget.firestore ?? FirebaseFirestore.instance;
  late final _service = widget.service ?? PpService(db: _db);
  late TabController _tabCtrl;
  late Future<void> _cleanupFuture;
  bool _soloPorAtender = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  DateTime? _firmaDesde;
  DateTime? _firmaHasta;
  bool _selectionMode = false;
  bool _deletingSelection = false;
  bool _enviandoSeleccion = false;
  final Set<String> _selectedPlanillaIds = <String>{};
  // Última lista de la bandeja, para enviar a Auditoría lo seleccionado.
  Map<String, PpPlanilla> _ultimasPlanillas = const {};

  // Reutilizar las suscripciones al buscar o filtrar en cada bandeja.
  Stream<List<PpPlanilla>>? _planillasStream;
  Stream<List<PpPlanilla>>? _firmadasStream;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _usuarioStream;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _tesoreriaConfigStream;

  Widget _tesoreriaEntry(String rol, Map<String, dynamic>? user) {
    Widget entrada() => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PpTesoreriaScreen(
              userId: widget.userId,
              empresaId: widget.empresaId,
            ),
          ),
        ),
        icon: const Icon(Icons.account_balance_wallet_outlined),
        label: const Text('Presupuesto y tesorería · En ejecución'),
      ),
    );
    if (rol == PpRoles.desarrollador) {
      return entrada();
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _tesoreriaConfigStream ??= _db
          .collection('TBL_PP_TESORERIA_CONFIG')
          .doc(widget.empresaId)
          .snapshots(),
      builder: (context, snap) =>
          (snap.data?.data()?['operacionHabilitada'] == true ||
              (user != null &&
                  userHasApp(
                    user,
                    'gerenciadashboard',
                    empresaId: widget.empresaId,
                  ) &&
                  (getUserCompanyDetail(
                            user,
                            widget.empresaId,
                          )?['rolGerenciaId'] ??
                          '')
                      .toString()
                      .isNotEmpty &&
                  getUserCompanyDetail(
                        user,
                        widget.empresaId,
                      )?['rolGerenciaId'] ==
                      snap.data?.data()?['gerenciaRolId']))
          ? entrada()
          : const SizedBox.shrink(),
    );
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> _streamUsuario() {
    return _usuarioStream ??= _db
        .collection('TBL_USUARIOS')
        .doc(widget.userId)
        .snapshots();
  }

  Stream<List<PpPlanilla>> _streamPlanillas() =>
      _planillasStream ??= _service.streamPlanillasPorEmpresa(widget.empresaId);

  Stream<List<PpPlanilla>> _streamFirmadas() {
    return _firmadasStream ??= _service.streamPlanillasPorEmpresa(
      widget.empresaId,
      estado: PpEstado.firmada,
    );
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(() {
      if (!mounted) return;
      if (_tabCtrl.index == 2 && _selectionMode) {
        setState(() {
          _selectionMode = false;
          _selectedPlanillaIds.clear();
        });
        return;
      }
      setState(() {});
    });
    _cleanupFuture = _cleanupForCurrentUser();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String? _resolveRolPlanillas(Map<String, dynamic>? userData) {
    if (!ppCanAccess(userData, widget.empresaId)) return null;
    final rol = resolvePpPlanillasRole(userData, widget.empresaId);
    // Socio solo entra al Resumen de Tesorería, nunca a las planillas.
    return rol == PpRoles.socio ? null : rol;
  }

  Future<void> _cleanupForCurrentUser() async {
    final user = await _db.collection('TBL_USUARIOS').doc(widget.userId).get();
    if (_resolveRolPlanillas(user.data()) == null) return;
    await _service.limpiarCamposFirmaBinaria(empresaId: widget.empresaId);
  }

  String? _resolveNombreActor(Map<String, dynamic>? data) {
    if (data == null) return null;
    final n = (data['nombres'] ?? data['nombre'] ?? data['primerNombre'] ?? '')
        .toString()
        .trim();
    return n.isNotEmpty ? n : null;
  }

  void _openBeneficiarios() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PpBeneficiariosScreen(
          empresaId: widget.empresaId,
          userId: widget.userId,
        ),
      ),
    );
  }

  void _openSubirPdf(String rolPlanillas, String? nombreActor) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PpSubirPdfScreen(
          userId: widget.userId,
          empresaId: widget.empresaId,
          rolPlanillas: rolPlanillas,
          nombreActor: nombreActor,
          onSubido: (n) {
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '$n planilla${n == 1 ? '' : 's'} en revisión de Auditoría.',
                  style: const TextStyle(fontFamily: kArial),
                ),
                backgroundColor: const Color(0xFF10B981),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openPlanilla(
    PpPlanilla planilla,
    String rolPlanillas,
    String? nombreActor,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PpPlanillaDetailScreen(
          planillaId: planilla.planillaId,
          avisosTesoreria: widget.embedded,
          onPagoConfirmado: widget.onPagoConfirmado,
          userId: widget.userId,
          empresaId: widget.empresaId,
          rolPlanillas: rolPlanillas,
          nombreActor: nombreActor,
        ),
      ),
    );
  }

  Widget? _buildBackButton(BuildContext context) {
    if (widget.embedded || !Navigator.of(context).canPop()) return null;
    final esIos = Theme.of(context).platform == TargetPlatform.iOS;
    return Center(
      child: SizedBox.square(
        dimension: 44,
        child: IconButton(
          tooltip: 'Volver',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(
            esIos ? Icons.arrow_back_ios_new_rounded : Icons.arrow_back_rounded,
            size: 20,
          ),
          style: IconButton.styleFrom(
            foregroundColor: GdPalette.primary,
            backgroundColor: GdPalette.background,
            padding: EdgeInsets.zero,
            side: const BorderSide(color: GdPalette.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final escala = MediaQuery.textScalerOf(context).scale(12) / 12;
    final isWeb = ancho >= 900 && ancho >= 900 * escala;

    return FutureBuilder<void>(
      future: _cleanupFuture,
      builder: (context, cleanupSnap) {
        if (cleanupSnap.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              leadingWidth: 64,
              leading: _buildBackButton(context),
              title: const Text('Tesorería'),
            ),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _streamUsuario(),
          builder: (context, userSnap) {
            final cargandoRol =
                userSnap.connectionState == ConnectionState.waiting &&
                !userSnap.hasData;
            final rolPlanillas = _resolveRolPlanillas(userSnap.data?.data());
            final nombreActor = _resolveNombreActor(userSnap.data?.data());
            final inPlanillasTab = _tabCtrl.index == 0;
            final inFirmadasTab = _tabCtrl.index == 1;
            final canUpload = PpRoles.puedeEjecutar(
              'confirmar_carga',
              rolPlanillas,
            );
            final canDelete = PpRoles.puedeEjecutar(
              'eliminar_planilla',
              rolPlanillas,
            );
            final canManageBeneficiarios =
                !widget.embedded &&
                PpRoles.puedeEjecutar('gestionar_beneficiarios', rolPlanillas);
            final canEnviar = PpRoles.puedeEjecutar(
              'enviar_auditoria',
              rolPlanillas,
            );
            final canSelect =
                (canDelete && (inPlanillasTab || inFirmadasTab)) ||
                (canEnviar && inPlanillasTab);

            return Scaffold(
              backgroundColor: GdPalette.background,
              appBar: AppBar(
                automaticallyImplyLeading: false,
                leadingWidth: 64,
                leading: _buildBackButton(context),
                backgroundColor: GdPalette.surface,
                foregroundColor: GdPalette.primary,
                elevation: 0,
                title: Text(
                  widget.embedded ? 'Firmas de planillas' : 'TESORERÍA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: kArial,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                actions: [
                  if (!widget.embedded && widget.onOpenIdentity != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: isWeb
                          ? OutlinedButton.icon(
                              onPressed: widget.onOpenIdentity,
                              icon: const Icon(Icons.draw_outlined, size: 18),
                              label: const Text(
                                'MI IDENTIDAD DIGITAL',
                                style: TextStyle(
                                  fontFamily: kArial,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            )
                          : IconButton(
                              onPressed: widget.onOpenIdentity,
                              tooltip: 'Mi identidad digital',
                              icon: const Icon(Icons.draw_outlined),
                            ),
                    ),
                  if (isWeb && rolPlanillas != null)
                    Container(
                      margin: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 8,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: GdPalette.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        PpRoles.etiqueta(rolPlanillas),
                        style: const TextStyle(
                          fontFamily: kArial,
                          fontSize: 11,
                          color: GdPalette.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  // El maestro de beneficiarios. Antes iba detrás de
                  // `eliminar_planilla`, que excluye a Tesorería: la persona
                  // que más lo necesita no veía el botón.
                  if (isWeb && canManageBeneficiarios)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: OutlinedButton.icon(
                        onPressed: _openBeneficiarios,
                        icon: const Icon(
                          Icons.account_balance_outlined,
                          size: 18,
                        ),
                        label: const Text(
                          'BENEFICIARIOS',
                          style: TextStyle(
                            fontFamily: kArial,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: GdPalette.primary,
                          side: const BorderSide(color: GdPalette.border),
                        ),
                      ),
                    )
                  else if (canManageBeneficiarios)
                    IconButton(
                      onPressed: _openBeneficiarios,
                      tooltip: 'Beneficiarios',
                      icon: const Icon(Icons.account_balance_outlined),
                    ),
                  if (canSelect && isWeb && inPlanillasTab)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: OutlinedButton.icon(
                        onPressed: _deletingSelection
                            ? null
                            : _toggleSelectionMode,
                        icon: Icon(
                          _selectionMode
                              ? Icons.close
                              : Icons.checklist_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _selectionMode ? 'CANCELAR' : 'SELECCIONAR',
                          style: const TextStyle(
                            fontFamily: kArial,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _selectionMode
                              ? Colors.redAccent
                              : GdPalette.primary,
                          side: BorderSide(
                            color: _selectionMode
                                ? Colors.redAccent.withValues(alpha: 0.35)
                                : GdPalette.border,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    )
                  else if (canSelect)
                    IconButton(
                      icon: Icon(
                        _selectionMode ? Icons.close : Icons.checklist_rounded,
                      ),
                      onPressed: _deletingSelection
                          ? null
                          : _toggleSelectionMode,
                      tooltip: _selectionMode
                          ? 'Cancelar selección'
                          : 'Seleccionar planillas',
                    ),
                  if (canDelete &&
                      isWeb &&
                      (inPlanillasTab || inFirmadasTab) &&
                      _selectionMode &&
                      _selectedPlanillaIds.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ElevatedButton.icon(
                        onPressed: _deletingSelection || rolPlanillas == null
                            ? null
                            : () => _confirmDeleteSelected(rolPlanillas),
                        icon: _deletingSelection
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.delete_forever,
                                size: 18,
                                color: Colors.white,
                              ),
                        label: Text(
                          'ELIMINAR (${_selectedPlanillaIds.length})',
                          style: const TextStyle(
                            fontFamily: kArial,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                  if (isWeb && canUpload)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            _openSubirPdf(rolPlanillas!, nombreActor),
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 18,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'SUBIR PDFs',
                          style: TextStyle(
                            fontFamily: kArial,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: GdPalette.accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                ],
                bottom: TabBar(
                  controller: _tabCtrl,
                  isScrollable: widget.embedded,
                  tabAlignment: widget.embedded ? TabAlignment.start : null,
                  labelStyle: const TextStyle(
                    fontFamily: kArial,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontFamily: kArial,
                    fontSize: 12,
                  ),
                  indicatorColor: GdPalette.accent,
                  labelColor: GdPalette.accent,
                  unselectedLabelColor: GdPalette.muted,
                  tabs: widget.embedded
                      ? const [
                          Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.receipt_long_outlined, size: 18),
                                SizedBox(width: 6),
                                Text('Planillas'),
                              ],
                            ),
                          ),
                          Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.verified_outlined, size: 18),
                                SizedBox(width: 6),
                                Text('Firmadas'),
                              ],
                            ),
                          ),
                          Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_fix_high_outlined, size: 18),
                                SizedBox(width: 6),
                                Text('Desde Excel'),
                              ],
                            ),
                          ),
                        ]
                      : const [
                          Tab(
                            text: 'PLANILLAS',
                            icon: Icon(Icons.receipt_long_outlined, size: 18),
                          ),
                          Tab(
                            text: 'FIRMADAS',
                            icon: Icon(Icons.verified_outlined, size: 18),
                          ),
                          Tab(
                            text: 'DESDE EXCEL',
                            icon: Icon(Icons.auto_fix_high_outlined, size: 18),
                          ),
                        ],
                ),
              ),
              body: cargandoRol
                  ? const Center(child: CircularProgressIndicator())
                  : rolPlanillas == null
                  ? _buildSinRol()
                  : Column(
                      children: [
                        if (!widget.embedded)
                          _tesoreriaEntry(rolPlanillas, userSnap.data?.data()),
                        if (inPlanillasTab || inFirmadasTab)
                          _buildControlesBandeja(inFirmadasTab),
                        if (_selectionMode && canSelect)
                          _buildSelectionBanner(
                            rolPlanillas: rolPlanillas,
                            nombreActor: nombreActor,
                            canDelete: canDelete,
                            canEnviar: canEnviar && inPlanillasTab,
                          ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabCtrl,
                            children: [
                              _buildPlanillasList(rolPlanillas, nombreActor),
                              _buildFirmadasList(rolPlanillas, nombreActor),
                              _buildDesdeExcelTab(rolPlanillas, nombreActor),
                            ],
                          ),
                        ),
                      ],
                    ),
              floatingActionButton: !isWeb
                  ? (_selectionMode && canSelect && canEnviar && inPlanillasTab
                        // Las acciones van en la franja de selección.
                        ? null
                        : _selectionMode && canSelect && canDelete
                        ? FloatingActionButton.extended(
                            onPressed:
                                _selectedPlanillaIds.isEmpty ||
                                    _deletingSelection ||
                                    rolPlanillas == null
                                ? null
                                : () => _confirmDeleteSelected(rolPlanillas),
                            backgroundColor: Colors.redAccent,
                            icon: _deletingSelection
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.delete_forever),
                            label: Text(
                              _selectedPlanillaIds.isEmpty
                                  ? 'Selecciona planillas'
                                  : 'Eliminar (${_selectedPlanillaIds.length})',
                              style: const TextStyle(
                                fontFamily: kArial,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )
                        : (canUpload
                              ? FloatingActionButton.extended(
                                  onPressed: () =>
                                      _openSubirPdf(rolPlanillas!, nombreActor),
                                  backgroundColor: GdPalette.accent,
                                  icon: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                  ),
                                  label: const Text(
                                    'Subir PDFs',
                                    style: TextStyle(
                                      fontFamily: kArial,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                )
                              : null))
                  : null,
            );
          },
        );
      },
    );
  }

  Widget _buildSinRol() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ModuleCard(
        color: GdPalette.accent.withValues(alpha: 0.04),
        padding: const EdgeInsets.all(24),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 40, color: GdPalette.muted),
            SizedBox(height: 16),
            Text(
              'Sin acceso a Tesorería',
              style: TextStyle(
                fontFamily: kArial,
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: GdPalette.primary,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Tu cuenta no tiene un rol asignado en Planillas de Pago para esta empresa. '
              'Solicita al administrador que configure tu rol (tesorería, auditoría, gerencia o admin_doc).',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kArial,
                fontSize: 13,
                color: GdPalette.muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildControlesBandeja(bool firmadas) {
    final filtro = firmadas
        ? _buildFiltroFechaFirma()
        : FilterChip(
            label: const Text('Por atender'),
            selected: _soloPorAtender,
            onSelected: (activo) => setState(() => _soloPorAtender = activo),
          );
    final buscar = _buildSearchBar();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth >= 620
            ? Row(
                children: [
                  Expanded(child: buscar),
                  const SizedBox(width: 12),
                  filtro,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [buscar, const SizedBox(height: 4), filtro],
              ),
      ),
    );
  }

  Widget _buildSearchBar() => TextField(
    controller: _searchCtrl,
    style: const TextStyle(fontFamily: kArial, fontSize: 13),
    decoration: InputDecoration(
      hintText: 'Buscar planilla',
      hintStyle: const TextStyle(
        fontFamily: kArial,
        fontSize: 12,
        color: GdPalette.muted,
      ),
      prefixIcon: const Icon(Icons.search, size: 18, color: GdPalette.muted),
      suffixIcon: _searchQuery.isNotEmpty
          ? IconButton(
              icon: const Icon(Icons.clear, size: 16, color: GdPalette.muted),
              onPressed: () => setState(() {
                _searchCtrl.clear();
                _searchQuery = '';
              }),
            )
          : null,
      filled: true,
      fillColor: GdPalette.surface,
      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GdPalette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GdPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GdPalette.accent, width: 1.5),
      ),
    ),
    onChanged: debounceBusqueda(
      this,
      (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
    ),
  );

  Widget _buildFiltroFechaFirma() {
    final formato = DateFormat('dd/MM/yyyy');
    return PopupMenuButton<_AccionFechaFirma>(
      tooltip: 'Filtrar por fecha de firma',
      onSelected: (accion) {
        switch (accion) {
          case _AccionFechaFirma.desde:
            _pickFirmaDate(desde: true);
          case _AccionFechaFirma.hasta:
            _pickFirmaDate(desde: false);
          case _AccionFechaFirma.limpiar:
            setState(() {
              _firmaDesde = null;
              _firmaHasta = null;
            });
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _AccionFechaFirma.desde,
          child: Text(
            _firmaDesde == null
                ? 'Desde'
                : 'Desde ${formato.format(_firmaDesde!)}',
          ),
        ),
        PopupMenuItem(
          value: _AccionFechaFirma.hasta,
          child: Text(
            _firmaHasta == null
                ? 'Hasta'
                : 'Hasta ${formato.format(_firmaHasta!)}',
          ),
        ),
        if (_firmaDesde != null || _firmaHasta != null)
          const PopupMenuItem(
            value: _AccionFechaFirma.limpiar,
            child: Text('Limpiar fechas'),
          ),
      ],
      child: Chip(
        avatar: const Icon(Icons.date_range_outlined, size: 18),
        label: Text(
          _firmaDesde == null && _firmaHasta == null
              ? 'Fechas de firma'
              : 'Fechas de firma activas',
        ),
      ),
    );
  }

  Widget _buildSelectionBanner({
    required String rolPlanillas,
    required String? nombreActor,
    required bool canDelete,
    required bool canEnviar,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: ModuleCard(
      color: GdPalette.accent.withValues(alpha: 0.05),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.checklist_rounded,
                color: GdPalette.accent,
                size: 20,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  _selectedPlanillaIds.isEmpty
                      ? (canEnviar
                            ? 'Selecciona las planillas para enviarlas a Auditoría.'
                            : 'Selecciona una o varias planillas para eliminarlas del módulo.')
                      : '${_selectedPlanillaIds.length} planilla(s) seleccionada(s).',
                  style: const TextStyle(
                    fontFamily: kArial,
                    fontSize: 13,
                    color: GdPalette.primary,
                  ),
                ),
              ),
            ],
          ),
          if (canEnviar)
            FilledButton.icon(
              onPressed: _selectedPlanillaIds.isEmpty || _enviandoSeleccion
                  ? null
                  : () => _enviarSeleccionAuditoria(rolPlanillas, nombreActor),
              icon: _enviandoSeleccion
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined, size: 18),
              label: Text(
                'Enviar a Auditoría (${_selectedPlanillaIds.length})',
              ),
            ),
          if (canDelete && canEnviar)
            OutlinedButton.icon(
              onPressed: _selectedPlanillaIds.isEmpty || _deletingSelection
                  ? null
                  : () => _confirmDeleteSelected(rolPlanillas),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
              ),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text('Eliminar (${_selectedPlanillaIds.length})'),
            ),
        ],
      ),
    ),
  );

  /// Envía a Auditoría las seleccionadas que están por validar u observadas.
  Future<void> _enviarSeleccionAuditoria(
    String rolPlanillas,
    String? nombreActor,
  ) async {
    final seleccion = _selectedPlanillaIds
        .map((id) => _ultimasPlanillas[id])
        .whereType<PpPlanilla>()
        .toList();
    final enviables = seleccion
        .where(
          (p) =>
              p.estado == PpEstado.pendiente_validacion ||
              p.estado == PpEstado.observada,
        )
        .toList();
    final omitidas = _selectedPlanillaIds.length - enviables.length;
    if (enviables.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Ninguna planilla seleccionada está por validar u observada.',
          ),
        ),
      );
      return;
    }
    setState(() => _enviandoSeleccion = true);
    var enviadas = 0;
    String? error;
    for (final p in enviables) {
      try {
        if (p.estado == PpEstado.observada) {
          await _service.reenviar(
            planillaId: p.planillaId,
            empresaId: widget.empresaId,
            loteId: p.loteId,
            actorId: widget.userId,
            rolPlanillas: rolPlanillas,
            nombreActor: nombreActor,
          );
        } else {
          await _service.enviarAuditoria(
            planillaId: p.planillaId,
            empresaId: widget.empresaId,
            loteId: p.loteId,
            actorId: widget.userId,
            rolPlanillas: rolPlanillas,
            nombreActor: nombreActor,
          );
        }
        enviadas++;
      } catch (e) {
        error ??= '$e';
      }
    }
    if (!mounted) return;
    setState(() {
      _enviandoSeleccion = false;
      _selectionMode = false;
      _selectedPlanillaIds.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$enviadas planilla(s) enviada(s) a Auditoría'
          '${omitidas > 0 ? ' · $omitidas omitida(s) por su estado' : ''}'
          '${error != null ? ' · error: $error' : ''}.',
        ),
      ),
    );
  }

  Widget _buildDesdeExcelTab(String rolPlanillas, String? nombreActor) {
    if (!PpRoles.puedeEjecutar('confirmar_carga', rolPlanillas)) {
      return const Center(
        child: Text(
          'No tienes permiso para generar planillas.',
          style: TextStyle(fontFamily: kArial, color: GdPalette.muted),
        ),
      );
    }
    return PpGenerarDesdeExcelScreen(
      userId: widget.userId,
      empresaId: widget.empresaId,
      rolPlanillas: rolPlanillas,
      nombreActor: nombreActor,
      onLoteCreado: (loteId) {
        // Volver a pestaña PLANILLAS para ver las planillas generadas
        _tabCtrl.animateTo(0);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Planillas generadas y enviadas a Auditoría.',
              style: const TextStyle(fontFamily: kArial),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlanillasList(String rolPlanillas, String? nombreActor) {
    return StreamBuilder<List<PpPlanilla>>(
      stream: _streamPlanillas(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Error al cargar planillas.\n${snap.error}',
                style: const TextStyle(fontFamily: kArial, color: Colors.red),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        _ultimasPlanillas = {for (final p in snap.data!) p.planillaId: p};
        final planillas = snap.data!
            .where((p) => p.estado != PpEstado.firmada)
            .where(
              (p) =>
                  !_soloPorAtender ||
                  _esPendienteParaRol(p.estado, rolPlanillas),
            )
            .where(_matchesSearchPlanilla)
            .toList();
        if (planillas.isEmpty) {
          return Center(
            child: Text(
              _searchQuery.isNotEmpty
                  ? 'Sin resultados para "$_searchQuery".'
                  : _soloPorAtender
                  ? 'No tienes planillas por atender.'
                  : 'No hay planillas.',
              style: const TextStyle(
                fontFamily: kArial,
                color: GdPalette.muted,
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: planillas.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) =>
              _buildPlanillaCard(planillas[i], rolPlanillas, nombreActor),
        );
      },
    );
  }

  Widget _buildFirmadasList(String rolPlanillas, String? nombreActor) {
    return StreamBuilder<List<PpPlanilla>>(
      stream: _streamFirmadas(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Error al cargar firmadas.\n${snap.error}',
                style: const TextStyle(fontFamily: kArial, color: Colors.red),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final planillas =
            snap.data!
                .where(_matchesSearchPlanilla)
                .where(_matchesFirmaDate)
                .toList()
              ..sort((a, b) {
                final aDate = a.firmadoEn?.toDate();
                final bDate = b.firmadoEn?.toDate();
                if (aDate == null && bDate == null) return 0;
                if (aDate == null) return 1;
                if (bDate == null) return -1;
                return bDate.compareTo(aDate);
              });

        if (planillas.isEmpty) {
          return Center(
            child: Text(
              _firmaDesde != null ||
                      _firmaHasta != null ||
                      _searchQuery.isNotEmpty
                  ? 'No hay planillas firmadas con ese filtro.'
                  : 'No hay planillas firmadas todavía.',
              style: const TextStyle(
                fontFamily: kArial,
                color: GdPalette.muted,
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: planillas.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) =>
              _buildPlanillaCard(planillas[i], rolPlanillas, nombreActor),
        );
      },
    );
  }

  Widget _buildPlanillaCard(
    PpPlanilla planilla,
    String rolPlanillas,
    String? nombreActor,
  ) {
    final colors = _estadoColors(planilla.estado);
    final pendiente = _esPendienteParaRol(planilla.estado, rolPlanillas);
    final selected = _selectedPlanillaIds.contains(planilla.planillaId);
    final empresaNombre = (planilla.empresaNombre ?? '').trim();
    final firmaDate = planilla.firmadoEn?.toDate();
    final metaLine = <String>[
      if (empresaNombre.isNotEmpty) empresaNombre,
      if (firmaDate != null)
        'Firmada ${DateFormat('dd/MM/yyyy').format(firmaDate.toLocal())}',
    ].join(' • ');

    return ModuleCard(
      color: selected ? GdPalette.accent.withValues(alpha: 0.06) : null,
      child: InkWell(
        onTap: () {
          if (_selectionMode) {
            _togglePlanillaSelection(planilla.planillaId);
            return;
          }
          _openPlanilla(planilla, rolPlanillas, nombreActor);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              if (_selectionMode)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Checkbox(
                    value: selected,
                    onChanged: (value) => _togglePlanillaSelection(
                      planilla.planillaId,
                      selected: value,
                    ),
                  ),
                ),
              Container(
                width: 4,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.$2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            planilla.nombrePlanillaDetectado ??
                                planilla.nombreArchivoOriginal,
                            style: const TextStyle(
                              fontFamily: kArial,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: GdPalette.primary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (pendiente)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Colors.orange,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _estadoChip(planilla.estado, colors),
                        if (planilla.valorDetectado != null)
                          Text(
                            _formatCurrency(planilla.valorDetectado!),
                            style: const TextStyle(
                              fontFamily: kArial,
                              fontSize: 12,
                              color: GdPalette.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        metaLine,
                        style: const TextStyle(
                          fontFamily: kArial,
                          fontSize: 11,
                          color: GdPalette.muted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _estadoIconBadge(planilla.estado, colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _estadoIconBadge(PpEstado estado, (Color, Color) colors) {
    final (IconData icon, Color color) = switch (estado) {
      PpEstado.cargada => (Icons.upload_rounded, Colors.blueGrey.shade400),
      PpEstado.pendiente_validacion => (
        Icons.hourglass_top_rounded,
        Colors.grey.shade400,
      ),
      PpEstado.en_revision_auditoria => (
        Icons.hourglass_top_rounded,
        Colors.orange.shade400,
      ),
      PpEstado.aprobada_auditoria => (
        Icons.check_circle_outline,
        Colors.blue.shade400,
      ),
      PpEstado.pendiente_firma_gerencia => (
        Icons.hourglass_top_rounded,
        Colors.amber.shade600,
      ),
      PpEstado.firmada => (Icons.check_circle_rounded, Colors.green.shade600),
      PpEstado.rechazada => (Icons.cancel_rounded, Colors.red.shade400),
      PpEstado.observada => (Icons.visibility_rounded, Colors.purple.shade300),
      PpEstado.anulada => (Icons.block_rounded, Colors.grey.shade500),
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }

  Widget _estadoChip(PpEstado estado, (Color, Color) colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: colors.$1,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: colors.$2.withValues(alpha: 0.4)),
    ),
    child: Text(
      estado.etiqueta,
      style: TextStyle(
        fontFamily: kArial,
        fontSize: 10,
        color: colors.$2,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  bool _esPendienteParaRol(PpEstado estado, String rol) =>
      ppWorkflowActions(estado, rol).isNotEmpty;

  (Color, Color) _estadoColors(PpEstado e) => switch (e) {
    PpEstado.firmada => (Colors.green.shade50, Colors.green.shade700),
    PpEstado.rechazada => (Colors.red.shade50, Colors.red.shade700),
    PpEstado.en_revision_auditoria || PpEstado.pendiente_firma_gerencia => (
      Colors.orange.shade50,
      Colors.orange.shade700,
    ),
    PpEstado.aprobada_auditoria => (Colors.blue.shade50, Colors.blue.shade700),
    _ => (GdPalette.background, GdPalette.muted),
  };

  String _formatCurrency(double v) => NumberFormat.currency(
    locale: 'es_CO',
    symbol: '\$',
    decimalDigits: 0,
  ).format(v);

  bool _matchesSearchPlanilla(PpPlanilla planilla) {
    if (_searchQuery.isEmpty) return true;
    final nombre = (planilla.nombrePlanillaDetectado ?? '').toLowerCase();
    final fechaPlanilla = (planilla.fechaPlanillaDetectada ?? '').toLowerCase();
    final empresa = (planilla.empresaNombre ?? '').toLowerCase();
    final firma = planilla.firmadoEn?.toDate();
    final firmaIso = firma == null
        ? ''
        : DateFormat('yyyy-MM-dd').format(firma.toLocal()).toLowerCase();
    final firmaDisplay = firma == null
        ? ''
        : DateFormat('dd/MM/yyyy').format(firma.toLocal()).toLowerCase();
    return nombre.contains(_searchQuery) ||
        planilla.nombreArchivoOriginal.toLowerCase().contains(_searchQuery) ||
        (planilla.nombrePdfPersonalizado ?? '').toLowerCase().contains(
          _searchQuery,
        ) ||
        planilla.estado.etiqueta.toLowerCase().contains(_searchQuery) ||
        fechaPlanilla.contains(_searchQuery) ||
        empresa.contains(_searchQuery) ||
        firmaIso.contains(_searchQuery) ||
        firmaDisplay.contains(_searchQuery);
  }

  bool _matchesFirmaDate(PpPlanilla planilla) {
    if (_firmaDesde == null && _firmaHasta == null) return true;
    final firma = planilla.firmadoEn?.toDate();
    if (firma == null) return false;
    final firmaDia = DateUtils.dateOnly(firma.toLocal());
    if (_firmaDesde != null &&
        firmaDia.isBefore(DateUtils.dateOnly(_firmaDesde!))) {
      return false;
    }
    if (_firmaHasta != null &&
        firmaDia.isAfter(DateUtils.dateOnly(_firmaHasta!))) {
      return false;
    }
    return true;
  }

  Future<void> _pickFirmaDate({required bool desde}) async {
    final actual = DateTime.now();
    final initialDate = desde
        ? (_firmaDesde ?? _firmaHasta ?? actual)
        : (_firmaHasta ?? _firmaDesde ?? actual);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(actual.year + 5, 12, 31),
    );
    if (!mounted || picked == null) return;
    final pickedDay = DateUtils.dateOnly(picked);
    setState(() {
      if (desde) {
        _firmaDesde = pickedDay;
        if (_firmaHasta != null &&
            DateUtils.dateOnly(_firmaHasta!).isBefore(pickedDay)) {
          _firmaHasta = pickedDay;
        }
      } else {
        _firmaHasta = pickedDay;
        if (_firmaDesde != null &&
            DateUtils.dateOnly(_firmaDesde!).isAfter(pickedDay)) {
          _firmaDesde = pickedDay;
        }
      }
    });
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) {
        _selectedPlanillaIds.clear();
      }
    });
  }

  void _togglePlanillaSelection(String planillaId, {bool? selected}) {
    setState(() {
      final shouldSelect =
          selected ?? !_selectedPlanillaIds.contains(planillaId);
      if (shouldSelect) {
        _selectedPlanillaIds.add(planillaId);
      } else {
        _selectedPlanillaIds.remove(planillaId);
      }
    });
  }

  Future<void> _confirmDeleteSelected(String rolPlanillas) async {
    if (_selectedPlanillaIds.isEmpty) return;

    final total = _selectedPlanillaIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Eliminar planillas',
          style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w900),
        ),
        content: Text(
          total == 1
              ? 'Se eliminará la planilla seleccionada junto con su PDF, PDF base y vista previa. Esta acción no se puede deshacer.'
              : 'Se eliminarán $total planillas seleccionadas junto con sus PDFs, bases y vistas previas. Esta acción no se puede deshacer.',
          style: const TextStyle(fontFamily: kArial),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Eliminar',
              style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;

    setState(() => _deletingSelection = true);
    try {
      final ids = _selectedPlanillaIds.toList(growable: false);
      for (final planillaId in ids) {
        await _service.eliminarPlanilla(
          planillaId: planillaId,
          empresaId: widget.empresaId,
          actorId: widget.userId,
          rolPlanillas: rolPlanillas,
        );
      }

      if (!mounted) return;
      setState(() {
        _deletingSelection = false;
        _selectionMode = false;
        _selectedPlanillaIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            total == 1
                ? 'Planilla eliminada correctamente.'
                : '$total planillas eliminadas correctamente.',
            style: const TextStyle(fontFamily: kArial),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _deletingSelection = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error al eliminar planillas: $e',
            style: const TextStyle(fontFamily: kArial),
          ),
        ),
      );
    }
  }
}
