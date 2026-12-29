// lib/gestion_documental/planillas/pp_planilla_detail_screen.dart
//
// Pantalla de detalle de una planilla individual.
// Muestra el PDF, el historial de acciones y permite ejecutar
// la siguiente transición según el rol del usuario.

import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../gestion_documental/widgets/gd_pdf_preview.dart';
import '../../gestion_documental/widgets/gd_ui_widgets.dart';
import '../../utils/url_binary_loader.dart';
import '../../widgets/internal_module_layout.dart';
import '../../widgets/user_avatar.dart';
import 'pp_excel_parser.dart';
import 'pp_archivo_plano.dart';
import 'pp_beneficiarios_service.dart';
import 'pp_models.dart';
import 'pp_role_access.dart';
import 'pp_service.dart';
import '../widgets/gd_selector_firma.dart';
import 'pp_anexos_models.dart';
import 'tesoreria/tesoreria_anexos.dart';
import 'tesoreria/tesoreria_service.dart';
import 'tesoreria/tesoreria_avisos_firma.dart';
import 'tesoreria/tesoreria_widgets.dart';

class PpPlanillaDetailScreen extends StatefulWidget {
  final String planillaId;
  final String userId;
  final String empresaId;
  final String rolPlanillas;
  final String? nombreActor;
  final bool avisosTesoreria;
  final Future<void> Function()? onPagoConfirmado;

  const PpPlanillaDetailScreen({
    super.key,
    required this.planillaId,
    required this.userId,
    required this.empresaId,
    required this.rolPlanillas,
    this.nombreActor,
    this.avisosTesoreria = false,
    this.onPagoConfirmado,
  });

  @override
  State<PpPlanillaDetailScreen> createState() => _PpPlanillaDetailScreenState();
}

class _PpPlanillaDetailScreenState extends State<PpPlanillaDetailScreen> {
  String _currentRole = '';
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _userStream;
  final _service = PpService();
  final _storage = FirebaseStorage.instance;
  static const int _maxPdfDownloadBytes = 50 * 1024 * 1024;
  late Future<void> _prepareFuture;
  bool _actioning = false;
  bool _savingNombre = false;
  bool _infoPanelVisible = true;
  bool _infoFirmadaVisible = false;
  String? _lastRepairAttemptKey;
  // Timestamp set after sincronizarMetadataPdfDescarga completes so the iframe
  // always loads the URL with fresh headers (bypasses browser cache).
  String _metaSyncKey = '';

  @override
  void initState() {
    super.initState();
    _userStream = FirebaseFirestore.instance
        .collection('TBL_USUARIOS')
        .doc(widget.userId)
        .snapshots();
    _prepareFuture = _preparePlanilla();
  }

  Future<void> _preparePlanilla() async {
    final user = await FirebaseFirestore.instance
        .collection('TBL_USUARIOS')
        .doc(widget.userId)
        .get();
    if (!ppCanAccess(user.data(), widget.empresaId)) return;
    final target = await FirebaseFirestore.instance
        .collection('TBL_PP_PLANILLAS')
        .doc(widget.planillaId)
        .get();
    if (target.data()?['empresaId'] != widget.empresaId) return;
    await _service.limpiarCamposFirmaBinaria(
      empresaId: widget.empresaId,
      planillaId: widget.planillaId,
    );
    await _service.repararPdfFirmadoSiHaceFalta(
      empresaId: widget.empresaId,
      planillaId: widget.planillaId,
    );
    await _service.sincronizarMetadataPdfDescarga(
      empresaId: widget.empresaId,
      planillaId: widget.planillaId,
    );
    // After metadata sync the CDN serves updated Content-Disposition headers.
    // Store a key so the iframe URL includes a cache-buster on first render.
    _metaSyncKey = DateTime.now().millisecondsSinceEpoch.toString();
  }

  bool _shouldAttemptRepair(PpPlanilla planilla) {
    final tipoGeneracion = (planilla.datosExcel['tipo_generacion'] ?? '')
        .toString()
        .trim();
    if (tipoGeneracion != 'pdf_directo' && tipoGeneracion != 'pdf_cargado') {
      return false;
    }
    final estado = planilla.estado;
    final requiereEstado =
        estado == PpEstado.aprobada_auditoria ||
        estado == PpEstado.pendiente_firma_gerencia ||
        estado == PpEstado.firmada;
    if (!requiereEstado) return false;

    final url = (planilla.urlPdf ?? '').trim();
    final path = (planilla.pathPdf ?? '').trim();
    final yaFirmado =
        url.contains('/firmados/') ||
        path.contains('/firmados/') ||
        path.contains('\\firmados\\');
    return !yaFirmado;
  }

  void _scheduleRepairIfNeeded(PpPlanilla planilla) {
    if (!_shouldAttemptRepair(planilla)) return;
    final repairKey =
        '${planilla.planillaId}|${planilla.estado.valor}|${planilla.urlPdf}|${planilla.pathPdf}';
    if (_lastRepairAttemptKey == repairKey) return;
    _lastRepairAttemptKey = repairKey;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _currentRole.isEmpty) return;
      final actor = await FirebaseFirestore.instance
          .collection('TBL_USUARIOS')
          .doc(widget.userId)
          .get();
      if (!ppCanAccess(actor.data(), widget.empresaId)) return;
      await _service.repararPdfFirmadoSiHaceFalta(
        empresaId: widget.empresaId,
        planillaId: planilla.planillaId,
      );
    });
  }

  // ── Acciones ──────────────────────────────────────────────────────────────

  Future<void> _doAction(PpPlanilla planilla, String accion) async {
    String? observacion;
    ({Uint8List bytes, String nombre})? nuevoPdf;
    ({Uint8List bytes, String nombre})? nuevoExcel;
    String? consolidadoSeleccionado;
    String? firmaId;

    // Acciones que requieren texto
    if (accion == 'observar' || accion == 'rechazar') {
      final ctrl = TextEditingController();
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => PointerInterceptor(
          child: AlertDialog(
            title: Text(
              accion == 'observar'
                  ? 'Agregar observaciones'
                  : 'Motivo de rechazo',
              style: const TextStyle(
                fontFamily: kArial,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: TextField(
              controller: ctrl,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Escribe tu comentario…',
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(fontFamily: kArial),
              autofocus: true,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: GdPalette.accent,
                ),
                child: Text(
                  accion == 'observar' ? 'Guardar' : 'Rechazar',
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: kArial,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (confirm != true || ctrl.text.trim().isEmpty) return;
      observacion = ctrl.text.trim();
    } else if (accion == 'reenviar') {
      final fuente = await _showReenvioSourceDialog();
      if (fuente == null) return;

      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: fuente == 'excel' ? ['xlsx', 'xls'] : ['pdf'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      if (file.bytes == null || file.bytes!.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No se pudo leer el archivo seleccionado.',
                style: TextStyle(fontFamily: kArial),
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      if (fuente == 'excel') {
        // Parse excel and let user select the consolidado
        final parseResult = PpExcelParser().parse(file.bytes!);
        if (!parseResult.exitoso || parseResult.filas.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  parseResult.error ?? 'No se pudo leer el Excel seleccionado.',
                  style: const TextStyle(fontFamily: kArial),
                ),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        final seleccionado = await _showConsolidadoSelectorDialog(
          parseResult.filas,
        );
        if (seleccionado == null) return;
        consolidadoSeleccionado = seleccionado;
        nuevoExcel = (bytes: file.bytes!, nombre: file.name);
      } else {
        nuevoPdf = (bytes: file.bytes!, nombre: file.name);
      }
      if (!mounted) return;

      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => PointerInterceptor(
          child: AlertDialog(
            title: const Text(
              'Corregir y reenviar',
              style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w800),
            ),
            content: Text(
              fuente == 'excel'
                  ? 'Se regenerará la planilla "$consolidadoSeleccionado" desde "${file.name}" y volverá a auditoría.'
                  : 'Se cargará "${file.name}" y la planilla volverá a auditoría.',
              style: const TextStyle(fontFamily: kArial),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: GdPalette.accent,
                ),
                child: Text(
                  fuente == 'excel' ? 'Generar PDF' : 'Cargar PDF',
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: kArial,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (confirm != true) return;
    } else if (accion == 'firmar' || accion == 'aprobar_auditoria') {
      firmaId = await elegirFirmaDocumento(context, empresaId: widget.empresaId,
        userId: widget.userId, titulo: _accionLabel(accion));
      if (firmaId == null) return;
    } else {
      // Confirmación simple
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => PointerInterceptor(
          child: AlertDialog(
            title: Text(
              _accionLabel(accion),
              style: const TextStyle(
                fontFamily: kArial,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: const Text(
              '¿Confirmas esta acción sobre la planilla?',
              style: TextStyle(fontFamily: kArial),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: GdPalette.accent,
                ),
                child: const Text(
                  'Confirmar',
                  style: TextStyle(color: Colors.white, fontFamily: kArial),
                ),
              ),
            ],
          ),
        ),
      );
      if (confirm != true) return;
    }

    setState(() => _actioning = true);
    try {
      await _ejecutarAccion(
        planilla,
        accion,
        observacion,
        nuevoPdf: nuevoPdf,
        nuevoExcel: nuevoExcel,
        consolidadoSeleccionado: consolidadoSeleccionado,
        firmaId: firmaId,
      ).timeout(
        const Duration(seconds: 25),
        onTimeout: () => throw PpException(
          'La operación tardó demasiado (>25 s). '
          'Verifica los índices de Firestore y tu conexión, luego intenta de nuevo.',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Acción completada: ${_accionLabel(accion)}',
              style: const TextStyle(fontFamily: kArial),
            ),
          ),
        );
      }
    } on PpException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.mensaje,
              style: const TextStyle(fontFamily: kArial),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error: $e',
              style: const TextStyle(fontFamily: kArial),
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _actioning = false);
    }
  }

  Future<void> _ejecutarAccion(
    PpPlanilla planilla,
    String accion,
    String? observacion, {
    ({Uint8List bytes, String nombre})? nuevoPdf,
    ({Uint8List bytes, String nombre})? nuevoExcel,
    String? consolidadoSeleccionado,
    String? firmaId,
  }) async {
    switch (accion) {
      case 'confirmar_carga':
        return _service.confirmarCarga(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
        );
      case 'enviar_auditoria':
        return _service.enviarAuditoria(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
        );
      case 'observar':
        return _service.observar(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          observacion: observacion!,
          nombreActor: widget.nombreActor,
        );
      case 'reenviar':
        if (nuevoPdf == null && nuevoExcel == null) {
          throw const PpException(
            'Debes seleccionar un PDF o un Excel para corregir la planilla.',
          );
        }
        if (nuevoExcel != null) {
          return _service.reemplazarPlanillaObservadaDesdeExcel(
            planillaId: planilla.planillaId,
            empresaId: widget.empresaId,
            loteId: planilla.loteId,
            actorId: widget.userId,
            rolPlanillas: _currentRole,
            nombreActor: widget.nombreActor,
            excelBytes: nuevoExcel.bytes,
            nombreExcel: nuevoExcel.nombre,
            comentario: observacion,
            consolidadoSeleccionado: consolidadoSeleccionado,
          );
        }
        final pdf = nuevoPdf!;
        return _service.reemplazarPdfObservado(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
          pdfBytes: pdf.bytes,
          nombrePdf: pdf.nombre,
          comentario: observacion,
        );
      case 'aprobar_auditoria':
        return _service.aprobarAuditoria(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
          firmaId: firmaId,
          currentPdfBytes: await _fetchPdfBytes(
            url: planilla.urlPdf,
            path: planilla.pathPdf,
          ),
        );
      case 'enviar_gerencia':
        return _service.enviarGerencia(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
        );
      case 'firmar':
        return _service.firmar(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          nombreActor: widget.nombreActor,
          firmaId: firmaId,
          currentPdfBytes: await _fetchPdfBytes(
            url: planilla.urlPdf,
            path: planilla.pathPdf,
          ),
        );
      case 'rechazar':
        return _service.rechazar(
          planillaId: planilla.planillaId,
          empresaId: widget.empresaId,
          loteId: planilla.loteId,
          actorId: widget.userId,
          rolPlanillas: _currentRole,
          motivo: observacion!,
          nombreActor: widget.nombreActor,
        );
    }
  }

  // Pre-loads PDF bytes from a URL, bypassing the Storage SDK CORS restriction
  // on web. Returns null if the URL is absent or the request fails.
  Future<Uint8List?> _fetchPdfBytes({String? url, String? path}) async {
    final safePath = (path ?? '').trim();
    final safeUrl = (url ?? '').trim();

    if (safePath.isNotEmpty) {
      try {
        final bytes = await _storage
            .ref(safePath)
            .getData(_maxPdfDownloadBytes);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {}

      try {
        final freshUrl = await _storage.ref(safePath).getDownloadURL();
        final bytes = await loadBinaryFromUrl(freshUrl);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {}
    }

    if (safeUrl.isNotEmpty) {
      try {
        final bytes = await _storage
            .refFromURL(safeUrl)
            .getData(_maxPdfDownloadBytes);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {}

      return loadBinaryFromUrl(safeUrl);
    }

    return null;
  }

  String _accionLabel(String accion) => switch (accion) {
    'confirmar_carga' => 'Confirmar y enviar a Auditoría',
    'enviar_auditoria' => 'Enviar a auditoría',
    'observar' => 'Observaciones',
    'reenviar' => 'Corregir y reenviar',
    'aprobar_auditoria' => 'Firmar y enviar a Gerencia',
    'enviar_gerencia' => 'Enviar a gerencia',
    'firmar' => 'Firmar planilla',
    'rechazar' => 'Rechazar',
    _ => accion,
  };

  bool _puedeEditarNombrePlanilla(PpPlanilla planilla) {
    return planilla.estado == PpEstado.cargada &&
        PpRoles.puedeEjecutar('editar_nombre_planilla', _currentRole);
  }

  String? _empresaPlanilla(PpPlanilla planilla) {
    final text =
        (planilla.empresaNombre ??
                planilla.datosExcel['empresa_nombre'] ??
                planilla.datosExcel['logo_nombre'] ??
                '')
            .toString()
            .trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _editarNombrePlanilla(PpPlanilla planilla) async {
    if (!_puedeEditarNombrePlanilla(planilla)) return;

    final ctrl = TextEditingController(
      text: (planilla.nombrePlanillaDetectado ?? '').trim(),
    );
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => PointerInterceptor(
        child: AlertDialog(
          title: const Text(
            'Editar nombre de planilla',
            style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nombre de la planilla',
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontFamily: kArial),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: GdPalette.accent,
              ),
              child: const Text(
                'Guardar',
                style: TextStyle(color: Colors.white, fontFamily: kArial),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmado != true) return;

    final nombre = ctrl.text.trim();
    if (nombre.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Escribe un nombre valido para la planilla.',
              style: TextStyle(fontFamily: kArial),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() => _savingNombre = true);
    try {
      await _service.actualizarNombrePlanilla(
        planillaId: planilla.planillaId,
        empresaId: widget.empresaId,
        actorId: widget.userId,
        rolPlanillas: _currentRole,
        nombrePlanilla: nombre,
        nombreActor: widget.nombreActor,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nombre de planilla actualizado.',
            style: TextStyle(fontFamily: kArial),
          ),
        ),
      );
    } on PpException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.mensaje, style: const TextStyle(fontFamily: kArial)),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error al actualizar nombre: $e',
            style: const TextStyle(fontFamily: kArial),
          ),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _savingNombre = false);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _userStream,
        builder: (context, snapshot) {
          _currentRole = '';
          if (snapshot.hasError ||
              (snapshot.hasData &&
                  !ppCanAccess(snapshot.data?.data(), widget.empresaId))) {
            return Scaffold(
              appBar: AppBar(title: const Text('Planilla')),
              body: const Center(
                child: Text(
                  'No tienes acceso al flujo de Planillas en esta empresa.',
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return Scaffold(
              appBar: AppBar(title: const Text('Planilla')),
              body: const Center(child: CircularProgressIndicator()),
            );
          }
          _currentRole = resolvePpPlanillasRole(
            snapshot.data!.data(),
            widget.empresaId,
          )!;
          return _buildCurrentPlanilla(context);
        },
      );

  Widget _buildCurrentPlanilla(BuildContext context) {
    return FutureBuilder<void>(
      future: _prepareFuture,
      builder: (context, cleanupSnap) {
        if (cleanupSnap.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: const Text('Planilla')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('TBL_PP_PLANILLAS')
              .doc(widget.planillaId)
              .snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) {
              return Scaffold(
                appBar: AppBar(title: const Text('Planilla')),
                body: const Center(child: CircularProgressIndicator()),
              );
            }
            if (!snap.data!.exists) {
              return Scaffold(
                appBar: AppBar(title: const Text('Planilla')),
                body: const Center(child: Text('Planilla no encontrada')),
              );
            }

            final planilla = PpPlanilla.fromMap(
              snap.data!.id,
              snap.data!.data()!,
            );
            if (planilla.empresaId != widget.empresaId) {
              return Scaffold(
                appBar: AppBar(title: const Text('Planilla')),
                body: const Center(
                  child: Text('La planilla no pertenece a la empresa activa.'),
                ),
              );
            }
            _scheduleRepairIfNeeded(planilla);
            final isWeb = MediaQuery.of(context).size.width >= 900;
            final vinculada =
                '${snap.data!.data()?['tesoreriaPlanillaId'] ?? ''}'.isNotEmpty;
            final panelPagos =
                (widget.avisosTesoreria || vinculada) && planilla.estado == PpEstado.firmada;
            final mostrarDatos = panelPagos
                ? _infoFirmadaVisible
                : _infoPanelVisible;

            return Scaffold(
              backgroundColor: GdPalette.background,
              appBar: AppBar(
                backgroundColor: GdPalette.surface,
                foregroundColor: GdPalette.primary,
                elevation: 0,
                title: Text(
                  planilla.nombrePlanillaDetectado ??
                      planilla.nombreArchivoOriginal,
                  style: const TextStyle(
                    fontFamily: kArial,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                actions: isWeb
                    ? [
                        IconButton(
                          tooltip: mostrarDatos
                              ? 'Ocultar datos de la planilla'
                              : 'Mostrar datos de la planilla',
                          icon: Icon(
                            mostrarDatos
                                ? Icons.chevron_right
                                : Icons.chevron_left,
                          ),
                          onPressed: () => setState(() {
                            if (panelPagos) {
                              _infoFirmadaVisible = !_infoFirmadaVisible;
                            } else {
                              _infoPanelVisible = !_infoPanelVisible;
                            }
                          }),
                        ),
                      ]
                    : panelPagos
                    ? [
                        IconButton(
                          tooltip: 'Mostrar datos de la planilla',
                          icon: const Icon(Icons.info_outline),
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            useSafeArea: true,
                            isScrollControlled: true,
                            showDragHandle: true,
                            builder: (dctx) => PointerInterceptor(
                              child: SafeArea(
                                top: false,
                                child: FractionallySizedBox(
                                  heightFactor: .78,
                                  child: _buildInfoPanel(
                                    planilla,
                                    vinculada: vinculada,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ]
                    : null,
              ),
              body: SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: [
                      Expanded(
                        child: isWeb
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: _buildPdfPanel(planilla)),
                                  if (mostrarDatos) ...[
                                    Container(
                                      width: 1,
                                      color: GdPalette.border,
                                    ),
                                    SizedBox(
                                      width: 340,
                                      child: _buildInfoPanel(
                                        planilla,
                                        vinculada: vinculada,
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            : panelPagos
                            ? _buildPdfPanel(planilla)
                            : _buildMobileBody(planilla, vinculada: vinculada),
                      ),
                      if (panelPagos)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: (constraints.maxHeight * .48).clamp(
                              0.0,
                              360.0,
                            ),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: Theme(
                              data: temaTesoreria(Theme.of(context)),
                              child: AvisosFirmaTesoreria(
                                key: ValueKey(
                                  '${widget.empresaId}:${planilla.planillaId}',
                                ),
                                empresaId: widget.empresaId,
                                firmaId: planilla.planillaId,
                                abiertoInicialmente: constraints.maxHeight > 400,
                                onPagoConfirmado: widget.onPagoConfirmado,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMobileBody(PpPlanilla planilla, {required bool vinculada}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final previewHeight = (constraints.maxHeight * 0.42).clamp(0.0, 420.0);

        return Column(
          children: [
            Container(
              height: previewHeight,
              color: GdPalette.surface,
              child: _buildPdfPanel(planilla),
            ),
            Container(height: 1, color: GdPalette.border),
            Expanded(child: _buildInfoPanel(planilla, vinculada: vinculada)),
          ],
        );
      },
    );
  }

  Future<Uint8List> _loadPdf(PpPlanilla planilla) async {
    final bytes = await _fetchPdfBytes(
      url: planilla.urlPdf,
      path: planilla.pathPdf,
    );
    if (bytes == null || bytes.isEmpty) {
      throw Exception('No se pudo descargar el PDF.');
    }
    return bytes;
  }

  Widget _buildPdfPanel(PpPlanilla planilla) {
    if (planilla.urlPdf == null) {
      return const Center(
        child: Text('PDF no disponible', style: TextStyle(fontFamily: kArial)),
      );
    }
    final refreshKey =
        '${planilla.planillaId}-${planilla.updatedAt?.millisecondsSinceEpoch ?? 0}-${planilla.urlPdf}-$_metaSyncKey';
    return buildGdPdfPreview(
      url: planilla.urlPdf!,
      pdfFuture: _loadPdf(planilla),
      fileName: _downloadFileName(planilla),
      refreshKey: refreshKey,
    );
  }

  String _downloadFileName(PpPlanilla planilla) {
    final preferido =
        (planilla.nombrePdfPersonalizado ??
                planilla.nombrePlanillaDetectado ??
                '')
            .trim();
    final fallback = planilla.nombreArchivoOriginal.trim();
    final base = preferido.isNotEmpty ? preferido : fallback;
    final safe = base
        .replaceAll(RegExp(r'[<>:"/\\|?*\n\r]'), '_')
        .trim()
        .replaceAll(RegExp(r'[. ]+$'), '');
    final resolved = safe.isEmpty ? planilla.planillaId : safe;
    return resolved.toLowerCase().endsWith('.pdf') ? resolved : '$resolved.pdf';
  }

  String _downloadBaseName(String fileName) {
    return fileName.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  /// Filas de la planilla, tal como se guardaron al generar el PDF.
  ///
  /// El Excel que se sube para generar los PDF **ya deja sus filas guardadas**,
  /// así que el archivo plano sale de ahí sin volver a subir nada:
  ///
  /// - un consolidado las guarda todas en `filas_rows`;
  /// - una planilla individual guarda la suya en `fila_row`.
  ///
  /// El tercer camino —armar la fila desde `datosExcel` suelto— es para las
  /// planillas generadas antes de que existiera `fila_row`. Trae ruido
  /// (`logo_path`, `tipo_generacion`), pero el extractor busca columnas por
  /// nombre y lo ignora; es preferible a dejar sin plano a lo ya generado.
  List<Map<String, dynamic>> _filasDePago(PpPlanilla planilla) {
    final rows = planilla.datosExcel['filas_rows'];
    if (rows is List && rows.isNotEmpty) {
      return rows
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList();
    }
    final fila = planilla.datosExcel['fila_row'];
    if (fila is Map) return [fila.cast<String, dynamic>()];
    if (planilla.datosExcel.isEmpty) return const [];
    return [
      {
        'valor': planilla.valorDetectado,
        'extras': planilla.datosExcel.map(
          (k, v) => MapEntry(k, (v ?? '').toString()),
        ),
      },
    ];
  }

  /// Descarga el archivo plano de la planilla firmada.
  ///
  /// Solo de una planilla **firmada**: el plano es la instrucción que se le
  /// sube al banco, y bajarlo antes de la firma de gerencia permitiría pagar
  /// algo que todavía no está aprobado.
  Future<void> _descargarPlano(PpPlanilla planilla) async {
    if (_generandoPlano) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _generandoPlano = true);
    messenger.showSnackBar(
      const SnackBar(content: Text('Generando archivo plano…')),
    );
    try {
      await _generarPlano(planilla, messenger);
    } catch (error) {
      // Antes un fallo al armar las filas salía sin avisar y el botón parecía
      // muerto. Cualquier error llega ahora a pantalla.
      if (mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('No se pudo generar el plano: $error')),
          );
      }
    } finally {
      if (mounted) setState(() => _generandoPlano = false);
    }
  }

  Future<void> _generarPlano(
    PpPlanilla planilla,
    ScaffoldMessengerState messenger,
  ) async {
    var filas = filasPlanoDesdePlanilla(
      _filasDePago(planilla),
      fechaLimite: planilla.firmadoEn?.toDate() ?? DateTime.now(),
      concepto: (planilla.nombrePlanillaDetectado ?? '').trim(),
    );

    // El maestro completa lo que la planilla no traiga: es lo que evita que
    // esto sea un trabajo manual. Si no se puede leer —falta de permiso— se
    // sigue con lo que trae el archivo y la validación dirá qué falta;
    // quedarse sin plano por eso sería peor.
    var sinMaestro = const <String>[];
    try {
      final maestro = await PpBeneficiariosService().paraArchivoPlano(
        planilla.empresaId,
      );
      if (maestro.isNotEmpty) {
        sinMaestro = beneficiariosSinMaestro(filas, maestro);
        filas = completarConMaestro(filas, maestro);
      }
    } catch (_) {
      // Sin maestro se sigue igual.
    }
    if (filas.isEmpty) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('La planilla no tiene filas de pago guardadas.'),
        ),
      );
      return;
    }

    // Se avisa ANTES de descargar, no después: un archivo plano con un dato
    // malo lo rechaza el banco entero, y enterarse allí cuesta un día de pagos.
    final errores = validarPlanoPagos(filas);
    messenger.hideCurrentSnackBar();
    if (!mounted) return;
    if (errores.isNotEmpty) {
      final seguir = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${errores.length} dato(s) que el banco va a rechazar'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Se dice a quién dar de alta, no solo qué falta: es la
                  // acción concreta que arregla la mayoría de estos
                  // errores.
                  if (sinMaestro.isNotEmpty) ...[
                    Text(
                      '${sinMaestro.length} beneficiario(s) no están en el '
                      'maestro: ${sinMaestro.take(6).join(', ')}'
                      '${sinMaestro.length > 6 ? '…' : ''}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Divider(height: 16),
                  ],
                  for (final e in errores.take(12))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('· $e', style: const TextStyle(fontSize: 12)),
                    ),
                  if (errores.length > 12)
                    Text('… y ${errores.length - 12} más.'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Descargar igual'),
            ),
          ],
        ),
      );
      if (seguir != true) return;
    }

    try {
      final csv = generarArchivoPlanoCsv(filas);
      await FileSaver.instance.saveFile(
        name: _downloadBaseName(_downloadFileName(planilla)),
        // latin1 y no UTF-8: el cargador del banco es de los que no entienden
        // los acentos en UTF-8, y un nombre con tilde mal codificado es una
        // fila rechazada. Los caracteres que no existan en latin1 se
        // reemplazan en vez de romper la codificación entera.
        bytes: Uint8List.fromList(latin1.encode(aLatin1Seguro(csv))),
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Archivo plano con ${filas.length} pago(s).')),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('No se pudo guardar el plano: $error')),
      );
    }
  }

  Widget _buildDescargarButton(PpPlanilla planilla) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        icon: _isDownloading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.download_rounded, size: 18),
        label: Text(
          _isDownloading ? 'Descargando...' : 'Descargar PDF',
          style: const TextStyle(
            fontFamily: 'Arial',
            fontWeight: FontWeight.w700,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: GdPalette.primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
        onPressed: _isDownloading ? null : () => _descargarPdf(planilla),
      ),
    );
  }

  /// Botón del archivo plano. Solo aparece con la planilla firmada.
  Widget _buildDescargarPlanoButton(PpPlanilla planilla) {
    if (planilla.estado != PpEstado.firmada) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.table_view_outlined, size: 18),
          label: Text(
            _generandoPlano ? 'Generando…' : 'Descargar archivo plano (CSV)',
            style: const TextStyle(
              fontFamily: 'Arial',
              fontWeight: FontWeight.w700,
            ),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: GdPalette.primary,
            side: const BorderSide(color: GdPalette.primary),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: _generandoPlano ? null : () => _descargarPlano(planilla),
        ),
      ),
    );
  }

  Future<void> _descargarPdf(PpPlanilla planilla) async {
    if (planilla.urlPdf == null && planilla.pathPdf == null) return;
    setState(() => _isDownloading = true);
    try {
      final bytes = await _fetchPdfBytes(
        url: planilla.urlPdf,
        path: planilla.pathPdf,
      );
      final fileName = _downloadFileName(planilla);
      if (bytes != null && bytes.isNotEmpty) {
        await FileSaver.instance.saveFile(
          name: _downloadBaseName(fileName),
          bytes: bytes,
          fileExtension: 'pdf',
          mimeType: MimeType.pdf,
        );
      } else {
        // Fallback: get a fresh signed URL and open it externally.
        final safePath = (planilla.pathPdf ?? '').trim();
        final safeUrl = (planilla.urlPdf ?? '').trim();
        String? openUrl;
        if (safePath.isNotEmpty) {
          try {
            openUrl = await _storage.ref(safePath).getDownloadURL();
          } catch (_) {}
        }
        openUrl ??= safeUrl.isNotEmpty ? safeUrl : null;
        if (openUrl != null) {
          final uri = Uri.tryParse(openUrl);
          if (uri != null) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        } else {
          throw Exception('No se pudo obtener el PDF.');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error al descargar: $e')));
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  bool _isDownloading = false;
  bool _generandoPlano = false;

  Widget _buildInfoPanel(PpPlanilla planilla, {required bool vinculada}) {
    final acciones = _accionesDisponibles(planilla);
    final corrigeEnTesoreria = vinculada && acciones.remove('reenviar');
    final observacionReciente = planilla.observaciones.isNotEmpty
        ? planilla.observaciones.last
        : null;
    final empresaPlanilla = _empresaPlanilla(planilla);
    final puedeEditarNombre = _puedeEditarNombrePlanilla(planilla);
    final nombrePlanilla =
        (planilla.nombrePlanillaDetectado ?? '').trim().isEmpty
        ? 'Sin nombre asignado'
        : planilla.nombrePlanillaDetectado!.trim();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Estado
        _buildEstadoChip(planilla.estado),
        const SizedBox(height: 16),

        if (planilla.estado == PpEstado.observada &&
            observacionReciente != null) ...[
          _buildCard('Devuelta por auditoría', [
            _infoRow(
              'Devuelta por',
              observacionReciente['nombreAutor']?.toString() ??
                  observacionReciente['autor']?.toString() ??
                  'Auditoría',
            ),
            if ((observacionReciente['en'] ?? '').toString().trim().isNotEmpty)
              _infoRow(
                'Fecha devolución',
                _formatTs(observacionReciente['en']),
              ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Text(
                observacionReciente['texto']?.toString() ??
                    'Sin observación registrada.',
                style: const TextStyle(
                  fontFamily: kArial,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: GdPalette.primary,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
        ],

        // Metadatos detectados
        _buildCard('Datos de la planilla', [
          _infoRow('Archivo', planilla.nombreArchivoOriginal),
          if (planilla.nombrePlanillaDetectado != null || puedeEditarNombre)
            _infoRow('Nombre planilla', nombrePlanilla),
          if (empresaPlanilla != null) _infoRow('Empresa', empresaPlanilla),
          if (planilla.fechaPlanillaDetectada != null)
            _infoRow('Fecha', planilla.fechaPlanillaDetectada!),
          if (planilla.valorDetectado != null)
            _infoRow('Valor', _formatCurrency(planilla.valorDetectado!)),
          _infoRow('Match Excel', _matchLabel(planilla.matchEstado)),
          if (puedeEditarNombre)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _savingNombre
                      ? null
                      : () => _editarNombrePlanilla(planilla),
                  icon: _savingNombre
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.edit_outlined, size: 18),
                  label: const Text(
                    'Editar nombre',
                    style: TextStyle(
                      fontFamily: kArial,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ]),

        const SizedBox(height: 12),

        if (planilla.anexosTesoreria.isNotEmpty) ...[
          _buildCard('Anexos de soporte', [
            ListaAnexosPlanilla(anexos: AnexoPlanilla.lista(planilla.anexosTesoreria),
              cargar: (a) => leerAnexoPlanilla(TesoreriaService(widget.empresaId).operar, a,
                firmaId: planilla.planillaId)),
          ]),
          const SizedBox(height: 12),
        ],

        // Datos del Excel (solo campos relevantes, sin datos técnicos internos)
        if (planilla.datosExcel.isNotEmpty) ...[
          Builder(
            builder: (_) {
              const ocultos = {
                'filas_rows',
                'fila_row',
                'rowData',
                'tipo_generacion',
                'rango_filas_excel',
                'excelRowNumber',
                'rowIndex',
                'empresa_nombre',
                'logo_path',
                'logo_url',
                'logo_nombre',
                'sin_logo',
              };
              final entradas = planilla.datosExcel.entries
                  .where(
                    (e) =>
                        !ocultos.contains(e.key) &&
                        e.value != null &&
                        e.value.toString().trim().isNotEmpty &&
                        e.value is! List,
                  )
                  .toList();
              if (entradas.isEmpty) return const SizedBox.shrink();
              return _buildCard(
                'Datos del Excel',
                entradas
                    .map(
                      (e) =>
                          _infoRow(_labelDatoExcel(e.key), e.value.toString()),
                    )
                    .toList(),
              );
            },
          ),
        ],

        const SizedBox(height: 12),

        // Trazabilidad
        _buildCard('Trazabilidad', [
          _userInfoRow(
            'Cargado por',
            planilla.cargadoPor,
            planilla.nombreCargado,
          ),
          if (planilla.cargoCargado != null)
            _infoRow('Cargo carga', planilla.cargoCargado!),
          if (planilla.nombreAuditorFirmante != null)
            _infoRow('Revisado por', planilla.nombreAuditorFirmante!)
          else if (planilla.revisadoPor != null)
            _userInfoRow('Revisado por', planilla.revisadoPor!, null),
          if (planilla.firmadoPor != null)
            _userInfoRow(
              'Firmado por',
              planilla.firmadoPor!,
              planilla.nombreFirmante,
            ),
          if (planilla.firmadoEn != null)
            _infoRow('Firmado en', _formatTs(planilla.firmadoEn!)),
          if (planilla.cargoFirmante != null)
            _infoRow('Cargo', planilla.cargoFirmante!),
        ]),

        // Observaciones
        if (planilla.observaciones.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildCard(
            'Observaciones',
            planilla.observaciones.reversed.map((o) => _obsRow(o)).toList(),
          ),
        ],

        const SizedBox(height: 16),

        // Historial
        _buildHistorial(planilla.planillaId),

        const SizedBox(height: 24),

        // Botón descargar PDF (visible para todos los roles cuando hay PDF)
        if (planilla.urlPdf != null || planilla.pathPdf != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDescargarButton(planilla),
                _buildDescargarPlanoButton(planilla),
              ],
            ),
          ),

        // Acciones disponibles
        if (corrigeEnTesoreria)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('En Tesorería → Planillas, devuelve la planilla a borrador para corregirla y generar el PDF de nuevo.'),
          ),
        if (acciones.isNotEmpty && !_actioning)
          ...acciones.map(
            (accion) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildActionButton(accion, planilla),
            ),
          ),
        if (_actioning) const Center(child: CircularProgressIndicator()),
      ],
    );
  }

  Widget _buildEstadoChip(PpEstado estado) {
    final colors = _estadoColors(estado);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: colors.$1,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.$2),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(_estadoIcon(estado), size: 18, color: colors.$2),
          const SizedBox(width: 8),
          Text(
            estado.etiqueta,
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: colors.$2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(String title, List<Widget> children) {
    return ModuleCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontFamily: kArial,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: GdPalette.primary,
              ),
            ),
            const Divider(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 12,
              color: GdPalette.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 13,
              color: GdPalette.primary,
            ),
          ),
        ),
      ],
    ),
  );

  /// Igual que [_infoRow] pero resuelve el nombre real cuando el valor
  /// disponible es solo la cédula del usuario.
  Widget _userInfoRow(String label, String userId, String? nombre) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 12,
              color: GdPalette.muted,
            ),
          ),
        ),
        Expanded(
          child: UserNameText(
            userId,
            fallbackName: nombre ?? '',
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 13,
              color: GdPalette.primary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _obsRow(Map<String, dynamic> obs) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            UserNameText(
              obs['autor']?.toString() ?? '',
              fallbackName: obs['nombreAutor']?.toString() ?? '',
              style: const TextStyle(
                fontFamily: kArial,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: GdPalette.accent,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              obs['en']?.toString() ?? '',
              style: const TextStyle(
                fontFamily: kArial,
                fontSize: 11,
                color: GdPalette.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          obs['texto']?.toString() ?? '',
          style: const TextStyle(
            fontFamily: kArial,
            fontSize: 13,
            color: GdPalette.primary,
          ),
        ),
      ],
    ),
  );

  Future<String?> _showConsolidadoSelectorDialog(
    List<PpExcelFila> filas,
  ) async {
    // Group rows by nombre planilla
    final grupos = <String, List<PpExcelFila>>{};
    for (final fila in filas) {
      final key = (fila.nombrePlanilla ?? '').trim();
      if (key.isEmpty) continue;
      grupos.putIfAbsent(key, () => []).add(fila);
    }

    if (grupos.isEmpty) {
      // No named groups — return a default
      return filas.isNotEmpty
          ? (filas.first.nombrePlanilla ?? 'Planilla')
          : null;
    }

    final consolidados = grupos.keys.toList();
    String? seleccionado = consolidados.length == 1 ? consolidados.first : null;
    final filtroCtrl = TextEditingController();

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PointerInterceptor(
        child: StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtro = filtroCtrl.text.trim().toLowerCase();
            final filtrados = filtro.isEmpty
                ? consolidados
                : consolidados
                      .where((c) => c.toLowerCase().contains(filtro))
                      .toList();

            final fmt = NumberFormat.currency(
              locale: 'es_CO',
              symbol: '\$',
              decimalDigits: 0,
            );

            return AlertDialog(
              title: const Text(
                'Seleccionar consolidado',
                style: TextStyle(
                  fontFamily: kArial,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Elige el consolidado del Excel que deseas usar para regenerar esta planilla.',
                      style: TextStyle(
                        fontFamily: kArial,
                        fontSize: 13,
                        color: GdPalette.muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: filtroCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Buscar consolidado…',
                        prefixIcon: Icon(Icons.search, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      style: const TextStyle(fontFamily: kArial, fontSize: 13),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 320),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtrados.length,
                        itemBuilder: (_, i) {
                          final nombre = filtrados[i];
                          final filasGrupo = grupos[nombre] ?? [];
                          final total = filasGrupo.fold<double>(
                            0,
                            (s, f) => s + (f.valor ?? 0),
                          );
                          final isSelected = seleccionado == nombre;
                          return InkWell(
                            onTap: () =>
                                setDialogState(() => seleccionado = nombre),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? GdPalette.accent.withValues(alpha: 0.08)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? GdPalette.accent
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          nombre,
                                          style: TextStyle(
                                            fontFamily: kArial,
                                            fontWeight: isSelected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            fontSize: 13,
                                            color: isSelected
                                                ? GdPalette.accent
                                                : GdPalette.primary,
                                          ),
                                        ),
                                        Text(
                                          '${filasGrupo.length} fila${filasGrupo.length == 1 ? '' : 's'} · ${fmt.format(total)}',
                                          style: const TextStyle(
                                            fontFamily: kArial,
                                            fontSize: 11,
                                            color: GdPalette.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    const Icon(
                                      Icons.check_circle,
                                      color: GdPalette.accent,
                                      size: 20,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: seleccionado == null
                      ? null
                      : () => Navigator.pop(ctx, seleccionado),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: GdPalette.accent,
                  ),
                  child: const Text(
                    'Usar este consolidado',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: kArial,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ).whenComplete(() => filtroCtrl.dispose());
  }

  Future<String?> _showReenvioSourceDialog() async {
    return showDialog<String>(
      context: context,
      builder: (ctx) => PointerInterceptor(
        child: AlertDialog(
          title: const Text(
            'Corregir planilla observada',
            style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w800),
          ),
          content: const Text(
            'Elige cómo quieres corregir esta planilla para devolverla a auditoría.',
            style: TextStyle(fontFamily: kArial),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, 'pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text(
                'Subir PDF',
                style: TextStyle(
                  fontFamily: kArial,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, 'excel'),
              style: ElevatedButton.styleFrom(
                backgroundColor: GdPalette.accent,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.grid_view_rounded),
              label: const Text(
                'Cargar Excel',
                style: TextStyle(
                  fontFamily: kArial,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorial(String planillaId) {
    return StreamBuilder<List<PpFlujoEvento>>(
      stream: _service.streamHistorial(planillaId, empresaId: widget.empresaId),
      builder: (context, snap) {
        final eventos = snap.data ?? [];
        if (eventos.isEmpty) return const SizedBox.shrink();

        return _buildCard(
          'Historial de acciones',
          eventos
              .map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _accionIcon(e.accion),
                        size: 16,
                        color: GdPalette.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              PpAccionX.deString(e.accion).descripcion,
                              style: const TextStyle(
                                fontFamily: kArial,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${e.nombreActor ?? e.realizadoPor} · ${_formatTs(e.realizadoEn)}',
                              style: const TextStyle(
                                fontFamily: kArial,
                                fontSize: 11,
                                color: GdPalette.muted,
                              ),
                            ),
                            if (e.observacion != null &&
                                e.observacion!.isNotEmpty)
                              Text(
                                e.observacion!,
                                style: const TextStyle(
                                  fontFamily: kArial,
                                  fontSize: 12,
                                  color: GdPalette.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildActionButton(String accion, PpPlanilla planilla) {
    final isDestructive = accion == 'rechazar';
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: () => _doAction(planilla, accion),
        style: ElevatedButton.styleFrom(
          backgroundColor: isDestructive
              ? Colors.red.shade600
              : GdPalette.accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(
          _accionLabel(accion),
          style: const TextStyle(
            fontFamily: kArial,
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  List<String> _accionesDisponibles(PpPlanilla planilla) =>
      ppWorkflowActions(planilla.estado, _currentRole);

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _formatCurrency(double valor) {
    final fmt = NumberFormat.currency(
      locale: 'es_CO',
      symbol: '\$',
      decimalDigits: 0,
    );
    return fmt.format(valor);
  }

  String _formatTs(dynamic ts) {
    if (ts == null) return '';
    if (ts is Timestamp) {
      return DateFormat('dd/MM/yyyy HH:mm', 'es').format(ts.toDate());
    }
    if (ts is String) {
      final parsed = DateTime.tryParse(ts);
      if (parsed != null) {
        return DateFormat('dd/MM/yyyy HH:mm', 'es').format(parsed.toLocal());
      }
    }
    return ts.toString();
  }

  String _labelDatoExcel(String key) {
    const labels = {
      'consolidado': 'Consolidado',
      'nombre_planilla': 'Nombre planilla',
      'banco': 'Banco',
      'pagador': 'Pagador',
      'filas_consolidadas': 'Filas consolidadas',
      'fecha': 'Fecha',
      'valor': 'Valor',
      'valor_a_pagar': 'Valor a pagar',
      'proveedor': 'Proveedor',
      'beneficiario': 'Beneficiario',
      'nit': 'NIT',
      'dv': 'DV',
      'no_cuenta': 'No. Cuenta',
      'tipo_de_cuenta_': 'Tipo cuenta',
      'tipo_de_cuenta': 'Tipo cuenta',
      'no_factura_orden_de_compra': 'No. Factura/Orden',
      'observaciones': 'Observaciones',
      'detalle': 'Detalle',
      'comentarios': 'Comentarios',
      'fecha_banco': 'Fecha banco',
    };
    return labels[key] ?? key.replaceAll('_', ' ');
  }

  String _matchLabel(PpMatchEstado e) => switch (e) {
    PpMatchEstado.coincidencia_exacta => 'Exacta',
    PpMatchEstado.coincidencia_parcial => 'Parcial',
    PpMatchEstado.sin_coincidencia => 'Sin coincidencia',
    PpMatchEstado.fila_sin_pdf => 'Fila sin PDF',
    PpMatchEstado.conciliado_manual => 'Conciliado manual',
  };

  (Color, Color) _estadoColors(PpEstado e) {
    return switch (e) {
      PpEstado.firmada => (Colors.green.shade50, Colors.green.shade700),
      PpEstado.rechazada => (Colors.red.shade50, Colors.red.shade700),
      PpEstado.en_revision_auditoria || PpEstado.pendiente_firma_gerencia => (
        Colors.orange.shade50,
        Colors.orange.shade700,
      ),
      PpEstado.aprobada_auditoria => (
        Colors.blue.shade50,
        Colors.blue.shade700,
      ),
      _ => (GdPalette.background, GdPalette.muted),
    };
  }

  IconData _estadoIcon(PpEstado e) => switch (e) {
    PpEstado.firmada => Icons.verified_outlined,
    PpEstado.rechazada => Icons.cancel_outlined,
    PpEstado.en_revision_auditoria => Icons.manage_search_outlined,
    PpEstado.pendiente_firma_gerencia => Icons.draw_outlined,
    PpEstado.aprobada_auditoria => Icons.thumb_up_outlined,
    PpEstado.observada => Icons.visibility_outlined,
    _ => Icons.schedule_outlined,
  };

  IconData _accionIcon(String accion) => switch (accion) {
    'firmado' => Icons.verified_outlined,
    'rechazado_auditoria' || 'rechazado_gerencia' => Icons.cancel_outlined,
    'aprobado_auditoria' => Icons.thumb_up_outlined,
    'observado' => Icons.visibility_outlined,
    _ => Icons.history_outlined,
  };
}
