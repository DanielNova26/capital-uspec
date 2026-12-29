// lib/gestion_documental/gd_firmas_screen.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:signature/signature.dart';
import 'package:file_picker/file_picker.dart';
import '../widgets/internal_module_layout.dart';
import 'gd_models.dart';
import 'gd_service.dart';
import 'widgets/gd_ui_widgets.dart';

class GdFirmasScreen extends StatefulWidget {
  final String empresaId;
  final String userId;
  final GdService? service;

  const GdFirmasScreen({
    super.key,
    required this.empresaId,
    required this.userId,
    this.service,
  });

  @override
  State<GdFirmasScreen> createState() => _GdFirmasScreenState();
}

class _GdFirmasScreenState extends State<GdFirmasScreen> {
  late final _service = widget.service ?? GdService();
  final _nameController = TextEditingController();
  final _cargoController = TextEditingController();
  final _aliasController = TextEditingController();
  final _aliasFocus = FocusNode();
  bool _capturando = true;
  bool _inicializada = false;

  final _signatureController = SignatureController(
    penStrokeWidth: 3,
    penColor: const Color(0xFF0F172A),
    exportBackgroundColor: Colors.white,
  );

  bool _loading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _cargoController.dispose();
    _aliasController.dispose();
    _aliasFocus.dispose();
    _signatureController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWeb =
        width >= 900 && MediaQuery.textScalerOf(context).scale(1) < 1.6;

    return InternalModuleLayout(
      userId: widget.userId,
      empresaId: widget.empresaId,
      title: 'Identidad Digital',
      subtitle: 'Configuración de firma y datos para documentos oficiales',
      accentColor: GdPalette.accent,
      child: StreamBuilder<FirmaUsuarioDoc?>(
        stream: _service.streamFirmaUsuario(
          empresaId: widget.empresaId,
          userId: widget.userId,
        ),
        builder: (context, snapshot) {
          final firma = snapshot.data;
          if (!_inicializada && firma != null) {
            _capturando = firma.opciones.isEmpty;
            _inicializada = true;
          }

          if (firma != null && _nameController.text.isEmpty) {
            _nameController.text = firma.nombre;
            _cargoController.text = firma.cargo ?? '';
          }

          return isWeb ? _buildWebLayout(firma) : _buildMobileLayout(firma);
        },
      ),
    );
  }

  Widget _buildWebLayout(FirmaUsuarioDoc? firma) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(40),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    _buildIdentitySection(),
                    const SizedBox(height: 24),
                    _buildPreviewSection(firma),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                flex: 6,
                child: _buildSignatureCaptureSection(isWeb: true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileLayout(FirmaUsuarioDoc? firma) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildIdentitySection(),
          const SizedBox(height: 20),
          _buildSignatureCaptureSection(isWeb: false),
          const SizedBox(height: 20),
          _buildPreviewSection(firma),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildIdentitySection() {
    return ModuleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DATOS DE IDENTIDAD',
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: Color(0xFF94A3B8),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            readOnly: true,
            decoration: InputDecoration(
              labelText: 'Nombre Completo',
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              prefixIcon: const Icon(
                Icons.person_outline,
                color: Color(0xFF64748B),
              ),
            ),
            style: const TextStyle(fontFamily: kArial, fontSize: 14),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cargoController,
            readOnly: true,
            decoration: InputDecoration(
              labelText: 'Cargo / Posición',
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              prefixIcon: const Icon(
                Icons.badge_outlined,
                color: Color(0xFF64748B),
              ),
            ),
            style: const TextStyle(fontFamily: kArial, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildSignatureCaptureSection({required bool isWeb}) {
    if (!_capturando) {
      return ModuleCard(
        child: OutlinedButton.icon(
          onPressed: _loading
              ? null
              : () {
                  setState(() => _capturando = true);
                  _aliasFocus.requestFocus();
                },
          icon: const Icon(Icons.add),
          label: const Text('Agregar otra firma'),
        ),
      );
    }
    return ModuleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'AGREGAR FIRMA',
            style: TextStyle(
              fontFamily: kArial,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: Color(0xFF94A3B8),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _aliasController,
            focusNode: _aliasFocus,
            enabled: !_loading,
            maxLength: 60,
            decoration: const InputDecoration(
              labelText: 'Nombre de la firma',
              hintText: 'Ej.: Firma completa o iniciales',
              helperText: 'Se agrega a tus firmas guardadas.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          Stack(
            children: [
              Container(
                height: isWeb ? 400 : 250,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Signature(
                    controller: _signatureController,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              Positioned(
                bottom: 60,
                left: 40,
                right: 40,
                child: IgnorePointer(
                  child: Column(
                    children: [
                      Container(height: 1, color: const Color(0xFFE2E8F0)),
                      const SizedBox(height: 4),
                      Text(
                        'FIRMAR AQUÍ',
                        style: TextStyle(
                          fontFamily: kArial,
                          fontSize: 10,
                          color: const Color(0xFF94A3B8).withValues(alpha: 0.5),
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildActionBtn(
                label: 'Limpiar',
                icon: Icons.refresh,
                onTap: () => _signatureController.clear(),
              ),
              _buildActionBtn(
                label: 'Subir PNG',
                icon: Icons.upload_file,
                onTap: _pickAndUpload,
              ),
              ElevatedButton.icon(
                onPressed: _loading ? null : _saveSignature,
                icon: const Icon(Icons.save_alt, size: 20),
                label: const Text(
                  'GUARDAR FIRMA',
                  style: TextStyle(
                    fontFamily: kArial,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: GdPalette.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewSection(FirmaUsuarioDoc? firma) {
    final opciones = firma?.opciones ?? const <FirmaOpcionDoc>[];
    return ModuleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'FIRMAS REGISTRADAS',
            style: TextStyle(fontFamily: kArial, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          if (opciones.isEmpty) const Text('Sin firma registrada'),
          for (final opcion in opciones) ...[
            Text(
              opcion.nombre,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Container(
              height: 120,
              margin: const EdgeInsets.only(top: 6, bottom: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFE2E8F0)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _buildFirmaImage(firma!.seleccionar(opcion.id)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFirmaImage(FirmaUsuarioDoc firma) {
    // Priority 2: Blob stored in Firestore — no Storage, no CORS.
    if (firma.firmaBlob != null && firma.firmaBlob!.isNotEmpty) {
      return Image.memory(firma.firmaBlob!, fit: BoxFit.contain);
    }

    // Priority 3: load via download URL (token-based network image).
    if (firma.urlFirma != null && firma.urlFirma!.isNotEmpty) {
      return Image.network(
        firma.urlFirma!,
        fit: BoxFit.contain,
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        errorBuilder: (context2, e, _) => _buildFirmaFallback(firma),
      );
    }

    // Priority 4: full byte-fetch fallback (Storage SDK + HTTP).
    return _buildFirmaFallback(firma);
  }

  Widget _buildFirmaFallback(FirmaUsuarioDoc firma) {
    return FutureBuilder<Uint8List>(
      key: ValueKey('${firma.urlFirma ?? ''}|${firma.pathFirma ?? ''}'),
      future: _service.getFirmaBytes(firma),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        if (snap.hasData) {
          return Image.memory(snap.data!, fit: BoxFit.contain);
        }
        return const Center(
          child: Text(
            'No se pudo cargar la firma.\nIntenta guardarla de nuevo.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: kArial,
              fontSize: 12,
              color: Colors.redAccent,
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionBtn({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: _loading ? null : onTap,
      icon: Icon(icon, size: 18),
      label: Text(
        label.toUpperCase(),
        style: const TextStyle(
          fontFamily: kArial,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF0F172A),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Uint8List _comprimirFirma(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      // Redimensionar a máx 300x150 — suficiente para una firma en PDF
      final resized = img.copyResize(
        decoded,
        width: 300,
        maintainAspect: true,
        interpolation: img.Interpolation.average,
      );
      // Escala de grises reduce tamaño drásticamente
      final gray = img.grayscale(resized);
      return Uint8List.fromList(img.encodePng(gray, level: 9));
    } catch (_) {
      return bytes;
    }
  }

  Future<void> _pickAndUpload() async {
    if (_loading) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png'],
        withData: true,
      );

      if (result != null && result.files.single.bytes != null) {
        final bytes = _comprimirFirma(result.files.single.bytes!);
        await _saveData(firmaBytes: bytes);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al seleccionar archivo: $e')),
        );
      }
    }
  }

  Future<void> _saveSignature() async {
    if (_loading) return;
    Uint8List? bytes;
    if (_signatureController.isNotEmpty) {
      bytes = await _signatureController.toPngBytes();
    }

    if (bytes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Por favor, dibuja tu firma o sube una imagen PNG.'),
        ),
      );
      return;
    }
    await _saveData(firmaBytes: bytes);
  }

  Future<void> _saveData({Uint8List? firmaBytes}) async {
    if (_loading) return;
    final nombre = _nameController.text.trim();

    if (nombre.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El nombre es obligatorio.')),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      await _service.guardarFirmaUsuario(
        empresaId: widget.empresaId,
        userId: widget.userId,
        firmaBytes: firmaBytes == null ? null : _comprimirFirma(firmaBytes),
        nombreFirma: _aliasController.text.trim(),
      );
      if (mounted) {
        setState(() => _capturando = false);
        _aliasController.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Firma agregada correctamente'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
        _signatureController.clear();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
}
