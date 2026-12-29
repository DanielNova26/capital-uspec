// lib/gestion_documental/gd_service.dart
//
// Servicio principal del módulo Gestión Documental.
//
// Colecciones:
//   TBL_DOCUMENTOS            — documento maestro por empresa
//   TBL_DOCUMENTOS_VERSIONES  — versiones de cada documento
//   TBL_DOCUMENTOS_FLUJO      — historial append-only de eventos
//   TBL_FIRMAS_USUARIOS       — perfil de firma interna por usuario+empresa
//
// Storage paths:
//   documentos/{empresaId}/{docId}/v{num}/{ts}_{nombre}.pdf
//   firmas_doc/{empresaId}/{userId}/firma.png
//
// Reglas de transición de estado:
//   borrador     → en_revision   (enviar a revisión)
//   en_revision  → observado     (observar con comentario)
//   en_revision  → aprobado      (aprobar formalmente)
//   observado    → en_revision   (reenviar tras corrección)
//   aprobado     → firmado       (firmar internamente)
//   firmado      → vigente       (marcar vigente — SOLO UNA por documento)
//   vigente      → obsoleto      (automático al marcar nueva vigente)
//
// Regla fuerte: solo una versión puede tener esVigente=true por documento.
//
// Excepción: los documentos de consulta (secciones Contrato y Normograma,
// ver gdIsReferenceDocument) ya existen fuera de la app y nacen vigentes.
// No pasan por revisión ni firma; reemplazar el archivo crea una versión
// nueva que también queda vigente de inmediato.

import 'package:cloud_firestore/cloud_firestore.dart';
// Eliminado import de file_picker.dart
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'gd_models.dart';
import 'gd_firmas_catalogo.dart';
import 'gd_role_access.dart';
import 'gd_formato_plantilla.dart';
import 'gd_formato_plantilla_word.dart';
import 'gd_library_logic.dart';
import '../core/user_directory.dart';
import '../services/task_service.dart';
import '../utils/user_company.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Excepción de negocio del módulo
// ─────────────────────────────────────────────────────────────────────────────

class GdException implements Exception {
  final String mensaje;
  const GdException(this.mensaje);
  @override
  String toString() => 'GdException: $mensaje';
}

// ─────────────────────────────────────────────────────────────────────────────
// Transiciones válidas
// ─────────────────────────────────────────────────────────────────────────────

const Map<GdEstado, Set<GdEstado>> _kTransicionesValidas = {
  GdEstado.borrador: {GdEstado.en_revision},
  GdEstado.en_revision: {GdEstado.observado, GdEstado.aprobado},
  GdEstado.observado: {GdEstado.en_revision},
  GdEstado.aprobado: {GdEstado.firmado},
  GdEstado.firmado: {GdEstado.vigente},
  GdEstado.vigente: {GdEstado.obsoleto},
  GdEstado.obsoleto: {},
};

// ─────────────────────────────────────────────────────────────────────────────
// Servicio
// ─────────────────────────────────────────────────────────────────────────────

class GdService {
  static const String _colDocumentos = 'TBL_DOCUMENTOS';
  static const String _colVersiones = 'TBL_DOCUMENTOS_VERSIONES';
  static const String _colFlujo = 'TBL_DOCUMENTOS_FLUJO';
  static const String _colUsuarios = 'TBL_USUARIOS';

  final FirebaseFirestore _db;
  final FirebaseStorage _storage;
  final TaskService _taskService;
  final http.Client? _httpClient;

  GdService({
    FirebaseFirestore? db,
    FirebaseStorage? storage,
    TaskService? taskService,
    http.Client? httpClient,
  }) : _db = db ?? FirebaseFirestore.instance,
       _storage = storage ?? FirebaseStorage.instance,
       _taskService = taskService ?? TaskService(),
       _httpClient = httpClient;

  // ── Colecciones ─────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> get _docCol =>
      _db.collection(_colDocumentos);
  CollectionReference<Map<String, dynamic>> get _verCol =>
      _db.collection(_colVersiones);
  CollectionReference<Map<String, dynamic>> get _flujoCol =>
      _db.collection(_colFlujo);
  CollectionReference<Map<String, dynamic>> get _usersCol =>
      _db.collection(_colUsuarios);

  // ─────────────────────────────────────────────────────────────────────────
  // CREAR DOCUMENTO + PRIMERA VERSIÓN
  // ─────────────────────────────────────────────────────────────────────────

  /// Crea el documento maestro y la versión inicial (v1) en borrador.
  /// Opcionalmente sube el PDF si se proveen [pdfBytes] y [pdfNombre].
  /// Retorna el [docId] del documento creado.
  Future<String> crearDocumento({
    required String empresaId,
    required String titulo,
    required String codigo,
    required String actorId, // userId del redactor
    required String rolDocumental,
    String? descripcion,
    String? categoria,
    String? area,
    String? carpeta,
    String? alias,
    String? codigoExterno,
    List<String> palabrasClave = const [],
    String? nombreActor,
    // PDF opcional en la creación (puede subirse después)
    Uint8List? pdfBytes,
    String? pdfNombre,
  }) async {
    await _validarRol(
      'subir_pdf',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    final esConsulta = gdIsReferenceDocument(categoria);
    if (esConsulta && (pdfBytes == null || pdfNombre == null)) {
      throw const GdException(
        'Adjunta el archivo: los documentos de consulta se publican al cargarlos.',
      );
    }

    final docRef = _docCol.doc();
    final docId = docRef.id;
    final verRef = _verCol.doc();
    final versionId = verRef.id;
    final now = FieldValue.serverTimestamp();
    final estadoInicial = esConsulta ? GdEstado.vigente : GdEstado.borrador;

    // Subir PDF si se proveyó
    String? urlPdf;
    String? pathPdf;
    if (pdfBytes != null && pdfNombre != null) {
      final result = await _subirArchivoBytes(
        empresaId: empresaId,
        docId: docId,
        numero: 1,
        bytes: pdfBytes,
        nombre: pdfNombre,
      );
      urlPdf = result.$1;
      pathPdf = result.$2;
    }

    final batch = _db.batch();

    // Documento maestro
    batch.set(docRef, {
      'empresaId': empresaId,
      'codigo': codigo.trim(),
      // Los títulos van siempre en mayúscula (regla del jefe, 14 sep 2026).
      'titulo': titulo.trim().toUpperCase(),
      'descripcion': descripcion,
      'categoria': categoria,
      'area': area,
      'carpeta': carpeta?.trim(),
      'alias': alias?.trim(),
      'codigoExterno': codigoExterno?.trim(),
      'palabrasClave': palabrasClave,
      'versionActual': 'v1',
      'estado': estadoInicial.valor,
      'versionVigenteId': esConsulta ? versionId : null,
      'creadoPor': actorId,
      'createdAt': now,
      'updatedAt': now,
      'revisadoPor': null,
      'aprobadoPor': null,
      'aprobadoEn': null,
      'firmadoPor': null,
    });

    // Versión 1
    batch.set(verRef, {
      'docId': docId,
      'empresaId': empresaId,
      'numero': 1,
      'etiqueta': 'v1',
      'estado': estadoInicial.valor,
      'urlPdf': urlPdf,
      'pathPdf': pathPdf,
      'nombreArchivo': pdfNombre,
      'subidoPor': actorId,
      'subidoEn': now,
      'revisadoPor': null,
      'revisadoEn': null,
      'aprobadoPor': null,
      'aprobadoEn': null,
      'firmadoPor': null,
      'firmadoEn': null,
      'urlFirmaUsada': null,
      'nombreFirmante': null,
      'observacion': null,
      'esVigente': esConsulta,
    });

    await batch.commit();

    // Historial: creado
    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: GdAccion.creado,
      actorId: actorId,
      nombreActor: nombreActor,
      metadatos: {'codigo': codigo, 'titulo': titulo},
    );

    // Historial: pdf_subido (si aplica)
    if (urlPdf != null) {
      await _registrarEvento(
        docId: docId,
        versionId: versionId,
        empresaId: empresaId,
        accion: GdAccion.pdf_subido,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'nombre': pdfNombre},
      );
    }

    if (esConsulta) {
      await _registrarEvento(
        docId: docId,
        versionId: versionId,
        empresaId: empresaId,
        accion: GdAccion.publicado,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'etiqueta': 'v1'},
      );
    }

    debugPrint(
      '[GdService] Documento creado: docId=$docId versionId=$versionId',
    );
    return docId;
  }

  /// Publica un documento de consulta (contrato o normograma) que quedó en
  /// un estado intermedio: registros cargados antes de que estas secciones
  /// dejaran de pasar por el flujo. La versión actual queda vigente y la
  /// vigente anterior, si la hay, obsoleta.
  Future<void> publicarDocumentoConsulta({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
  }) async {
    await _validarRol(
      'subir_pdf',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    final docSnap = await _docCol.doc(docId).get();
    final verSnap = await _verCol.doc(versionId).get();
    final docData = docSnap.data();
    final verData = verSnap.data();
    if (docData == null ||
        verData == null ||
        docData['empresaId'] != empresaId ||
        verData['empresaId'] != empresaId ||
        verData['docId'] != docId ||
        !gdIsReferenceDocument(docData['categoria']?.toString())) {
      throw const GdException(
        'El documento de consulta no existe en la empresa activa.',
      );
    }
    if (docData['versionActual'] != verData['etiqueta']) {
      throw const GdException('Solo se publica la versión actual.');
    }
    if (verData['estado'] == GdEstado.vigente.valor) {
      throw const GdException('El documento ya está publicado.');
    }
    if ((verData['urlPdf'] ?? '').toString().trim().isEmpty) {
      throw const GdException('Adjunta el archivo antes de publicarlo.');
    }

    final previous = await _verCol
        .where('docId', isEqualTo: docId)
        .where('esVigente', isEqualTo: true)
        .limit(1)
        .get();
    final now = FieldValue.serverTimestamp();
    final batch = _db.batch();
    if (previous.docs.isNotEmpty && previous.docs.first.id != versionId) {
      batch.update(previous.docs.first.reference, {
        'esVigente': false,
        'estado': GdEstado.obsoleto.valor,
      });
    }
    batch.update(verSnap.reference, {
      'estado': GdEstado.vigente.valor,
      'esVigente': true,
    });
    batch.update(docSnap.reference, {
      'estado': GdEstado.vigente.valor,
      'versionVigenteId': versionId,
      'updatedAt': now,
    });
    await batch.commit();
    if (previous.docs.isNotEmpty && previous.docs.first.id != versionId) {
      await _registrarEvento(
        docId: docId,
        versionId: previous.docs.first.id,
        empresaId: empresaId,
        accion: GdAccion.marcado_obsoleto,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'reemplazadaPor': versionId},
      );
    }
    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: GdAccion.publicado,
      actorId: actorId,
      nombreActor: nombreActor,
      metadatos: {'etiqueta': verData['etiqueta']},
    );
  }

  /// Permite clasificar documentos existentes sin alterar su archivo ni versión.
  Future<void> actualizarClasificacionBiblioteca({
    required String docId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    required String carpeta,
    required String alias,
    required String codigoExterno,
  }) async {
    await _validarRol(
      'subir_pdf',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    final ref = _docCol.doc(docId);
    final snapshot = await ref.get();
    final data = snapshot.data();
    if (data == null || data['empresaId'] != empresaId) {
      throw const GdException('El documento no existe en la empresa activa.');
    }
    if (rolDocumental != GdRoles.adminDoc &&
        rolDocumental != GdRoles.desarrollador &&
        data['creadoPor'] != actorId) {
      throw const GdException(
        'Solo el creador o un administrador puede editar la clasificación.',
      );
    }
    final section = gdSectionForCategory(data['categoria']?.toString());
    if (section == GdLibrarySection.formatos) {
      throw const GdException('Los formatos no utilizan esta clasificación.');
    }
    final folder = carpeta.trim();
    final externalCode = codigoExterno.trim();
    if (section == GdLibrarySection.contrato && folder.isEmpty) {
      throw const GdException('Indica una carpeta temática.');
    }
    if ((section == GdLibrarySection.normograma ||
            section == GdLibrarySection.radicados) &&
        externalCode.isEmpty) {
      throw GdException(
        section == GdLibrarySection.radicados
            ? 'Indica el número de radicado.'
            : 'Indica el número de la norma.',
      );
    }
    final updated = {
      'carpeta': section == GdLibrarySection.contrato ? folder : null,
      'alias': alias.trim(),
      'codigoExterno': externalCode,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final batch = _db.batch();
    batch.update(ref, updated);
    batch.set(_flujoCol.doc(), {
      'docId': docId,
      'versionId': null,
      'empresaId': empresaId,
      'accion': GdAccion.metadatos_actualizados.valor,
      'realizadoPor': actorId,
      'realizadoEn': FieldValue.serverTimestamp(),
      'metadatos': {
        'carpeta': section == GdLibrarySection.contrato ? folder : null,
        'alias': alias.trim(),
        'codigoExterno': externalCode,
      },
    });
    await batch.commit();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SUBIR / REEMPLAZAR PDF EN VERSIÓN EXISTENTE
  // ─────────────────────────────────────────────────────────────────────────

  /// Sube o reemplaza el PDF de una versión que esté en borrador u observado.
  Future<void> subirPdf({
    required String docId,
    required String versionId,
    required String empresaId,
    required int numeroVersion,
    required Uint8List bytes,
    required String nombre,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
  }) async {
    await _validarRol(
      'subir_pdf',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );

    // Verificar estado permitido para reemplazar PDF
    final verSnap = await _verCol.doc(versionId).get();
    if (!verSnap.exists) throw const GdException('Versión no encontrada.');
    final estadoActual = GdEstadoX.deString(
      (verSnap.data()?['estado'] ?? 'borrador').toString(),
    );
    if (estadoActual != GdEstado.borrador &&
        estadoActual != GdEstado.observado) {
      throw GdException(
        'Solo se puede reemplazar el PDF en estado borrador u observado. '
        'Estado actual: ${estadoActual.etiqueta}',
      );
    }

    final esReemplazo = verSnap.data()?['urlPdf'] != null;

    final (url, path) = await _subirArchivoBytes(
      empresaId: empresaId,
      docId: docId,
      numero: numeroVersion,
      bytes: bytes,
      nombre: nombre,
    );

    await _verCol.doc(versionId).update({
      'urlPdf': url,
      'pathPdf': path,
      'nombreArchivo': nombre,
      'subidoEn': FieldValue.serverTimestamp(),
    });

    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: esReemplazo ? GdAccion.pdf_reemplazado : GdAccion.pdf_subido,
      actorId: actorId,
      nombreActor: nombreActor,
      metadatos: {'nombre': nombre},
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // TRANSICIONES DE ESTADO
  // ─────────────────────────────────────────────────────────────────────────

  /// Envía el documento a revisión.
  /// Transición: borrador → en_revision
  /// Actor: redactor, admin_doc
  Future<void> enviarARevision({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
  }) async {
    await _validarRol(
      'enviar_revision',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    await _transicionar(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      desde: GdEstado.borrador,
      hacia: GdEstado.en_revision,
      accion: GdAccion.enviado_revision,
      actorId: actorId,
      nombreActor: nombreActor,
      camposTrazabilidad: {},
    );
  }

  /// Deja una observación con comentario obligatorio.
  /// Transición: en_revision → observado
  /// Actor: revisor, aprobador, admin_doc
  Future<void> observar({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    required String observacion,
    String? nombreActor,
    // Datos del documento ya en memoria en la UI — evitan el re-fetch en la notificación.
    String? creadoPorHint,
    String? tituloHint,
    String? codigoHint,
  }) async {
    if (observacion.trim().isEmpty) {
      throw const GdException('La observación es obligatoria.');
    }
    await _validarRol(
      'observar',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    await _transicionar(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      desde: GdEstado.en_revision,
      hacia: GdEstado.observado,
      accion: GdAccion.observado,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: observacion.trim(),
      camposTrazabilidad: {
        'revisadoPor': actorId,
        'revisadoEn': FieldValue.serverTimestamp(),
        'observacion': observacion.trim(),
      },
      camposDocumento: {'revisadoPor': actorId},
    );
    await _notificarObservacionDocumento(
      docId: docId,
      empresaId: empresaId,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: observacion.trim(),
      creadoPorHint: creadoPorHint,
      tituloHint: tituloHint,
      codigoHint: codigoHint,
    );
  }

  /// Reenvía el documento a revisión tras corregirlo.
  /// Transición: observado → en_revision
  /// Actor: redactor, admin_doc
  Future<void> reenviar({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
    String? comentario,
  }) async {
    await _validarRol(
      'reenviar',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    await _transicionar(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      desde: GdEstado.observado,
      hacia: GdEstado.en_revision,
      accion: GdAccion.reenviado,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: comentario,
      camposTrazabilidad: {},
    );
  }

  /// Aprueba formalmente el documento.
  /// Transición: en_revision → aprobado
  /// Actor: aprobador, admin_doc
  Future<void> aprobar({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
    String? comentario,
  }) async {
    await _validarRol(
      'aprobar',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    await _transicionar(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      desde: GdEstado.en_revision,
      hacia: GdEstado.aprobado,
      accion: GdAccion.aprobado,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: comentario,
      camposTrazabilidad: {
        'aprobadoPor': actorId,
        'aprobadoEn': FieldValue.serverTimestamp(),
      },
      camposDocumento: {
        'aprobadoPor': actorId,
        'aprobadoEn': FieldValue.serverTimestamp(),
      },
    );
  }

  /// Plantilla del formato con el encabezado institucional: logo y nombre
  /// de la empresa, nombre del formato, área, código, versión, fecha
  /// y, si ya pasó por Calidad, quién lo validó y cuándo. Devuelve los bytes
  /// y el nombre de archivo sugerido.
  ///
  /// Con [word] (5 oct 2026) sale la misma plantilla en Word: el mismo
  /// encabezado en el encabezado de página y un pie con "Página X de Y".
  Future<(Uint8List, String)> generarPlantillaFormato({
    required String docId,
    required String empresaId,
    bool word = false,
    int cantidadHojas = 1,
  }) async {
    final docSnap = await _docCol.doc(docId).get();
    final data = docSnap.data();
    if (data == null || data['empresaId'] != empresaId) {
      throw const GdException('El formato no existe en la empresa activa.');
    }
    if (!gdIsInstitutionalFormat(data['categoria']?.toString())) {
      throw const GdException(
        'Solo los formatos institucionales usan plantilla con encabezado.',
      );
    }
    String? aprobadoPor;
    DateTime? aprobadoEn;
    final aprobadorId = (data['aprobadoPor'] ?? '').toString().trim();
    if (data['estado'] == GdEstado.vigente.valor && aprobadorId.isNotEmpty) {
      aprobadoPor = await _cargoAprobador(aprobadorId, empresaId);
      aprobadoEn = (data['aprobadoEn'] as Timestamp?)?.toDate();
    }
    return _armarPlantillaFormato(
      empresaId: empresaId,
      tipo: (data['categoria'] ?? '').toString(),
      titulo: (data['titulo'] ?? '').toString(),
      codigo: (data['codigo'] ?? '').toString(),
      area: (data['area'] ?? '').toString(),
      version: (data['versionActual'] ?? 'v1').toString(),
      aprobadoPor: aprobadoPor,
      aprobadoEn: aprobadoEn,
      word: word,
      cantidadHojas: cantidadHojas,
    );
  }

  /// Plantilla para un formato que todavía no existe: se descarga desde el
  /// mismo diálogo de alta con los datos escritos (código previsto, nombre,
  /// área), se arma y se sube ahí mismo. Así el flujo no se rompe.
  Future<(Uint8List, String)> generarPlantillaFormatoPrevia({
    required String empresaId,
    required String tipo,
    required String titulo,
    required String codigo,
    required String area,
    bool word = false,
    int cantidadHojas = 1,
  }) {
    if (titulo.trim().isEmpty || area.trim().isEmpty) {
      throw const GdException(
        'Escribe el área y el nombre del formato antes de descargar.',
      );
    }
    return _armarPlantillaFormato(
      empresaId: empresaId,
      tipo: tipo,
      titulo: titulo,
      codigo: codigo,
      area: area,
      version: 'v1',
      word: word,
      cantidadHojas: cantidadHojas,
    );
  }

  Future<(Uint8List, String)> _armarPlantillaFormato({
    required String empresaId,
    required String tipo,
    required String titulo,
    required String codigo,
    required String area,
    required String version,
    String? aprobadoPor,
    DateTime? aprobadoEn,
    bool word = false,
    required int cantidadHojas,
  }) async {
    final empresaSnap = await _db
        .collection('TBL_EMPRESAS')
        .doc(empresaId)
        .get();
    final empresa = empresaSnap.data() ?? const <String, dynamic>{};

    // El logo es opcional: si falla la descarga, la plantilla sale con el
    // nombre de la empresa en su lugar.
    Uint8List? logo;
    final logoUrl = (empresa['logoUrl'] ?? '').toString().trim();
    if (logoUrl.isNotEmpty) {
      try {
        final response = await http
            .get(Uri.parse(logoUrl))
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200) logo = response.bodyBytes;
      } catch (e) {
        debugPrint('[GdService] Logo no disponible para la plantilla: $e');
      }
    }

    final datos = GdPlantillaFormatoDatos(
      empresaNombre: (empresa['nombre'] ?? '').toString().trim(),
      tipo: tipo,
      titulo: titulo,
      codigo: codigo,
      area: area,
      version: version,
      fecha: DateTime.now(),
      aprobadoPor: aprobadoPor,
      aprobadoEn: aprobadoEn,
      logo: logo,
      colorPrimario: (empresa['colorPrimario'] ?? kGdPlantillaColorPrimario)
          .toString(),
      colorSecundario:
          (empresa['colorSecundario'] ?? kGdPlantillaColorSecundario)
              .toString(),
    );
    if (word) {
      return (
        gdGenerarPlantillaFormatoWord(datos),
        gdNombreArchivoPlantillaWord(datos),
      );
    }
    return (
      gdGenerarPlantillaFormato(datos, cantidadHojas: cantidadHojas),
      gdNombreArchivoPlantilla(datos),
    );
  }

  /// Calidad valida y publica un formato institucional con un único check.
  /// No exige firma personal ni los pasos aprobado/firmado del flujo anterior.
  Future<void> validarFormatoInstitucional({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
  }) async {
    await _validarRol(
      'validar_formato',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );
    final docSnap = await _docCol.doc(docId).get();
    final verSnap = await _verCol.doc(versionId).get();
    final docData = docSnap.data();
    final verData = verSnap.data();
    if (docData == null ||
        verData == null ||
        docData['empresaId'] != empresaId ||
        verData['empresaId'] != empresaId ||
        verData['docId'] != docId ||
        !gdIsInstitutionalFormat(docData['categoria']?.toString())) {
      throw const GdException('El formato no existe en la empresa activa.');
    }
    if (docData['estado'] != GdEstado.en_revision.valor ||
        verData['estado'] != GdEstado.en_revision.valor ||
        docData['versionActual'] != verData['etiqueta']) {
      throw const GdException('Solo se valida la versión actual en revisión.');
    }
    if ((verData['urlPdf'] ?? '').toString().trim().isEmpty) {
      throw const GdException('Adjunta el archivo antes de validarlo.');
    }

    final previous = await _verCol
        .where('docId', isEqualTo: docId)
        .where('esVigente', isEqualTo: true)
        .limit(1)
        .get();

    // Un Office no puede publicarse con un sello fallido: el archivo y el
    // check deben expresar la misma validación. PDF conserva su flujo.
    final cargoAprobador = await _cargoAprobador(actorId, empresaId);
    final sello = await _sellarArchivoValidado(
      empresaId: empresaId,
      docId: docId,
      verData: verData,
      cargoAprobador: cargoAprobador,
      actorId: actorId,
      nombreActor: nombreActor,
    );

    _exigirSelloOffice(verData, sello.url, sello.detalle);

    final now = FieldValue.serverTimestamp();
    final batch = _db.batch();
    if (previous.docs.isNotEmpty && previous.docs.first.id != versionId) {
      batch.update(previous.docs.first.reference, {
        'esVigente': false,
        'estado': GdEstado.obsoleto.valor,
      });
    }
    batch.update(verSnap.reference, {
      'estado': GdEstado.vigente.valor,
      'esVigente': true,
      'aprobadoPor': actorId,
      'aprobadoEn': now,
      'validadoPor': actorId,
      'validadoNombre': sello.nombre,
      'validadoCargo': cargoAprobador,
      'selloEnArchivo': sello.url != null,
      'selloDetalle': sello.detalle,
      'validadoEn': now,
      if (sello.url != null) ...{
        'urlPdf': sello.url,
        'pathPdf': sello.path,
        'archivoOriginalUrl': verData['urlPdf'],
        'archivoOriginalPath': verData['pathPdf'],
      },
    });
    batch.update(docSnap.reference, {
      'estado': GdEstado.vigente.valor,
      'versionVigenteId': versionId,
      'aprobadoPor': actorId,
      'aprobadoEn': now,
      'updatedAt': now,
    });
    await batch.commit();
    if (previous.docs.isNotEmpty && previous.docs.first.id != versionId) {
      await _registrarEvento(
        docId: docId,
        versionId: previous.docs.first.id,
        empresaId: empresaId,
        accion: GdAccion.marcado_obsoleto,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'reemplazadaPor': versionId},
      );
    }
    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: GdAccion.formato_validado,
      actorId: actorId,
      nombreActor: nombreActor,
      metadatos: {
        'sello': 'Formato validado',
        'selloEnArchivo': sello.url != null,
        'selloDetalle': sello.detalle,
      },
    );
  }

  Future<String> _cargoAprobador(String userId, String empresaId) async {
    final user = (await _usersCol.doc(userId).get()).data();
    final cargo = resolveScopedStringWithFallbacks(
      user ?? const <String, dynamic>{},
      empresaId,
      const ['cargoNombre', 'cargo'],
      const ['cargoNombre', 'cargo'],
    ).trim();
    return cargo.isEmpty ? 'Cargo no registrado' : cargo;
  }

  /// Descarga el archivo de la versión, le escribe el sello en el
  /// encabezado (.xlsx o .docx de la plantilla) y sube el resultado.
  Future<({String? url, String? path, String detalle, String? nombre})>
  _sellarArchivoValidado({
    required String empresaId,
    required String docId,
    required Map<String, dynamic> verData,
    required String cargoAprobador,
    required String actorId,
    String? nombreActor,
  }) async {
    final nombre = (verData['nombreArchivo'] ?? '').toString().trim();
    final esWord = nombre.toLowerCase().endsWith('.docx');
    if (!esWord && !nombre.toLowerCase().endsWith('.xlsx')) {
      return (
        url: null,
        path: null,
        detalle: 'El archivo no es .xlsx ni .docx.',
        nombre: null,
      );
    }
    try {
      final response = await _descargarBytes(verData['urlPdf'].toString());
      if (response.statusCode != 200) {
        return (
          url: null,
          path: null,
          detalle: 'No se pudo descargar el archivo (${response.statusCode}).',
          nombre: null,
        );
      }
      var quien = (nombreActor ?? '').trim();
      if (quien.isEmpty) {
        final info = await UserDirectory.instance.resolve(actorId);
        quien = info.nombre.trim().isEmpty ? 'Calidad' : info.nombre.trim();
      }
      final sello = esWord
          ? gdSellarPlantillaWordValidada(
              response.bodyBytes,
              aprobadoPor: cargoAprobador,
              aprobadoEn: DateTime.now(),
            )
          : gdSellarPlantillaValidada(
              response.bodyBytes,
              aprobacionesAnteriores: [
                quien,
                (verData['validadoNombre'] ?? '').toString(),
              ],
              aprobadoPor: cargoAprobador,
              aprobadoEn: DateTime.now(),
            );
      if (sello.bytes == null) {
        return (url: null, path: null, detalle: sello.detalle, nombre: quien);
      }
      final (url, path) = await _subirArchivoBytes(
        empresaId: empresaId,
        docId: docId,
        numero: (verData['numero'] as int?) ?? 1,
        bytes: sello.bytes!,
        nombre: 'validado_$nombre',
      );
      return (url: url, path: path, detalle: sello.detalle, nombre: quien);
    } catch (e) {
      debugPrint('[GdService] Sello en archivo falló: $e');
      return (
        url: null,
        path: null,
        detalle: 'Error al sellar: $e',
        nombre: null,
      );
    }
  }

  Future<http.Response> _descargarBytes(String url) =>
      (_httpClient?.get(Uri.parse(url)) ?? http.get(Uri.parse(url))).timeout(
        const Duration(seconds: 30),
      );

  void _exigirSelloOffice(
    Map<String, dynamic> version,
    String? url,
    String detalle,
  ) {
    final nombre = (version['nombreArchivo'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if ((nombre.endsWith('.docx') || nombre.endsWith('.xlsx')) && url == null) {
      throw GdException(
        'No se pudo actualizar el campo Aprobado del archivo. '
        'El formato sigue en revisión. $detalle',
      );
    }
  }

  /// Descarga con la validación de ESTA versión, incluso si el check antiguo
  /// se guardó sin actualizar el Office. No modifica el original ni el historial.
  Future<(Uint8List, String)> descargarArchivoVersion({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
  }) async {
    final docData = (await _docCol.doc(docId).get()).data();
    final verData = (await _verCol.doc(versionId).get()).data();
    final user = (await _usersCol.doc(actorId).get()).data();
    if (docData == null ||
        verData == null ||
        docData['empresaId'] != empresaId ||
        verData['empresaId'] != empresaId ||
        verData['docId'] != docId) {
      throw const GdException('El archivo no existe en la empresa activa.');
    }
    final documento = DocumentoDoc.fromMap(docId, docData);
    final version = VersionDoc.fromMap(versionId, verData);
    if (!gdCanReadDocument(user, empresaId, documento) ||
        gdVersionsForReader(
          resolveGdDocumentalRole(user, empresaId),
          documento,
          [version],
        ).isEmpty) {
      throw const GdException('No tienes acceso a esta versión del documento.');
    }
    final nombre = (verData['nombreArchivo'] ?? 'archivo').toString().trim();
    final url = (verData['urlPdf'] ?? '').toString().trim();
    if (url.isEmpty) throw const GdException('La versión no tiene archivo.');
    final response = await _descargarBytes(url);
    if (response.statusCode != 200) {
      throw GdException(
        'No se pudo descargar el archivo (${response.statusCode}).',
      );
    }
    final esWord = nombre.toLowerCase().endsWith('.docx');
    final esExcel = nombre.toLowerCase().endsWith('.xlsx');
    if ((!esWord && !esExcel) ||
        !gdIsInstitutionalFormat(documento.categoria) ||
        version.estado != GdEstado.vigente) {
      return (response.bodyBytes, nombre);
    }

    // Nunca usar el usuario que descarga ni la aprobación de otra versión.
    final aprobadorId = (verData['validadoPor'] ?? verData['aprobadoPor'] ?? '')
        .toString()
        .trim();
    final fecha = verData['validadoEn'] ?? verData['aprobadoEn'];
    if (aprobadorId.isEmpty || fecha is! Timestamp) {
      throw const GdException(
        'Esta versión no tiene datos de validación completos. '
        'Solicita a Calidad revisar el registro antes de descargar.',
      );
    }
    final guardado = (verData['validadoCargo'] ?? '').toString().trim();
    final quien = guardado.isNotEmpty
        ? guardado
        : await _cargoAprobador(aprobadorId, empresaId);
    final sello = esWord
        ? gdSellarPlantillaWordValidada(
            response.bodyBytes,
            aprobadoPor: quien,
            aprobadoEn: fecha.toDate(),
          )
        : gdSellarPlantillaValidada(
            response.bodyBytes,
            aprobacionesAnteriores: [
              (verData['validadoNombre'] ?? '').toString(),
            ],
            aprobadoPor: quien,
            aprobadoEn: fecha.toDate(),
          );
    if (sello.bytes == null) {
      throw GdException(
        'No se pudo actualizar el campo Aprobado de la descarga. '
        '${sello.detalle}',
      );
    }
    return (sello.bytes!, nombre);
  }

  /// Firma internamente el documento aprobado.
  /// Transición: aprobado → firmado
  /// Actor: firmante, admin_doc
  ///
  /// Captura un snapshot de la URL de firma del actor para trazabilidad permanente.
  Future<void> firmar({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
    String? comentario,
    String? firmaId,
  }) async {
    await _validarRol(
      'firmar',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );

    final firmaPerfil = await getFirmaUsuario(empresaId: empresaId, userId: actorId, firmaId: firmaId);
    final urlFirmaSnapshot = firmaPerfil?.urlFirma;

    await _transicionar(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      desde: GdEstado.aprobado,
      hacia: GdEstado.firmado,
      accion: GdAccion.firmado,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: comentario,
      camposTrazabilidad: {
        'firmadoPor': actorId,
        'firmadoEn': FieldValue.serverTimestamp(),
        'urlFirmaUsada': urlFirmaSnapshot,
        'nombreFirmante': nombreActor ?? actorId,
      },
      camposDocumento: {'firmadoPor': actorId},
    );
  }

  /// Marca la versión como vigente.
  /// Transición: firmado → vigente
  /// Regla fuerte: la versión vigente anterior pasa automáticamente a obsoleto.
  /// Actor: firmante, aprobador, admin_doc
  Future<void> marcarVigente({
    required String docId,
    required String versionId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
  }) async {
    await _validarRol(
      'marcar_vigente',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );

    // Validar que la versión esté en estado firmado
    final verSnap = await _verCol.doc(versionId).get();
    if (!verSnap.exists) throw const GdException('Versión no encontrada.');
    final estadoActual = GdEstadoX.deString(
      (verSnap.data()?['estado'] ?? '').toString(),
    );
    if (estadoActual != GdEstado.firmado) {
      throw GdException(
        'La versión debe estar en estado "firmado" para marcarse vigente. '
        'Estado actual: ${estadoActual.etiqueta}',
      );
    }

    // Buscar versión vigente anterior para el mismo documento
    final prevVigSnap = await _verCol
        .where('docId', isEqualTo: docId)
        .where('esVigente', isEqualTo: true)
        .limit(1)
        .get();

    final now = FieldValue.serverTimestamp();
    final batch = _db.batch();

    // 1. Marcar versión anterior como obsoleta (si existe)
    if (prevVigSnap.docs.isNotEmpty) {
      final prevDoc = prevVigSnap.docs.first;
      if (prevDoc.id != versionId) {
        batch.update(prevDoc.reference, {
          'esVigente': false,
          'estado': GdEstado.obsoleto.valor,
        });
      }
    }

    // 2. Marcar versión nueva como vigente
    batch.update(_verCol.doc(versionId), {
      'estado': GdEstado.vigente.valor,
      'esVigente': true,
    });

    // 3. Actualizar documento maestro
    batch.update(_docCol.doc(docId), {
      'estado': GdEstado.vigente.valor,
      'versionVigenteId': versionId,
      'updatedAt': now,
    });

    await batch.commit();

    // 4. Registrar evento: marcado_obsoleto en versión anterior
    if (prevVigSnap.docs.isNotEmpty && prevVigSnap.docs.first.id != versionId) {
      final prevId = prevVigSnap.docs.first.id;
      await _registrarEvento(
        docId: docId,
        versionId: prevId,
        empresaId: empresaId,
        accion: GdAccion.marcado_obsoleto,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'reemplazadaPor': versionId},
      );
    }

    // 5. Registrar evento: marcado_vigente en versión nueva
    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: GdAccion.marcado_vigente,
      actorId: actorId,
      nombreActor: nombreActor,
    );

    debugPrint(
      '[GdService] Versión vigente: versionId=$versionId docId=$docId',
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // NUEVA VERSIÓN
  // ─────────────────────────────────────────────────────────────────────────

  /// Inicia una nueva versión del documento cuando ya existe una versión vigente.
  /// El documento maestro vuelve a borrador con la nueva versión.
  /// La versión vigente anterior NO se toca — sigue vigente hasta que la nueva llegue a vigente.
  /// Retorna el nuevo [versionId].
  Future<String> iniciarNuevaVersion({
    required String docId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
    String? nombreActor,
    Uint8List? pdfBytes,
    String? pdfNombre,
  }) async {
    await _validarRol(
      'nueva_version',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );

    // Leer documento maestro para obtener número actual de versión
    final docSnap = await _docCol.doc(docId).get();
    if (!docSnap.exists) throw const GdException('Documento no encontrado.');
    final data = docSnap.data()!;
    // Consulta: la versión nueva reemplaza a la vigente en el acto.
    final esConsulta = gdIsReferenceDocument(data['categoria']?.toString());
    if (esConsulta && (pdfBytes == null || pdfNombre == null)) {
      throw const GdException(
        'Adjunta el archivo nuevo: los documentos de consulta se publican al cargarlos.',
      );
    }
    final estadoNuevo = esConsulta ? GdEstado.vigente : GdEstado.borrador;

    // Calcular nuevo número de versión
    final versionsSnap = await _verCol.where('docId', isEqualTo: docId).get();
    final maxNumero = versionsSnap.docs.fold<int>(0, (max, d) {
      final n = (d.data()['numero'] as int?) ?? 0;
      return n > max ? n : max;
    });
    final nuevoNumero = maxNumero + 1;
    final nuevaEtiqueta = 'v$nuevoNumero';

    final verRef = _verCol.doc();
    final versionId = verRef.id;
    final now = FieldValue.serverTimestamp();

    // Subir PDF si se proveyó
    String? urlPdf;
    String? pathPdf;
    if (pdfBytes != null && pdfNombre != null) {
      final result = await _subirArchivoBytes(
        empresaId: empresaId,
        docId: docId,
        numero: nuevoNumero,
        bytes: pdfBytes,
        nombre: pdfNombre,
      );
      urlPdf = result.$1;
      pathPdf = result.$2;
    }

    final batch = _db.batch();

    final vigenteAnteriorId = esConsulta
        ? (data['versionVigenteId'] as String?)
        : null;
    if (vigenteAnteriorId != null) {
      batch.update(_verCol.doc(vigenteAnteriorId), {
        'esVigente': false,
        'estado': GdEstado.obsoleto.valor,
      });
    }

    // Nueva versión
    batch.set(verRef, {
      'docId': docId,
      'empresaId': empresaId,
      'numero': nuevoNumero,
      'etiqueta': nuevaEtiqueta,
      'estado': estadoNuevo.valor,
      'urlPdf': urlPdf,
      'pathPdf': pathPdf,
      'nombreArchivo': pdfNombre,
      'subidoPor': actorId,
      'subidoEn': now,
      'revisadoPor': null,
      'revisadoEn': null,
      'aprobadoPor': null,
      'aprobadoEn': null,
      'firmadoPor': null,
      'firmadoEn': null,
      'urlFirmaUsada': null,
      'nombreFirmante': null,
      'observacion': null,
      'esVigente': esConsulta,
    });

    // Actualizar documento maestro: nueva versión en borrador (o vigente
    // de una vez si es de consulta)
    batch.update(_docCol.doc(docId), {
      'versionActual': nuevaEtiqueta,
      'estado': estadoNuevo.valor,
      if (esConsulta) 'versionVigenteId': versionId,
      'updatedAt': now,
      // Limpiar trazabilidad de versión anterior
      'revisadoPor': null,
      'aprobadoPor': null,
      'aprobadoEn': null,
      'firmadoPor': null,
    });

    await batch.commit();

    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: GdAccion.nueva_version,
      actorId: actorId,
      nombreActor: nombreActor,
      metadatos: {
        'etiqueta': nuevaEtiqueta,
        'numero': nuevoNumero,
        'tituloDoc': (data['titulo'] ?? '').toString().toUpperCase(),
      },
    );

    if (urlPdf != null) {
      await _registrarEvento(
        docId: docId,
        versionId: versionId,
        empresaId: empresaId,
        accion: GdAccion.pdf_subido,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'nombre': pdfNombre},
      );
    }

    if (esConsulta) {
      if (vigenteAnteriorId != null) {
        await _registrarEvento(
          docId: docId,
          versionId: vigenteAnteriorId,
          empresaId: empresaId,
          accion: GdAccion.marcado_obsoleto,
          actorId: actorId,
          nombreActor: nombreActor,
          metadatos: {'reemplazadaPor': versionId},
        );
      }
      await _registrarEvento(
        docId: docId,
        versionId: versionId,
        empresaId: empresaId,
        accion: GdAccion.publicado,
        actorId: actorId,
        nombreActor: nombreActor,
        metadatos: {'etiqueta': nuevaEtiqueta},
      );
    }

    debugPrint(
      '[GdService] Nueva versión: versionId=$versionId ($nuevaEtiqueta) docId=$docId',
    );
    return versionId;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ELIMINAR DOCUMENTO
  // ─────────────────────────────────────────────────────────────────────────

  /// Elimina completamente un documento de la biblioteca documental:
  /// - documento maestro
  /// - todas sus versiones
  /// - todo su historial
  /// - archivos PDF asociados en Firebase Storage
  ///
  /// Solo disponible para admin_doc y desarrollador.
  Future<void> eliminarDocumento({
    required String docId,
    required String empresaId,
    required String actorId,
    required String rolDocumental,
  }) async {
    await _validarRol(
      'eliminar_documento',
      rolDocumental,
      empresaId: empresaId,
      actorId: actorId,
    );

    final docRef = _docCol.doc(docId);
    final docSnap = await docRef.get();
    if (!docSnap.exists) {
      throw const GdException('El documento ya no existe o fue eliminado.');
    }

    final docData = docSnap.data() ?? <String, dynamic>{};
    final empresaDocumento = (docData['empresaId'] ?? '').toString();
    if (empresaDocumento != empresaId) {
      throw const GdException('El documento no pertenece a la empresa activa.');
    }

    final versionesSnap = await _verCol.where('docId', isEqualTo: docId).get();
    final flujoSnap = await _flujoCol.where('docId', isEqualTo: docId).get();

    for (final versionDoc in versionesSnap.docs) {
      final pathPdf = (versionDoc.data()['pathPdf'] ?? '').toString().trim();
      if (pathPdf.isEmpty) continue;
      try {
        await _storage.ref(pathPdf).delete();
      } catch (e) {
        debugPrint(
          '[GdService] No fue posible eliminar archivo de Storage '
          '($pathPdf) para $docId: $e',
        );
      }
    }

    final refsAEliminar = <DocumentReference<Map<String, dynamic>>>[
      ...versionesSnap.docs.map((d) => d.reference),
      ...flujoSnap.docs.map((d) => d.reference),
      docRef,
    ];

    for (var i = 0; i < refsAEliminar.length; i += 400) {
      final batch = _db.batch();
      final chunk = refsAEliminar.skip(i).take(400);
      for (final ref in chunk) {
        batch.delete(ref);
      }
      await batch.commit();
    }

    debugPrint(
      '[GdService] Documento eliminado: docId=$docId actorId=$actorId',
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FIRMAS DE USUARIOS — TBL_USUARIOS
  // ─────────────────────────────────────────────────────────────────────────

  /// Agrega una imagen inmutable al catálogo personal de la empresa.
  /// El nombre y el cargo se resuelven desde el perfil existente del usuario.
  Future<void> guardarFirmaUsuario({
    required String empresaId,
    required String userId,
    Uint8List? firmaBytes,
    String? nombreFirma,
  }) async {
    if (firmaBytes == null || firmaBytes.isEmpty || firmaBytes.length > maxBytesFirmaDocumental) {
      throw const GdException('Sube una firma PNG de hasta 64 KB.');
    }
    const cabeceraPng = [137, 80, 78, 71, 13, 10, 26, 10];
    if (firmaBytes.length < cabeceraPng.length ||
        cabeceraPng.indexed.any((v) => firmaBytes[v.$1] != v.$2)) {
      throw const GdException('La firma debe ser una imagen PNG válida.');
    }
    void validarUsuario(Map<String, dynamic>? u) {
      if (u == null || !personaHabilitadaEn(u, empresaId) ||
          (!isDeveloperUser(u, empresaId: empresaId) &&
            (!userBelongsToEmpresa(u, empresaId) ||
              (!userHasApp(u, 'bibliotecadocumentaldashboard', empresaId: empresaId) &&
               !userHasApp(u, 'planillaspagodashboard', empresaId: empresaId))))) {
        throw const GdException('No tienes acceso a Identidad Digital en esta empresa.');
      }
    }
    final userRef = _usersCol.doc(userId);
    final previa = (await userRef.get()).data();
    validarUsuario(previa);
    if (firmasDeUsuario(previa!, empresaId).length >= maxFirmasDocumentales) {
      throw const GdException('Puedes registrar hasta cinco firmas en esta empresa.');
    }
    final id = _usersCol.doc().id;
    final path = 'firmas_doc/$empresaId/$userId/$id.png';
    final archivo = _storage.ref(path);
    await archivo.putData(firmaBytes, SettableMetadata(contentType: 'image/png'));
    final url = await archivo.getDownloadURL();
    await _db.runTransaction((tx) async {
      final actual = (await tx.get(userRef)).data();
      validarUsuario(actual);
      final anteriores = firmasDeUsuario(actual!, empresaId);
      if (anteriores.length >= maxFirmasDocumentales) {
        throw const GdException('Ya se completaron las cinco firmas. Actualiza la pantalla.');
      }
      final nombre = (nombreFirma ?? '').trim().isEmpty ? 'Firma ${anteriores.length + 1}' : nombreFirma!.trim();
      if (nombre.length > 60 || anteriores.any((f) => f.nombre.toLowerCase() == nombre.toLowerCase())) {
        throw const GdException('Elige un nombre diferente de hasta 60 caracteres para la firma.');
      }
      final firmas = [...anteriores, FirmaOpcionDoc(id: id, nombre: nombre,
        urlFirma: url, pathFirma: path, firmaBlob: firmaBytes)];
      final principal = firmas.first;
      tx.update(userRef, {
        'empresasDetalle.$empresaId.firmasDocumentales': firmas.map((f) => f.toMap()).toList(),
        'empresasDetalle.$empresaId.firmaActiva': true,
        'empresasDetalle.$empresaId.urlFirma': principal.urlFirma,
        'empresasDetalle.$empresaId.pathFirma': principal.pathFirma,
        if (principal.firmaBlob != null) 'empresasDetalle.$empresaId.firmaBlob': principal.firmaBlob,
        'empresasDetalle.$empresaId.firmaActualizadaEn': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Stream del perfil de firma del usuario.
  Stream<FirmaUsuarioDoc?> streamFirmaUsuario({
    required String empresaId,
    required String userId,
  }) {
    return _usersCol.doc(userId).snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) return null;
      return _mapUserToFirmaUsuario(userId, empresaId, snap.data());
    });
  }

  /// Lee una vez el perfil de firma.
  Future<FirmaUsuarioDoc?> getFirmaUsuario({
    required String empresaId,
    required String userId,
    String? firmaId,
  }) async {
    final snap = await _usersCol.doc(userId).get();
    if (!snap.exists || snap.data() == null) return null;
    return _mapUserToFirmaUsuario(userId, empresaId, snap.data())?.seleccionar(firmaId);
  }

  Future<Uint8List> getFirmaBytes(FirmaUsuarioDoc firma) async {
    // Priority 0: Blob from Firestore — no Storage, no CORS, always works.
    if (firma.firmaBlob != null && firma.firmaBlob!.isNotEmpty) {
      return firma.firmaBlob!;
    }

    // Storage SDK first: handles auth/CORS automatically on web.
    if (firma.pathFirma != null && firma.pathFirma!.trim().isNotEmpty) {
      try {
        final bytes = await _storage.ref(firma.pathFirma!).getData();
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (e) {
        debugPrint('[GdService] getFirmaBytes.getData error: $e');
      }

      // Refresh the download URL and retry via HTTP (covers expired-token case).
      try {
        final freshUrl = await _storage.ref(firma.pathFirma!).getDownloadURL();
        final resp = await http.get(Uri.parse(freshUrl));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          return resp.bodyBytes;
        }
      } catch (e) {
        debugPrint('[GdService] getFirmaBytes.freshUrl error: $e');
      }
    }

    // Last resort: use the stored URL directly.
    if (firma.urlFirma != null && firma.urlFirma!.trim().isNotEmpty) {
      try {
        final resp = await http.get(Uri.parse(firma.urlFirma!));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          return resp.bodyBytes;
        }
      } catch (e) {
        debugPrint('[GdService] getFirmaBytes.storedUrl error: $e');
      }
    }

    throw Exception('No se pudo cargar la firma.');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // READS: BIBLIOTECA, VERSIONES, HISTORIAL
  // ─────────────────────────────────────────────────────────────────────────

  /// Stream de todos los documentos de la empresa.
  /// Úsalo con filtros en la UI. Ordenado por updatedAt desc.
  Stream<List<DocumentoDoc>> streamDocumentos(String empresaId) {
    return _docCol
        .where('empresaId', isEqualTo: empresaId)
        .snapshots()
        .map(
          (snap) => _porUpdatedAtDesc(
            snap.docs.map((d) => DocumentoDoc.fromMap(d.id, d.data())),
          ),
        );
  }

  /// Stream de documentos vigentes de la empresa (para biblioteca pública).
  Stream<List<DocumentoDoc>> streamDocumentosVigentes(String empresaId) {
    return _docCol
        .where('empresaId', isEqualTo: empresaId)
        .where('estado', isEqualTo: GdEstado.vigente.valor)
        .snapshots()
        .map(
          (snap) => _porUpdatedAtDesc(
            snap.docs.map((d) => DocumentoDoc.fromMap(d.id, d.data())),
          ),
        );
  }

  /// El orden va en el cliente: `orderBy('updatedAt')` junto al filtro por
  /// empresa exige un índice compuesto que no está desplegado, y sin él la
  /// Biblioteca entera cae con failed-precondition. Además el orderBy del
  /// servidor escondía los documentos sin `updatedAt`; aquí van al final.
  static List<DocumentoDoc> _porUpdatedAtDesc(Iterable<DocumentoDoc> docs) {
    final lista = docs.toList();
    lista.sort((a, b) {
      final ta = a.updatedAt, tb = b.updatedAt;
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });
    return lista;
  }

  /// Stream de todas las versiones de un documento.
  ///
  /// Sin `orderBy('numero')` en el servidor: junto al filtro por `docId`
  /// exige un índice compuesto que no está desplegado, y sin él la vista
  /// previa de toda la Biblioteca cae con failed-precondition. Un documento
  /// tiene pocas versiones; se ordenan aquí.
  Stream<List<VersionDoc>> streamVersiones(String docId) {
    return _verCol.where('docId', isEqualTo: docId).snapshots().asyncMap((
      snap,
    ) async {
      final versions = <VersionDoc>[];
      for (final doc in snap.docs) {
        versions.add(await _hydrateVersionPdfUrl(doc.id, doc.data()));
      }
      versions.sort((a, b) => a.numero.compareTo(b.numero));
      return versions;
    });
  }

  /// Lee una versión específica.
  Future<VersionDoc?> getVersion(String versionId) async {
    final snap = await _verCol.doc(versionId).get();
    if (!snap.exists) return null;
    return _hydrateVersionPdfUrl(snap.id, snap.data()!);
  }

  /// Stream del historial de eventos de un documento (append-only).
  ///
  /// El orden va en el cliente por la misma razón que [streamVersiones]; un
  /// evento recién escrito (sin `realizadoEn` resuelto) queda arriba.
  Stream<List<FlujoEventoDoc>> streamHistorial(String docId) {
    return _flujoCol.where('docId', isEqualTo: docId).snapshots().map((snap) {
      final events = snap.docs
          .map((d) => FlujoEventoDoc.fromMap(d.id, d.data()))
          .toList();
      events.sort((a, b) {
        final ta = a.realizadoEn, tb = b.realizadoEn;
        if (ta == null && tb == null) return 0;
        if (ta == null) return -1;
        if (tb == null) return 1;
        return tb.compareTo(ta);
      });
      return events;
    });
  }

  /// Lee el documento maestro una vez.
  Future<DocumentoDoc?> getDocumento(String docId) async {
    final snap = await _docCol.doc(docId).get();
    if (!snap.exists) return null;
    return DocumentoDoc.fromMap(snap.id, snap.data()!);
  }

  /// Versión vigente del documento (si existe).
  Future<VersionDoc?> getVersionVigente(String docId) async {
    final snap = await _verCol
        .where('docId', isEqualTo: docId)
        .where('esVigente', isEqualTo: true)
        .limit(1)
        .get();
    if (snap.docs.isEmpty) return null;
    final doc = snap.docs.first;
    return _hydrateVersionPdfUrl(doc.id, doc.data());
  }

  // ─────────────────────────────────────────────────────────────────────────
  // UTILIDADES INTERNAS
  // ─────────────────────────────────────────────────────────────────────────

  /// Ejecuta una transición de estado genérica con validación y registro.
  Future<void> _transicionar({
    required String docId,
    required String versionId,
    required String empresaId,
    required GdEstado desde,
    required GdEstado hacia,
    required GdAccion accion,
    required String actorId,
    String? nombreActor,
    String? observacion,
    required Map<String, dynamic> camposTrazabilidad,
    Map<String, dynamic>? camposDocumento,
  }) async {
    // Validar transición
    final validas = _kTransicionesValidas[desde] ?? {};
    if (!validas.contains(hacia)) {
      throw GdException(
        'Transición no permitida: ${desde.etiqueta} → ${hacia.etiqueta}',
      );
    }

    // Leer estado actual de la versión
    final verSnap = await _verCol.doc(versionId).get();
    if (!verSnap.exists) throw const GdException('Versión no encontrada.');
    final estadoReal = GdEstadoX.deString(
      (verSnap.data()?['estado'] ?? '').toString(),
    );
    if (estadoReal != desde) {
      throw GdException(
        'Estado actual (${estadoReal.etiqueta}) no coincide con el esperado '
        '(${desde.etiqueta}).',
      );
    }

    final now = FieldValue.serverTimestamp();
    final batch = _db.batch();

    // Actualizar versión
    final versionUpdate = <String, dynamic>{
      'estado': hacia.valor,
      ...camposTrazabilidad,
    };
    batch.update(_verCol.doc(versionId), versionUpdate);

    // Actualizar documento maestro
    final docUpdate = <String, dynamic>{
      'estado': hacia.valor,
      'updatedAt': now,
      ...?camposDocumento,
    };
    batch.update(_docCol.doc(docId), docUpdate);

    await batch.commit();

    // Registrar evento
    await _registrarEvento(
      docId: docId,
      versionId: versionId,
      empresaId: empresaId,
      accion: accion,
      actorId: actorId,
      nombreActor: nombreActor,
      observacion: observacion,
    );

    debugPrint(
      '[GdService] Transición: $docId $versionId ${desde.valor} → ${hacia.valor}',
    );
  }

  /// Escribe un evento en TBL_DOCUMENTOS_FLUJO (append-only, nunca modifica ni elimina).
  Future<void> _registrarEvento({
    required String docId,
    String? versionId,
    required String empresaId,
    required GdAccion accion,
    required String actorId,
    String? nombreActor,
    String? observacion,
    Map<String, dynamic>? metadatos,
  }) async {
    await _flujoCol.add({
      'docId': docId,
      'versionId': versionId,
      'empresaId': empresaId,
      'accion': accion.valor,
      'realizadoPor': actorId,
      'nombreActor': nombreActor,
      'realizadoEn': FieldValue.serverTimestamp(),
      'observacion': observacion,
      'metadatos': metadatos,
    });
  }

  /// Sube un archivo documental a Firebase Storage y retorna (url, path).
  Future<(String, String)> _subirArchivoBytes({
    required String empresaId,
    required String docId,
    required int numero,
    required Uint8List bytes,
    required String nombre,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final safeName = nombre.replaceAll(
      RegExp(r'[^\w.\-]'),
      '_',
    ); // Limpiar nombre de archivo
    final path = 'documentos/$empresaId/$docId/v$numero/${ts}_$safeName';
    final ref = _storage.ref(path);
    await ref.putData(bytes, SettableMetadata(contentType: _mimeType(nombre)));
    final url = await ref.getDownloadURL();
    return (url, path);
  }

  String _mimeType(String nombre) {
    final extension = nombre.split('.').last.toLowerCase();
    return switch (extension) {
      'pdf' => 'application/pdf',
      'doc' => 'application/msword',
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls' => 'application/vnd.ms-excel',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      _ => 'application/octet-stream',
    };
  }

  /// Repara lecturas incompletas: si existe pathPdf pero falta urlPdf,
  /// intenta regenerar la URL desde Storage y persistirla en Firestore.
  Future<VersionDoc> _hydrateVersionPdfUrl(
    String versionId,
    Map<String, dynamic> data,
  ) async {
    var version = VersionDoc.fromMap(versionId, data);
    if (version.urlPdf != null && version.urlPdf!.trim().isNotEmpty) {
      return version;
    }
    final path = version.pathPdf;
    if (path == null || path.trim().isEmpty) return version;

    try {
      final url = await _storage.ref(path).getDownloadURL();
      await _verCol.doc(versionId).set({
        'urlPdf': url,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      version = version.copyWith(urlPdf: url);
    } catch (e) {
      debugPrint(
        '[GdService] No fue posible hidratar urlPdf para $versionId: $e',
      );
    }

    return version;
  }

  Future<void> _notificarObservacionDocumento({
    required String docId,
    required String empresaId,
    required String actorId,
    required String observacion,
    String? nombreActor,
    // Hints opcionales: si están completos se evita el re-fetch.
    String? creadoPorHint,
    String? tituloHint,
    String? codigoHint,
  }) async {
    try {
      final String creadorId;
      final String titulo;
      final String codigo;

      if (creadoPorHint != null &&
          creadoPorHint.trim().isNotEmpty &&
          tituloHint != null &&
          codigoHint != null) {
        creadorId = creadoPorHint.trim();
        titulo = tituloHint;
        codigo = codigoHint;
      } else {
        final doc = await getDocumento(docId);
        if (doc == null) return;
        creadorId = doc.creadoPor.trim();
        titulo = doc.titulo;
        codigo = doc.codigo;
      }

      if (creadorId.isEmpty || creadorId == actorId.trim()) return;

      await _taskService.pushNotification(
        toUserId: creadorId,
        title: 'Documento observado o rechazado',
        description:
            'El documento "$titulo" ($codigo) fue observado. Motivo: $observacion',
        taskId: docId,
        type: 'gestion_documental_observado',
        fromId: actorId,
        fromName: nombreActor ?? '',
        empresaId: empresaId,
      );
    } catch (e) {
      debugPrint(
        '[GdService] No fue posible notificar observación para $docId: $e',
      );
    }
  }

  /// Relee el rol materializado para rechazar formularios abiertos antes de
  /// una revocación. Es una validación funcional del cliente; las reglas deben
  /// vincular el actor con la identidad autenticada y controlar la escritura.
  Future<void> _validarRol(
    String accion,
    String rolDocumental, {
    required String empresaId,
    required String actorId,
  }) async {
    final snapshot = await _usersCol.doc(actorId).get();
    final user = snapshot.data();
    final current = resolveGdDocumentalRole(user, empresaId);
    final developer =
        user != null && isDeveloperUser(user, empresaId: empresaId);
    if (user == null ||
        !personaHabilitadaEn(user, empresaId) ||
        (!developer &&
            (!userBelongsToEmpresa(user, empresaId) ||
                !userHasApp(
                  user,
                  'bibliotecadocumentaldashboard',
                  empresaId: empresaId,
                ))) ||
        current != rolDocumental ||
        !GdRoles.puedeEjecutar(accion, current)) {
      throw const GdException(
        'Tu acceso o nivel de Biblioteca cambió. Actualiza la pantalla antes de continuar.',
      );
    }
  }

  FirmaUsuarioDoc? _mapUserToFirmaUsuario(
    String userId,
    String empresaId,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;

    final detalleRaw = data['empresasDetalle'];
    Map<String, dynamic>? scoped;
    if (detalleRaw is Map) {
      final rawScoped = detalleRaw[empresaId];
      if (rawScoped is Map<String, dynamic>) {
        scoped = rawScoped;
      } else if (rawScoped is Map) {
        scoped = rawScoped.map((k, v) => MapEntry(k.toString(), v));
      }
    }

    final nombre = _resolveNombreUsuario(userId, data);
    // El cargo que firma es el de ESTA empresa; la raíz es de la principal.
    final cargo = resolveScopedStringWithFallbacks(
      data,
      empresaId,
      const ['cargo'],
      const ['cargo'],
    ).trim();
    final urlFirma = ((scoped?['urlFirma'] ?? data['urlFirma']) ?? '')
        .toString()
        .trim();
    final pathFirma = ((scoped?['pathFirma'] ?? data['pathFirma']) ?? '')
        .toString()
        .trim();
    final activaValue = scoped?['firmaActiva'] ?? data['firmaActiva'];
    var activa = activaValue is bool ? activaValue : urlFirma.isNotEmpty || pathFirma.isNotEmpty;

    // Read Blob stored directly in Firestore (primary read path — no Storage CORS needed).
    final blobRaw = scoped?['firmaBlob'] ?? data['firmaBlob'];
    Uint8List? firmaBlob;
    if (blobRaw is Uint8List && blobRaw.isNotEmpty) {
      firmaBlob = blobRaw;
    } else if (blobRaw is List && blobRaw.isNotEmpty) {
      firmaBlob = Uint8List.fromList(blobRaw.cast<int>());
    }
    if (activaValue is! bool && firmaBlob?.isNotEmpty == true) activa = true;

    return FirmaUsuarioDoc(
      empresaId: empresaId,
      userId: userId,
      nombre: nombre,
      cargo: cargo.isEmpty ? null : cargo,
      urlFirma: urlFirma.isEmpty ? null : urlFirma,
      pathFirma: pathFirma.isEmpty ? null : pathFirma,
      firmaBlob: firmaBlob,
      firmas: firmasDeUsuario(data, empresaId),
      activa: activa,
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt:
          (scoped?['firmaActualizadaEn'] ??
                  data['firmaActualizadaEn'] ??
                  data['updatedAt'])
              as Timestamp?,
    );
  }

  String _resolveNombreUsuario(String userId, Map<String, dynamic> data) {
    final nombreCompleto = (data['nombreCompleto'] ?? '').toString().trim();
    if (nombreCompleto.isNotEmpty) return nombreCompleto;

    final nombre = (data['nombre'] ?? '').toString().trim();
    if (nombre.isNotEmpty) return nombre;

    final nombres = (data['nombres'] ?? data['primerNombre'] ?? '')
        .toString()
        .trim();
    final apellidos = (data['apellidos'] ?? data['primerApellido'] ?? '')
        .toString()
        .trim();
    final fullName = '$nombres $apellidos'.trim();
    if (fullName.isNotEmpty) return fullName;

    return userId;
  }
}
