// lib/gestion_documental/gd_detail_screen.dart

import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/office_preview/office_preview.dart';
import '../widgets/internal_module_layout.dart';
import '../widgets/user_avatar.dart';
import 'correspondencia/gd_colaboracion_models.dart';
import 'correspondencia/gd_colaboracion_service.dart';
import 'correspondencia/gd_correspondencia_screen.dart';
import 'gd_models.dart';
import 'widgets/gd_selector_firma.dart';
import 'gd_role_access.dart';
import 'gd_library_logic.dart';
import 'gd_service.dart';
import 'widgets/gd_pdf_preview.dart';
import 'widgets/gd_plantilla_excel_dialog.dart';
import 'widgets/gd_ui_widgets.dart';

class GdDetailScreen extends StatefulWidget {
  final String docId;
  final String empresaId;
  final String userId;

  const GdDetailScreen({
    super.key,
    required this.docId,
    required this.empresaId,
    required this.userId,
  });

  @override
  State<GdDetailScreen> createState() => _GdDetailScreenState();
}

class _EditLibraryMetadataDialog extends StatefulWidget {
  final DocumentoDoc document;
  final GdService service;
  final String empresaId;
  final String actorId;
  final String rolDocumental;

  const _EditLibraryMetadataDialog({
    required this.document,
    required this.service,
    required this.empresaId,
    required this.actorId,
    required this.rolDocumental,
  });

  @override
  State<_EditLibraryMetadataDialog> createState() =>
      _EditLibraryMetadataDialogState();
}

class _EditLibraryMetadataDialogState
    extends State<_EditLibraryMetadataDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _folderController;
  late final TextEditingController _aliasController;
  late final TextEditingController _externalCodeController;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _folderController = TextEditingController(text: widget.document.carpeta);
    _aliasController = TextEditingController(text: widget.document.alias);
    _externalCodeController = TextEditingController(
      text: widget.document.codigoExterno,
    );
  }

  @override
  void dispose() {
    _folderController.dispose();
    _aliasController.dispose();
    _externalCodeController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.actualizarClasificacionBiblioteca(
        docId: widget.document.docId,
        empresaId: widget.empresaId,
        actorId: widget.actorId,
        rolDocumental: widget.rolDocumental,
        carpeta: _folderController.text,
        alias: _aliasController.text,
        codigoExterno: _externalCodeController.text,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isContract =
        gdSectionForCategory(widget.document.categoria) ==
        GdLibrarySection.contrato;
    final isFiled =
        gdSectionForCategory(widget.document.categoria) ==
        GdLibrarySection.radicados;
    return AlertDialog(
      title: const Text('Editar clasificación'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isContract) ...[
                // Carpetas fijas del jefe como sugerencia; se puede escribir
                // otra distinta.
                Autocomplete<String>(
                  initialValue: TextEditingValue(
                    text: widget.document.carpeta ?? '',
                  ),
                  optionsBuilder: (value) {
                    final q = value.text.trim().toLowerCase();
                    return gdContractFolders.where(
                      (c) => q.isEmpty || c.toLowerCase().contains(q),
                    );
                  },
                  onSelected: (value) => _folderController.text = value,
                  fieldViewBuilder:
                      (context, controller, focusNode, onFieldSubmitted) {
                        controller.addListener(
                          () => _folderController.text = controller.text,
                        );
                        return TextFormField(
                          controller: controller,
                          focusNode: focusNode,
                          decoration: const InputDecoration(
                            labelText: 'Carpeta',
                            hintText: 'Ej: Documentos básicos',
                          ),
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'Indica una carpeta'
                              : null,
                        );
                      },
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _externalCodeController,
                decoration: InputDecoration(
                  labelText: isContract
                      ? 'Código externo o resolución'
                      : isFiled
                      ? 'Número de radicado'
                      : 'Número de ley o resolución',
                ),
                validator: isContract
                    ? null
                    : (value) => (value ?? '').trim().isEmpty
                          ? (isFiled
                                ? 'Indica el número de radicado'
                                : 'Indica el número de la ley o resolución')
                          : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _aliasController,
                decoration: const InputDecoration(
                  labelText: 'Alias o concepto',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Guardando...' : 'Guardar'),
        ),
      ],
    );
  }
}

class _GdDetailScreenState extends State<GdDetailScreen>
    with SingleTickerProviderStateMixin {
  final _service = GdService();
  final _collaborationService = GdColaboracionService();
  late TabController _tabController;
  bool _loadingAction = false;
  String? _previewPdfUrl;
  Future<Uint8List>? _previewPdfFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWeb = width >= 900;

    return StreamBuilder<DocumentoDoc?>(
      stream: _dbStreamDoc(),
      builder: (context, docSnap) {
        if (!docSnap.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final doc = docSnap.data!;

        return InternalModuleLayout(
          userId: widget.userId,
          empresaId: widget.empresaId,
          title: doc.codigo,
          subtitle: doc.titulo,
          badge: doc.categoria,
          accentColor: GdPalette.accent,
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('TBL_USUARIOS')
                .doc(widget.userId)
                .snapshots(),
            builder: (context, userSnap) {
              if (!userSnap.hasData &&
                  userSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (!gdCanReadDocument(
                userSnap.data?.data(),
                widget.empresaId,
                doc,
              )) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No tienes acceso a este documento en la empresa activa.',
                    ),
                  ),
                );
              }
              final rolDocumental = _resolveRolDocumental(
                userSnap.data?.data(),
                widget.empresaId,
              );
              final nombreActor = _resolveNombreActor(userSnap.data?.data());
              return StreamBuilder<List<VersionDoc>>(
                stream: _service.streamVersiones(doc.docId),
                builder: (context, verSnap) {
                  final versionsError = verSnap.hasError
                      ? verSnap.error?.toString()
                      : null;
                  final versions = gdVersionsForReader(
                    rolDocumental,
                    doc,
                    verSnap.data ?? const <VersionDoc>[],
                  );
                  final currentVersion = _resolveCurrentVersion(doc, versions);
                  return isWeb
                      ? _buildWebLayout(
                          doc,
                          currentVersion,
                          versions,
                          rolDocumental,
                          nombreActor,
                          versionsLoading:
                              verSnap.connectionState ==
                                  ConnectionState.waiting &&
                              !verSnap.hasData,
                          versionsError: versionsError,
                        )
                      : _buildMobileLayout(
                          doc,
                          currentVersion,
                          versions,
                          rolDocumental,
                          nombreActor,
                          versionsLoading:
                              verSnap.connectionState ==
                                  ConnectionState.waiting &&
                              !verSnap.hasData,
                          versionsError: versionsError,
                        );
                },
              );
            },
          ),
        );
      },
    );
  }

  Stream<DocumentoDoc?> _dbStreamDoc() {
    return FirebaseFirestore.instance
        .collection('TBL_DOCUMENTOS')
        .doc(widget.docId)
        .snapshots()
        .map((s) => s.exists ? DocumentoDoc.fromMap(s.id, s.data()!) : null);
  }

  String? _resolveNombreActor(Map<String, dynamic>? userData) {
    if (userData == null) return null;
    final nombres = (userData['nombres'] ?? userData['primerNombre'] ?? '')
        .toString()
        .trim();
    return nombres.isNotEmpty ? nombres : null;
  }

  String? _resolveRolDocumental(
    Map<String, dynamic>? userData,
    String empresaId,
  ) => resolveGdDocumentalRole(userData, empresaId);

  VersionDoc? _resolveCurrentVersion(
    DocumentoDoc doc,
    List<VersionDoc> versions,
  ) {
    if (versions.isEmpty) return null;
    if (doc.versionVigenteId != null &&
        doc.versionVigenteId!.isNotEmpty &&
        doc.estado == GdEstado.vigente) {
      for (final version in versions) {
        if (version.versionId == doc.versionVigenteId) return version;
      }
    }
    for (final version in versions) {
      if (version.etiqueta == doc.versionActual) return version;
    }
    return versions.last;
  }

  VersionDoc? _resolvePreviewVersion(
    DocumentoDoc doc,
    List<VersionDoc> versions,
    VersionDoc? currentVersion,
  ) {
    final preferred = currentVersion ?? _resolveCurrentVersion(doc, versions);
    if (preferred != null &&
        ((preferred.urlPdf != null && preferred.urlPdf!.trim().isNotEmpty) ||
            (preferred.pathPdf != null &&
                preferred.pathPdf!.trim().isNotEmpty))) {
      return preferred;
    }

    for (final version in versions) {
      if (version.etiqueta == doc.versionActual &&
          ((version.urlPdf != null && version.urlPdf!.trim().isNotEmpty) ||
              (version.pathPdf != null &&
                  version.pathPdf!.trim().isNotEmpty))) {
        return version;
      }
    }

    for (final version in versions) {
      if ((version.urlPdf != null && version.urlPdf!.trim().isNotEmpty) ||
          (version.pathPdf != null && version.pathPdf!.trim().isNotEmpty)) {
        return version;
      }
    }

    return preferred;
  }

  Future<Uint8List> _loadPdfBytes(String url) async {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw Exception('No se pudo descargar el PDF (${response.statusCode}).');
    }
    return response.bodyBytes;
  }

  Future<Uint8List> _resolvePreviewPdfFuture(String url) {
    if (_previewPdfUrl != url || _previewPdfFuture == null) {
      _previewPdfUrl = url;
      _previewPdfFuture = _loadPdfBytes(url);
    }
    return _previewPdfFuture!;
  }

  Widget _buildWebLayout(
    DocumentoDoc doc,
    VersionDoc? currentVersion,
    List<VersionDoc> versions,
    String? rolDocumental,
    String? nombreActor, {
    bool versionsLoading = false,
    String? versionsError,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 6,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMainInfoCard(doc, rolDocumental),
                const SizedBox(height: 24),
                _buildPreviewSection(
                  doc,
                  currentVersion,
                  versions,
                  rolDocumental,
                  nombreActor,
                  versionsLoading: versionsLoading,
                  versionsError: versionsError,
                ),
                const SizedBox(height: 24),
                _buildRelatedCorrespondence(doc),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 4,
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(left: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Column(
              children: [
                TabBar(
                  controller: _tabController,
                  labelColor: GdPalette.accent,
                  unselectedLabelColor: GdPalette.muted,
                  indicatorColor: GdPalette.accent,
                  labelStyle: const TextStyle(
                    fontFamily: kArial,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                  tabs: const [
                    Tab(text: 'ACCIONES'),
                    Tab(text: 'VERSIONES'),
                    Tab(text: 'HISTORIAL'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildActionsTab(
                        doc,
                        currentVersion,
                        rolDocumental,
                        nombreActor,
                      ),
                      _buildVersionsTab(versions),
                      _buildHistoryTab(doc),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileLayout(
    DocumentoDoc doc,
    VersionDoc? currentVersion,
    List<VersionDoc> versions,
    String? rolDocumental,
    String? nombreActor, {
    bool versionsLoading = false,
    String? versionsError,
  }) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildMainInfoCard(doc, rolDocumental),
                const SizedBox(height: 16),
                _buildPreviewSection(
                  doc,
                  currentVersion,
                  versions,
                  rolDocumental,
                  nombreActor,
                  versionsLoading: versionsLoading,
                  versionsError: versionsError,
                ),
                const SizedBox(height: 16),
                _buildRelatedCorrespondence(doc),
                const SizedBox(height: 24),
                const GdSectionHeader(title: 'Trazabilidad y Control'),
                TabBar(
                  controller: _tabController,
                  labelColor: GdPalette.accent,
                  unselectedLabelColor: GdPalette.muted,
                  indicatorColor: GdPalette.accent,
                  tabs: const [
                    Tab(icon: Icon(Icons.bolt, size: 20)),
                    Tab(icon: Icon(Icons.layers, size: 20)),
                    Tab(icon: Icon(Icons.history, size: 20)),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 400,
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildActionsTab(
                        doc,
                        currentVersion,
                        rolDocumental,
                        nombreActor,
                      ),
                      _buildVersionsTab(versions),
                      _buildHistoryTab(doc),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMainInfoCard(DocumentoDoc doc, String? rolDocumental) {
    return ModuleCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GdStatusBadge(
                estado: doc.estado,
                isVigente: doc.estado == GdEstado.vigente,
              ),
              const Spacer(),
              Text(
                'V. Actual: ${doc.versionActual}',
                style: const TextStyle(
                  fontFamily: kArial,
                  fontWeight: FontWeight.w900,
                  color: GdPalette.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            doc.titulo,
            style: const TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w900,
              fontSize: 22,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          if (doc.descripcion != null)
            Text(
              doc.descripcion!,
              style: const TextStyle(
                fontFamily: kArial,
                fontSize: 14,
                color: Color(0xFF64748B),
              ),
            ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 20),
          Wrap(
            spacing: 32,
            runSpacing: 16,
            children: [
              _buildInfoItem('Codigo', doc.codigo),
              _buildInfoItem('Categoria', doc.categoria ?? '-'),
              if ((doc.area ?? '').trim().isNotEmpty)
                _buildInfoItem('Área', doc.area!),
              if ((doc.carpeta ?? '').trim().isNotEmpty)
                _buildInfoItem('Carpeta', doc.carpeta!),
              if ((doc.codigoExterno ?? '').trim().isNotEmpty)
                _buildInfoItem('Código externo / número', doc.codigoExterno!),
              if ((doc.alias ?? '').trim().isNotEmpty)
                _buildInfoItem('Alias o concepto', doc.alias!),
              if (doc.palabrasClave.isNotEmpty)
                _buildInfoItem('Palabras clave', doc.palabrasClave.join(', ')),
              _buildUserInfoItem('Creado por', doc.creadoPor),
              if (doc.updatedAt != null)
                _buildInfoItem(
                  'Actualizado',
                  DateFormat(
                    'dd/MM/yyyy HH:mm',
                  ).format(doc.updatedAt!.toDate()),
                ),
            ],
          ),
          if (rolDocumental != null &&
              gdIsInstitutionalFormat(doc.categoria)) ...[
            const SizedBox(height: 18),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _loadingAction
                      ? null
                      : () => _downloadFormatTemplate(doc),
                  icon: const Icon(Icons.table_view_outlined, size: 18),
                  label: const Text('PLANTILLA EXCEL'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _loadingAction
                      ? null
                      : () => _downloadFormatTemplate(doc, word: true),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('PLANTILLA WORD'),
                ),
                if (doc.estado == GdEstado.borrador)
                  const Text(
                    'Traen el encabezado institucional. En Excel puedes elegir varias hojas y combinar celdas. En Word el encabezado se repite en cada página. Arma el formato y súbelo con «Subir archivo».',
                    style: TextStyle(
                      fontFamily: kArial,
                      fontSize: 12,
                      color: GdPalette.muted,
                    ),
                  ),
              ],
            ),
          ],
          if (GdRoles.puedeEjecutar('subir_pdf', rolDocumental) &&
              (doc.creadoPor == widget.userId ||
                  rolDocumental == GdRoles.adminDoc ||
                  rolDocumental == GdRoles.desarrollador) &&
              gdSectionForCategory(doc.categoria) !=
                  GdLibrarySection.formatos) ...[
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _EditLibraryMetadataDialog(
                  document: doc,
                  service: _service,
                  empresaId: widget.empresaId,
                  actorId: widget.userId,
                  rolDocumental: rolDocumental!,
                ),
              ),
              icon: const Icon(Icons.edit_note_outlined, size: 18),
              label: const Text('EDITAR CLASIFICACIÓN'),
            ),
          ],
          if (doc.aprobadoPor != null) ...[
            const SizedBox(height: 20),
            _buildApprovalSeal(doc),
          ],
        ],
      ),
    );
  }

  Widget _buildApprovalSeal(DocumentoDoc doc) {
    final approvedAt = doc.aprobadoEn == null
        ? 'Fecha disponible en el historial'
        : DateFormat('dd/MM/yyyy HH:mm').format(doc.aprobadoEn!.toDate());
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: Color(0xFF059669),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.verified_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gdIsInstitutionalFormat(doc.categoria)
                      ? 'FORMATO VALIDADO POR CALIDAD'
                      : 'APROBADO POR CALIDAD',
                  style: TextStyle(
                    fontFamily: kArial,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: Color(0xFF047857),
                  ),
                ),
                const SizedBox(height: 3),
                UserNameText(
                  doc.aprobadoPor!,
                  style: const TextStyle(
                    fontFamily: kArial,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: GdPalette.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  approvedAt,
                  style: const TextStyle(
                    fontFamily: kArial,
                    fontSize: 11,
                    color: GdPalette.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.lock_outline_rounded, color: Color(0xFF059669)),
        ],
      ),
    );
  }

  Widget _buildRelatedCorrespondence(DocumentoDoc doc) {
    return ModuleCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFE7F4F5),
                foregroundColor: GdPalette.accent,
                child: Icon(Icons.hub_outlined),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Correspondencia relacionada',
                      style: TextStyle(
                        fontFamily: kArial,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      'Expedientes donde esta versión fue consultada o usada como soporte.',
                      style: TextStyle(
                        fontFamily: kArial,
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          StreamBuilder<List<GdDocumentoVinculado>>(
            stream: _collaborationService.streamVinculosDocumento(
              empresaId: widget.empresaId,
              documentoId: doc.docId,
            ),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  'No fue posible cargar las relaciones: ${snapshot.error}',
                  style: const TextStyle(fontFamily: kArial),
                );
              }
              if (!snapshot.hasData) {
                return const LinearProgressIndicator();
              }
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Este documento todavía no está vinculado a correspondencia.',
                    style: TextStyle(
                      fontFamily: kArial,
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                );
              }
              return Column(
                children: rows.map((row) {
                  final support = row.tipo == 'soporte_respuesta';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: support
                          ? const Color(0xFFE8F5EC)
                          : const Color(0xFFE7F4F5),
                      foregroundColor: support
                          ? const Color(0xFF15803D)
                          : GdPalette.accent,
                      child: Icon(
                        support
                            ? Icons.attach_email_outlined
                            : Icons.link_outlined,
                      ),
                    ),
                    title: Text(
                      '${row.radicado} · ${row.asunto}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: kArial,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      '${row.version} · ${support ? 'Soporte de respuesta' : 'Referencia de expediente'}',
                      style: const TextStyle(fontFamily: kArial, fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GdCorrespondenciaScreen(
                          userId: widget.userId,
                          empresaId: widget.empresaId,
                          initialExpedienteId: row.expedienteId,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontFamily: kArial,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            color: Color(0xFF94A3B8),
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontFamily: kArial,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  /// Igual que [_buildInfoItem] pero resuelve nombre real cuando el valor
  /// es una cédula (p. ej. 'Creado por').
  Widget _buildUserInfoItem(String label, String userId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontFamily: kArial,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            color: Color(0xFF94A3B8),
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 4),
        UserNameText(
          userId,
          style: const TextStyle(
            fontFamily: kArial,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewSection(
    DocumentoDoc doc,
    VersionDoc? currentVersion,
    List<VersionDoc> versions,
    String? rolDocumental,
    String? nombreActor, {
    bool versionsLoading = false,
    String? versionsError,
  }) {
    final previewVersion = _resolvePreviewVersion(
      doc,
      versions,
      currentVersion,
    );
    final puedeSubir =
        previewVersion != null &&
        (previewVersion.estado == GdEstado.borrador ||
            previewVersion.estado == GdEstado.observado) &&
        GdRoles.puedeEjecutar('subir_pdf', rolDocumental);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GdSectionHeader(
          title: 'Vista Previa del Documento',
          trailing: _buildPreviewTrailing(
            previewVersion,
            puedeSubir,
            rolDocumental,
            nombreActor,
          ),
        ),
        Stack(
          children: [
            Container(
              height: 500,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: versionsLoading
                  ? const Center(child: CircularProgressIndicator())
                  : versionsError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 48,
                              color: Colors.redAccent,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No se pudo cargar la versión del documento',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: kArial,
                                color: Color(0xFF0F172A),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              versionsError,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: kArial,
                                color: Color(0xFF64748B),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : previewVersion == null
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.layers_clear_outlined,
                            size: 48,
                            color: Color(0xFF94A3B8),
                          ),
                          SizedBox(height: 16),
                          Text(
                            'No se encontró una versión activa para este documento',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: kArial,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    )
                  : previewVersion.urlPdf == null
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.file_upload_outlined,
                            size: 48,
                            color: Color(0xFF94A3B8),
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Aun no se ha subido el archivo',
                            style: TextStyle(
                              fontFamily: kArial,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _isPdf(previewVersion)
                  ? buildGdPdfPreview(
                      url: previewVersion.urlPdf!,
                      pdfFuture: _resolvePreviewPdfFuture(
                        previewVersion.urlPdf!,
                      ),
                      fileName:
                          previewVersion.nombreArchivo ??
                          '${previewVersion.etiqueta}.pdf',
                    )
                  : tieneVistaPreviaOffice(previewVersion.nombreArchivo)
                  ? OfficePreview(
                      url: previewVersion.urlPdf!,
                      nombreArchivo: previewVersion.nombreArchivo ?? '',
                      onDownload: () => _downloadVersion(previewVersion),
                    )
                  : _buildOfficePreview(previewVersion),
            ),
            if (previewVersion != null)
              Positioned.fill(
                child: _buildWatermarkOverlay(previewVersion.estado),
              ),
          ],
        ),
      ],
    );
  }

  Widget? _buildPreviewTrailing(
    VersionDoc? currentVersion,
    bool puedeSubir,
    String? rolDocumental,
    String? nombreActor,
  ) {
    final hasLink = currentVersion?.urlPdf != null;
    if (!hasLink && !puedeSubir) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLink)
          TextButton.icon(
            onPressed: _loadingAction
                ? null
                : () => _downloadVersion(currentVersion!),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(
              _isPdf(currentVersion) ? 'Abrir PDF' : 'Descargar archivo',
              style: const TextStyle(
                fontFamily: kArial,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (hasLink && puedeSubir) const SizedBox(width: 4),
        if (puedeSubir)
          _buildUploadButton(
            currentVersion,
            rolDocumental,
            nombreActor,
            hasLink,
          ),
      ],
    );
  }

  bool _isPdf(VersionDoc? version) {
    return (version?.nombreArchivo ?? '').toLowerCase().endsWith('.pdf');
  }

  Widget _buildOfficePreview(VersionDoc version) {
    final name = version.nombreArchivo ?? 'Documento adjunto';
    final extension = name.contains('.')
        ? name.split('.').last.toUpperCase()
        : 'ARCHIVO';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: GdPalette.accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.file_present_rounded,
                size: 58,
                color: GdPalette.accent,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: kArial,
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: GdPalette.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$extension no tiene vista previa. Descárgalo para consultar su contenido.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: kArial,
                fontSize: 13,
                color: GdPalette.muted,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: version.urlPdf == null
                  ? null
                  : () => _downloadVersion(version),
              icon: const Icon(Icons.download_rounded),
              label: const Text('DESCARGAR ARCHIVO'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUploadButton(
    VersionDoc? currentVersion,
    String? rolDocumental,
    String? nombreActor,
    bool isReplace,
  ) {
    return TextButton.icon(
      onPressed: currentVersion == null
          ? null
          : () async {
              await _pickAndUploadDocument(
                currentVersion,
                rolDocumental,
                nombreActor,
              );
            },
      icon: const Icon(Icons.upload_file, size: 16),
      label: Text(
        isReplace ? 'Reemplazar archivo' : 'Subir archivo',
        style: const TextStyle(fontFamily: kArial, fontWeight: FontWeight.w800),
      ),
    );
  }

  Future<void> _pickAndUploadDocument(
    VersionDoc currentVersion,
    String? rolDocumental,
    String? nombreActor,
  ) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx', 'xls', 'xlsx'],
      withData: true,
    );

    final file = result?.files.isNotEmpty == true ? result!.files.single : null;
    if (file != null && file.bytes != null) {
      final bytes = file.bytes!;
      final nombre = file.name;

      await _handleAction(
        () => _service.subirPdf(
          docId: widget.docId,
          versionId: currentVersion.versionId,
          empresaId: widget.empresaId,
          numeroVersion: currentVersion.numero,
          bytes: bytes,
          nombre: nombre,
          actorId: widget.userId,
          rolDocumental: rolDocumental!,
          nombreActor: nombreActor,
        ),
      );
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se seleccionó ningún archivo o hubo un error al leerlo.',
          ),
        ),
      );
    }
  }

  Widget _buildWatermarkOverlay(GdEstado estado) {
    if (estado == GdEstado.vigente) return const SizedBox.shrink();
    return IgnorePointer(
      child: Center(
        child: RotationTransition(
          turns: const AlwaysStoppedAnimation(-45 / 360),
          child: Text(
            estado.etiqueta.toUpperCase(),
            style: TextStyle(
              fontFamily: kArial,
              fontSize: 60,
              fontWeight: FontWeight.w900,
              color: Colors.black.withValues(alpha: 0.05),
              letterSpacing: 10,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionsTab(
    DocumentoDoc doc,
    VersionDoc? currentVersion,
    String? rolDocumental,
    String? nombreActor,
  ) {
    final currentVersionId = currentVersion?.versionId;
    final formatoInstitucional = gdIsInstitutionalFormat(doc.categoria);
    // Contrato y normograma: documentos que ya existen, sin flujo.
    final esConsulta = gdIsReferenceDocument(doc.categoria);
    final puedeEnviar =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('enviar_revision', rolDocumental);
    final puedeObservar =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('observar', rolDocumental);
    final puedeReenviar =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('reenviar', rolDocumental);
    final puedeAprobar =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('aprobar', rolDocumental);
    final puedeValidarFormato =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('validar_formato', rolDocumental);
    final puedeFirmar =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('firmar', rolDocumental);
    final puedeMarcarVigente =
        currentVersionId != null &&
        GdRoles.puedeEjecutar('marcar_vigente', rolDocumental);
    final puedeNuevaVersion = GdRoles.puedeEjecutar(
      'nueva_version',
      rolDocumental,
    );
    final puedeEliminar = GdRoles.puedeEjecutar(
      'eliminar_documento',
      rolDocumental,
    );
    final puedePublicarConsulta =
        esConsulta &&
        currentVersionId != null &&
        doc.estado != GdEstado.vigente &&
        GdRoles.puedeEjecutar('subir_pdf', rolDocumental);
    final puedeReemplazarConsulta =
        esConsulta && doc.estado == GdEstado.vigente && puedeNuevaVersion;

    if (esConsulta) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          _buildStatusTimeline(doc.estado, consulta: true),
          const SizedBox(height: 32),
          const Text(
            'ACCIONES DISPONIBLES',
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: Color(0xFF94A3B8),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 16),
          if (puedePublicarConsulta)
            _buildActionButton(
              label: 'PUBLICAR PARA CONSULTA',
              icon: Icons.public,
              color: GdPalette.accent,
              onPressed: () => _handleAction(
                () => _service.publicarDocumentoConsulta(
                  docId: doc.docId,
                  versionId: currentVersionId,
                  empresaId: widget.empresaId,
                  actorId: widget.userId,
                  rolDocumental: rolDocumental!,
                  nombreActor: nombreActor,
                ),
              ),
            ),
          if (puedeReemplazarConsulta)
            _buildActionButton(
              label: 'REEMPLAZAR ARCHIVO',
              icon: Icons.upload_file,
              onPressed: () => _pickAndReplaceReferenceFile(
                doc,
                rolDocumental!,
                nombreActor,
              ),
            ),
          if (puedeEliminar) ...[
            if (puedePublicarConsulta || puedeReemplazarConsulta)
              const SizedBox(height: 16),
            _buildActionButton(
              label: 'ELIMINAR DOCUMENTO',
              icon: Icons.delete_forever,
              color: Colors.redAccent,
              onPressed: () => _confirmDeleteDocument(doc, rolDocumental!),
            ),
          ],
          if (rolDocumental == null ||
              (!puedePublicarConsulta &&
                  !puedeReemplazarConsulta &&
                  !puedeEliminar))
            _buildLimitedActionsCard(rolDocumental),
          const SizedBox(height: 40),
          _buildHelpCard(consulta: true),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _buildStatusTimeline(
          doc.estado,
          formatoInstitucional:
              formatoInstitucional &&
              doc.estado != GdEstado.aprobado &&
              doc.estado != GdEstado.firmado,
        ),
        const SizedBox(height: 32),
        const Text(
          'ACCIONES DISPONIBLES',
          style: TextStyle(
            fontFamily: kArial,
            fontWeight: FontWeight.w900,
            fontSize: 12,
            color: Color(0xFF94A3B8),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 16),
        if (doc.estado == GdEstado.borrador && puedeEnviar)
          _buildActionButton(
            label: 'ENVIAR A REVISIÓN',
            icon: Icons.send,
            onPressed: () => _handleAction(
              () => _service.enviarARevision(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (doc.estado == GdEstado.en_revision &&
            formatoInstitucional &&
            puedeValidarFormato)
          _buildActionButton(
            label: 'VALIDAR FORMATO',
            icon: Icons.verified,
            color: const Color(0xFF10B981),
            onPressed: () => _handleAction(
              () => _service.validarFormatoInstitucional(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (doc.estado == GdEstado.en_revision &&
            !formatoInstitucional &&
            puedeAprobar)
          _buildActionButton(
            label: 'APROBAR REVISIÓN',
            icon: Icons.verified,
            color: const Color(0xFF10B981),
            onPressed: () => _handleAction(
              () => _service.aprobar(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (doc.estado == GdEstado.en_revision &&
            (formatoInstitucional ? puedeValidarFormato : puedeAprobar) &&
            puedeObservar)
          const SizedBox(height: 16),
        if (doc.estado == GdEstado.en_revision && puedeObservar)
          _buildActionButton(
            label: 'OBSERVAR / RECHAZAR',
            icon: Icons.rule,
            color: const Color(0xFFF59E0B),
            onPressed: () => _showObservationDialog(
              doc,
              currentVersionId,
              rolDocumental!,
              nombreActor,
            ),
          ),
        if (doc.estado == GdEstado.observado &&
            currentVersion != null &&
            GdRoles.puedeEjecutar('subir_pdf', rolDocumental))
          _buildActionButton(
            label: 'SUBIR ARCHIVO CORREGIDO',
            icon: Icons.upload_file,
            color: const Color(0xFFF59E0B),
            onPressed: () => _pickAndUploadDocument(
              currentVersion,
              rolDocumental!,
              nombreActor,
            ),
          ),
        if (doc.estado == GdEstado.observado &&
            currentVersion != null &&
            GdRoles.puedeEjecutar('subir_pdf', rolDocumental) &&
            puedeReenviar)
          const SizedBox(height: 12),
        if (doc.estado == GdEstado.observado && puedeReenviar)
          _buildActionButton(
            label: 'REENVIAR A REVISIÓN',
            icon: Icons.refresh,
            onPressed: () => _handleAction(
              () => _service.reenviar(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (doc.estado == GdEstado.aprobado && puedeFirmar)
          _buildActionButton(
            label: 'FIRMAR INTERNAMENTE',
            icon: Icons.draw,
            color: const Color(0xFF10B981),
            onPressed: () async {
              final firmaId = await elegirFirmaDocumento(context, empresaId: widget.empresaId,
                userId: widget.userId, service: _service, titulo: 'Firmar internamente');
              if (firmaId == null || !mounted) return;
              await _handleAction(() => _service.firmar(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
                firmaId: firmaId,
              ));
            },
          ),
        if (doc.estado == GdEstado.firmado && puedeMarcarVigente)
          _buildActionButton(
            label: 'MARCAR COMO VIGENTE',
            icon: Icons.public,
            color: GdPalette.accent,
            onPressed: () => _handleAction(
              () => _service.marcarVigente(
                docId: doc.docId,
                versionId: currentVersionId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (doc.estado == GdEstado.vigente && puedeNuevaVersion)
          _buildActionButton(
            label: 'INICIAR NUEVA VERSIÓN',
            icon: Icons.add_to_photos,
            onPressed: () => _handleAction(
              () => _service.iniciarNuevaVersion(
                docId: doc.docId,
                empresaId: widget.empresaId,
                actorId: widget.userId,
                rolDocumental: rolDocumental!,
                nombreActor: nombreActor,
              ),
            ),
          ),
        if (puedeEliminar) ...[
          if (doc.estado == GdEstado.vigente && puedeNuevaVersion)
            const SizedBox(height: 16),
          _buildActionButton(
            label: 'ELIMINAR DOCUMENTO',
            icon: Icons.delete_forever,
            color: Colors.redAccent,
            onPressed: () => _confirmDeleteDocument(doc, rolDocumental!),
          ),
        ],
        if (rolDocumental == null ||
            (!puedeEnviar &&
                !puedeAprobar &&
                !puedeValidarFormato &&
                !puedeObservar &&
                !puedeReenviar &&
                !puedeFirmar &&
                !puedeMarcarVigente &&
                !puedeNuevaVersion &&
                !puedeEliminar))
          _buildLimitedActionsCard(rolDocumental),
        const SizedBox(height: 40),
        _buildHelpCard(),
      ],
    );
  }

  Widget _buildLimitedActionsCard(String? rolDocumental) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.lock_person_outlined,
            color: const Color(0xFF94A3B8).withValues(alpha: 0.5),
            size: 32,
          ),
          const SizedBox(height: 12),
          const Text(
            'Acciones Limitadas',
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            rolDocumental == null
                ? 'No tienes un rol asignado para esta empresa. Contacta al administrador para habilitar tus permisos.'
                : 'Tu rol actual (${rolDocumental.toUpperCase()}) no tiene acciones permitidas para el estado actual del documento.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 13,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  /// Consulta: el archivo nuevo entra como versión vigente en el acto.
  Future<void> _pickAndReplaceReferenceFile(
    DocumentoDoc doc,
    String rolDocumental,
    String? nombreActor,
  ) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx', 'xls', 'xlsx'],
      withData: true,
    );
    final file = result?.files.isNotEmpty == true ? result!.files.single : null;
    if (file == null || file.bytes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se seleccionó ningún archivo o hubo un error al leerlo.',
          ),
        ),
      );
      return;
    }
    await _handleAction(
      () => _service.iniciarNuevaVersion(
        docId: doc.docId,
        empresaId: widget.empresaId,
        actorId: widget.userId,
        rolDocumental: rolDocumental,
        nombreActor: nombreActor,
        pdfBytes: file.bytes,
        pdfNombre: file.name,
      ),
    );
  }

  Widget _buildStatusTimeline(
    GdEstado estadoActual, {
    bool formatoInstitucional = false,
    bool consulta = false,
  }) {
    final pasos = consulta
        ? [
            {'estado': GdEstado.borrador, 'label': 'Cargado'},
            {'estado': GdEstado.vigente, 'label': 'Publicado'},
          ]
        : formatoInstitucional
        ? [
            {'estado': GdEstado.borrador, 'label': 'Creación'},
            {'estado': GdEstado.en_revision, 'label': 'Revisión'},
            {'estado': GdEstado.vigente, 'label': 'Validado'},
          ]
        : [
            {'estado': GdEstado.borrador, 'label': 'Creación'},
            {'estado': GdEstado.en_revision, 'label': 'Revisión'},
            {'estado': GdEstado.aprobado, 'label': 'Aprobación'},
            {'estado': GdEstado.firmado, 'label': 'Firma'},
            {'estado': GdEstado.vigente, 'label': 'Vigencia'},
          ];

    int indiceActual = pasos.indexWhere((p) => p['estado'] == estadoActual);
    if (estadoActual == GdEstado.observado) indiceActual = 1;
    if (estadoActual == GdEstado.obsoleto) indiceActual = pasos.length - 1;
    // Consulta con estado heredado del flujo (en_revision, aprobado...):
    // sigue sin publicar.
    if (consulta && indiceActual < 0) indiceActual = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'FLUJO DE TRABAJO',
          style: TextStyle(
            fontFamily: kArial,
            fontWeight: FontWeight.w900,
            fontSize: 12,
            color: Color(0xFF94A3B8),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: List.generate(pasos.length, (i) {
            final esPasado = i < indiceActual;
            final esHoy = i == indiceActual;
            final esError = esHoy && estadoActual == GdEstado.observado;

            final color = esError
                ? Colors.redAccent
                : (esPasado || esHoy
                      ? GdPalette.accent
                      : const Color(0xFF94A3B8).withValues(alpha: 0.3));

            return Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 2,
                          color: i == 0
                              ? Colors.transparent
                              : (esPasado
                                    ? GdPalette.accent
                                    : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: esHoy ? color : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: color, width: 2),
                        ),
                        child: Center(
                          child: esPasado
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: GdPalette.accent,
                                )
                              : (esHoy && esError
                                    ? const Icon(
                                        Icons.priority_high,
                                        size: 16,
                                        color: Colors.white,
                                      )
                                    : Text(
                                        '${i + 1}',
                                        style: TextStyle(
                                          fontFamily: kArial,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: esHoy ? Colors.white : color,
                                        ),
                                      )),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: 2,
                          color: i == pasos.length - 1
                              ? Colors.transparent
                              : (esPasado && (i + 1 <= indiceActual)
                                    ? GdPalette.accent
                                    : const Color(0xFFE2E8F0)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    pasos[i]['label'] as String,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: kArial,
                      fontSize: 10,
                      fontWeight: esHoy ? FontWeight.w900 : FontWeight.w600,
                      color: esHoy ? color : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    Color? color,
  }) {
    return ElevatedButton.icon(
      onPressed: _loadingAction ? null : onPressed,
      icon: Icon(icon, size: 20),
      label: Text(
        label,
        style: const TextStyle(
          fontFamily: kArial,
          fontWeight: FontWeight.w900,
          fontSize: 13,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: color ?? GdPalette.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 20),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _buildHelpCard({bool consulta = false}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ayuda de Proceso',
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            consulta
                ? 'Los documentos del contrato y del normograma ya existen fuera de la app: quedan publicados para consulta al cargarlos, sin revisión ni firma. Reemplazar el archivo crea una versión nueva y deja la anterior como obsoleta.'
                : 'Para que un documento sea Vigente, debe pasar por Revision, Aprobacion y Firma. El sistema genera un historial inalterable de cada paso.',
            style: const TextStyle(
              fontFamily: kArial,
              fontSize: 12,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVersionsTab(List<VersionDoc> versions) {
    if (versions.isEmpty) {
      return const Center(
        child: Text(
          'Sin versiones registradas.',
          style: TextStyle(fontFamily: kArial, color: Color(0xFF64748B)),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(24),
      itemCount: versions.length,
      separatorBuilder: (_, index) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final v = versions[i];
        return ModuleCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.etiqueta,
                    style: const TextStyle(
                      fontFamily: kArial,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    v.subidoEn != null
                        ? DateFormat('dd/MM/yyyy').format(v.subidoEn!.toDate())
                        : '-',
                    style: const TextStyle(
                      fontFamily: kArial,
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              GdStatusBadge(estado: v.estado, isVigente: v.esVigente),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHistoryTab(DocumentoDoc doc) {
    return StreamBuilder<List<FlujoEventoDoc>>(
      stream: _service.streamHistorial(doc.docId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No se pudo cargar el historial: ${snapshot.error}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: kArial),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final events = snapshot.data!;
        return ListView.builder(
          padding: const EdgeInsets.all(24),
          itemCount: events.length,
          itemBuilder: (_, i) {
            final e = events[i];
            return GdTimelineItem(
              title: GdAccionX.deString(e.accion).descripcion,
              actor: e.nombreActor ?? e.realizadoPor,
              date: e.realizadoEn != null
                  ? DateFormat(
                      'dd/MM/yyyy HH:mm',
                    ).format(e.realizadoEn!.toDate())
                  : '-',
              comment: e.observacion,
              isFirst: i == 0,
              isLast: i == events.length - 1,
              accion: GdAccionX.deString(e.accion),
            );
          },
        );
      },
    );
  }

  /// La copia descargada refleja la validación registrada de esta versión.
  Future<void> _downloadVersion(VersionDoc version) async {
    if (_loadingAction) return;
    await _handleAction(() async {
      if (_isPdf(version)) {
        await _launchURL(version.urlPdf!);
        return;
      }
      final (bytes, nombre) = await _service.descargarArchivoVersion(
        docId: widget.docId,
        versionId: version.versionId,
        empresaId: widget.empresaId,
        actorId: widget.userId,
      );
      final punto = nombre.lastIndexOf('.');
      final extension = punto < 0
          ? ''
          : nombre.substring(punto + 1).toLowerCase();
      await FileSaver.instance.saveFile(
        name: punto < 0 ? nombre : nombre.substring(0, punto),
        bytes: bytes,
        fileExtension: extension,
        mimeType: extension == 'docx'
            ? MimeType.microsoftWord
            : extension == 'xlsx'
            ? MimeType.microsoftExcel
            : MimeType.other,
      );
    });
  }

  /// Plantilla con el encabezado de la empresa para preparar el formato.
  Future<void> _downloadFormatTemplate(
    DocumentoDoc doc, {
    bool word = false,
  }) async {
    final cantidadHojas = word ? 1 : await gdElegirCantidadHojas(context);
    if (!mounted || cantidadHojas == null) return;
    await _handleAction(() async {
      final (bytes, fileName) = await _service.generarPlantillaFormato(
        docId: doc.docId,
        empresaId: widget.empresaId,
        word: word,
        cantidadHojas: cantidadHojas,
      );
      final extension = word ? 'docx' : 'xlsx';
      await FileSaver.instance.saveFile(
        name: fileName.replaceAll(RegExp('\\.$extension\$'), ''),
        bytes: bytes,
        fileExtension: extension,
        mimeType: word ? MimeType.microsoftWord : MimeType.microsoftExcel,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Plantilla descargada: $fileName')),
      );
    });
  }

  Future<void> _handleAction(Future<void> Function() action) async {
    setState(() => _loadingAction = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _loadingAction = false);
    }
  }

  void _showObservationDialog(
    DocumentoDoc doc,
    String versionId,
    String rolDocumental,
    String? nombreActor,
  ) {
    final controller = TextEditingController();
    final focusNode = FocusNode();

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final obs = controller.text.trim();
          return AlertDialog(
            title: const Text(
              'Observaciones / Rechazo',
              style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w900),
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'El creador del documento recibirá esta observación para corregir y reenviar.',
                    style: TextStyle(
                      fontFamily: kArial,
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    focusNode: focusNode,
                    autofocus: true,
                    minLines: 4,
                    maxLines: 6,
                    enableInteractiveSelection: true,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      hintText:
                          'Escriba el motivo del rechazo u observaciones...',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: obs.isEmpty
                    ? null
                    : () {
                        final finalObs = controller.text.trim();
                        if (finalObs.isEmpty) return;
                        Navigator.pop(dialogCtx);
                        _handleAction(
                          () => _service.observar(
                            docId: doc.docId,
                            versionId: versionId,
                            empresaId: widget.empresaId,
                            actorId: widget.userId,
                            rolDocumental: rolDocumental,
                            observacion: finalObs,
                            nombreActor: nombreActor,
                            creadoPorHint: doc.creadoPor,
                            tituloHint: doc.titulo,
                            codigoHint: doc.codigo,
                          ),
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                ),
                child: const Text('Enviar Observaciones'),
              ),
            ],
          );
        },
      ),
    ).then((_) {
      focusNode.dispose();
      controller.dispose();
    });
  }

  Future<void> _confirmDeleteDocument(
    DocumentoDoc doc,
    String rolDocumental,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Eliminar documento',
          style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w900),
        ),
        content: Text(
          'Se eliminará "${doc.titulo}" junto con todas sus versiones, historial y archivo. Esta acción no se puede deshacer.',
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

    await _handleAction(() async {
      final messenger = ScaffoldMessenger.of(context);
      await _service.eliminarDocumento(
        docId: doc.docId,
        empresaId: widget.empresaId,
        actorId: widget.userId,
        rolDocumental: rolDocumental,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Documento eliminado correctamente.')),
      );
      Navigator.of(context).pop();
    });
  }

  Future<void> _launchURL(String url) async {
    if (!await launchUrl(Uri.parse(url))) {
      throw Exception('Could not launch $url');
    }
  }
}
