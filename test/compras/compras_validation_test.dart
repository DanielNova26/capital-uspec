import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:todo/compras/compras_models.dart';
import 'package:todo/compras/compras_req_engine.dart';
import 'package:todo/compras/compras_req_seed.dart';
import 'package:todo/compras/compras_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('rango de fechas de consultas de Compras', () {
    test('acepta fechas iguales', () {
      final fecha = DateTime(2026, 7, 27);
      expect(validarRangoFechasCompras(fecha, fecha), isNull);
    });

    test('acepta fecha inicial anterior a la final', () {
      expect(
        validarRangoFechasCompras(DateTime(2026, 7, 1), DateTime(2026, 7, 27)),
        isNull,
      );
    });

    test('rechaza fecha inicial superior a la final', () {
      expect(
        validarRangoFechasCompras(DateTime(2026, 7, 28), DateTime(2026, 7, 27)),
        'La fecha inicial no puede ser superior a la fecha final.',
      );
    });
  });

  test('Servicios es categoría válida y no hereda documentos de alimentos', () {
    expect(kCategoriasCompras, contains('Servicios'));
    final engine = ReqEngine([
      for (var i = 0; i < kReqDocumentosData.length; i++)
        ReqDocumentoDoc.fromMap('$i', {
          ...kReqDocumentosData[i],
          'activo': true,
        }),
    ]);
    expect(engine.docsProveedor(['Proteína']), isNotEmpty);
    expect(engine.docsProveedor(['Servicios']), isEmpty);
  });

  group('contratación de transporte externo', () {
    final vigencia = Timestamp.fromDate(DateTime(2027, 7, 28));
    final basicos = {
      kDocRut: DocAdjunto(
        url: 'https://example.test/rut.pdf',
        fechaVencimiento: vigencia,
      ),
      kDocCertExistencia: DocAdjunto(
        url: 'https://example.test/camara.pdf',
        fechaVencimiento: vigencia,
      ),
    };

    test('la certificación reemplaza solo los documentos del transporte', () {
      List<String> aplican(bool externo) => kDocProveedorLabels.keys
          .where((k) => documentoProveedorAplica(k, transporteExterno: externo))
          .toList();
      expect(aplican(false), [
        'rut',
        'camaraComercio',
        'actaIvcPlanta',
        'actaIvcVehiculo',
        'examenMedico',
        'cursoManipulacion',
      ]);
      expect(aplican(true), [
        'rut',
        'camaraComercio',
        'actaIvcPlanta',
        kDocCertTransporteExterno,
      ]);
    });

    test('la matriz pide la certificación y retira vehículo y conductor', () {
      final engine = ReqEngine([
        for (final key in ['rut', 'actaIvcVehiculo', 'cursoManipulacion'])
          ReqDocumentoDoc.fromMap(key, {
            'empresaId': 'E1',
            'nivel': 'PROVEEDOR',
            'categoriaApp': 'Todas',
            'origen': 'AMBOS',
            'etapa': 'INICIAL',
            'documentoRequerido': key,
            'keyApp': key,
            'obligatorio': 'SI',
            'activo': true,
          }),
      ]);
      expect(engine.docsProveedor(const ['Frutas']).map((d) => d.keyApp), [
        'rut',
        'actaIvcVehiculo',
        'cursoManipulacion',
      ]);
      final externo = engine.docsProveedor(const [
        'Frutas',
      ], transporteExterno: true);
      expect(externo.map((d) => d.keyApp), ['rut', kDocCertTransporteExterno]);
      expect(externo.last.esMandatorio, isTrue);
    });

    test('exige la certificación, sin pedirle fecha de vigencia', () {
      expect(
        resumenPendientesDocumentalesProveedor(
          basicos,
          transporteExterno: true,
        ),
        contains('Certificación de transporte externo'),
      );
      expect(
        resumenPendientesDocumentalesProveedor({
          ...basicos,
          kDocCertTransporteExterno: const DocAdjunto(
            url: 'https://example.test/cert.pdf',
          ),
          // Cargado antes de contratar el transporte: se conserva sin exigirse.
          'actaIvcVehiculo': const DocAdjunto(
            url: 'https://example.test/vehiculo.pdf',
          ),
        }, transporteExterno: true),
        isNull,
      );
    });

    test('se guarda y se lee; los proveedores anteriores quedan en propio', () {
      final mapa = {'empresaId': 'E1', 'nit': '1', 'razonSocial': 'P'};
      final anterior = ProveedorDoc.fromMap('p1', mapa);
      expect(anterior.transporteExterno, isFalse);
      final externo = anterior.copyWith(transporteExterno: true);
      expect(externo.toMap()['transporteExterno'], isTrue);
      expect(externo.aplicaDocumento('examenMedico'), isFalse);
      expect(
        ProveedorDoc.fromMap('p1', {
          ...mapa,
          'transporteExterno': true,
        }).transporteExterno,
        isTrue,
      );
    });
  });

  group('documentos obligatorios del proveedor', () {
    test('exige RUT y Cámara de Comercio', () {
      expect(
        validarDocumentosObligatoriosProveedor(const {}),
        contains('RUT del proveedor'),
      );
      expect(
        validarDocumentosObligatoriosProveedor(const {}),
        contains('Cámara de comercio'),
      );
    });

    test('acepta ambos documentos adjuntos', () {
      final documentos = {
        kDocRut: const DocAdjunto(url: 'https://example.test/rut.pdf'),
        kDocCertExistencia: const DocAdjunto(
          url: 'https://example.test/camara.pdf',
        ),
      };
      expect(validarDocumentosObligatoriosProveedor(documentos), isNull);
    });

    test('resume pendientes sin impedir un guardado progresivo', () {
      final resumen = resumenPendientesDocumentalesProveedor(const {
        kDocRut: DocAdjunto(url: 'https://example.test/rut.pdf'),
      });
      expect(resumen, contains('Cámara de comercio'));
      expect(resumen, contains('Vigente hasta'));
    });

    test('no reporta pendientes cuando el expediente está completo', () {
      final vigencia = Timestamp.fromDate(DateTime(2027, 7, 28));
      expect(
        resumenPendientesDocumentalesProveedor({
          kDocRut: DocAdjunto(
            url: 'https://example.test/rut.pdf',
            fechaVencimiento: vigencia,
          ),
          kDocCertExistencia: DocAdjunto(
            url: 'https://example.test/camara.pdf',
            fechaVencimiento: vigencia,
          ),
        }),
        isNull,
      );
    });
  });

  group('vigencias documentales', () {
    test('la autorización sanitaria ya no exige vigencia', () {
      expect(
        validarVigenciasDocumentales(const {
          'autorizacionSanitaria': DocAdjunto(
            url: 'https://example.test/autorizacion.pdf',
          ),
        }, labels: kDocProveedorLabels),
        isNull,
      );
    });

    test('acepta un documento con vigencia informada', () {
      final documentos = {
        'autorizacionSanitaria': DocAdjunto(
          url: 'https://example.test/autorizacion.pdf',
          fechaVencimiento: Timestamp.fromDate(DateTime(2027, 7, 28)),
        ),
      };
      expect(
        validarVigenciasDocumentales(documentos, labels: kDocProveedorLabels),
        isNull,
      );
    });

    test('exige vigente hasta para el RUT', () {
      expect(
        validarVigenciasDocumentales(const {
          kDocRut: DocAdjunto(url: 'https://example.test/rut.pdf'),
        }, labels: kDocProveedorLabels),
        contains('RUT del proveedor'),
      );
    });

    test('acepta el RUT con vigencia informada', () {
      expect(
        validarVigenciasDocumentales({
          kDocRut: DocAdjunto(
            url: 'https://example.test/rut.pdf',
            fechaVencimiento: Timestamp.fromDate(DateTime(2027, 7, 28)),
          ),
        }, labels: kDocProveedorLabels),
        isNull,
      );
    });

    test(
      'la ficha no vence; el registro sanitario vence y es del producto',
      () {
        expect(kDocumentosConVigenciaObligatoria, {
          'rut',
          'camaraComercio',
          'actaIvcPlanta',
          'actaIvcVehiculo',
          'examenMedico',
          'cursoManipulacion',
          'registroSanitario',
        });
        expect(documentoRequiereVigencia('fichaTecnica'), isFalse);
        expect(documentoRequiereVigencia('registroSanitario'), isTrue);
        expect(documentoRequiereVigencia('soporteRegistroInvima'), isFalse);
        expect(documentoRequiereVigencia('autorizacionSanitaria'), isFalse);
        expect(documentoRequiereVigencia('certSanitariaImport'), isFalse);
      },
    );

    test('proveedor ignora soportes legacy retirados', () {
      final vigencia = Timestamp.fromDate(DateTime(2027, 7, 28));
      expect(
        validarVigenciasDocumentalesProveedor({
          kDocRut: DocAdjunto(
            url: 'https://example.test/rut.pdf',
            fechaVencimiento: vigencia,
          ),
          kDocCertExistencia: DocAdjunto(
            url: 'https://example.test/camara.pdf',
            fechaVencimiento: vigencia,
          ),
          'soporteRegistroInvima': const DocAdjunto(
            url: 'https://example.test/invima.pdf',
            fechaVencimiento: null,
          ),
          'fichaTecnicaDosificacion': const DocAdjunto(
            url: 'https://example.test/ficha.pdf',
          ),
          'autorizacionSanitaria': const DocAdjunto(
            url: 'https://example.test/autorizacion.pdf',
          ),
        }),
        isNull,
      );
    });
  });

  group('documentos asociados de catálogo', () {
    final vigencia = Timestamp.fromDate(DateTime(2027, 7, 28));
    final rawDocs = {
      'fichaTecnica': {
        'url': 'https://example.test/ficha.pdf',
        'fechaVencimiento': vigencia,
      },
      'registroSanitario': {
        'url': 'https://example.test/registro.pdf',
        'fechaVencimiento': vigencia,
      },
    };

    test(
      'la captura activa ubica cada documento en su expediente correcto',
      () {
        // Compras, 11 sep 2026: el registro sanitario se exige SOLO en el
        // producto; al proveedor no se le pide.
        expect(kDocumentosAsociadosLabels.keys, [
          'fichaTecnica',
          'registroSanitario',
        ]);
        expect(kDocProveedorOcultos, contains('soporteRegistroInvima'));
      },
    );

    test('MarcaDoc conserva ficha y registro sanitario', () {
      final marca = MarcaDoc.fromMap('marca', {
        'empresaId': 'empresa',
        'codigo': 'MRC-0001',
        'descripcion': 'MARCA',
        'documentosAsociados': rawDocs,
        'createdAt': Timestamp.fromDate(DateTime(2026, 7, 28)),
      });
      expect(marca.documentosAsociados['fichaTecnica']?.tieneDoc, isTrue);
      expect(
        marca.documentosAsociados['registroSanitario']?.fechaVencimiento,
        vigencia,
      );
    });

    test('ProductoDoc conserva ficha y registro sanitario', () {
      final producto = ProductoDoc.fromMap('producto', {
        'empresaId': 'empresa',
        'codigo': 'PRD-0001',
        'nombre': 'PRODUCTO',
        'unidadMedida': 'Kg',
        'categoria': 'Proteína',
        'documentosAsociados': rawDocs,
        'createdAt': Timestamp.fromDate(DateTime(2026, 7, 28)),
      });
      expect(producto.documentosAsociados['fichaTecnica']?.tieneDoc, isTrue);
      expect(
        producto.documentosAsociados['registroSanitario']?.tieneDoc,
        isTrue,
      );
    });

    test('un producto nuevo exige al menos una marca', () {
      expect(validarMarcasNuevoProducto(const []), contains('una marca'));
      expect(
        validarMarcasNuevoProducto(const [
          MarcaRef(marcaId: 'marca', codigo: 'MRC-0001', descripcion: 'MARCA'),
        ]),
        isNull,
      );
    });

    test(
      'un producto nuevo exige ficha y registro sanitario en cada marca',
      () {
        const ref = MarcaRef(
          marcaId: 'marca',
          codigo: 'MRC-0001',
          descripcion: 'MARCA',
        );
        MarcaDoc marcaCon(Map<String, DocAdjunto> documentos) => MarcaDoc(
          id: 'marca',
          empresaId: 'empresa',
          codigo: 'MRC-0001',
          descripcion: 'MARCA',
          documentosAsociados: documentos,
          createdAt: Timestamp.fromDate(DateTime(2026, 7, 28)),
        );

        expect(
          validarDocumentosMarcasProducto(const [ref], [marcaCon(const {})]),
          allOf(contains('Ficha técnica'), contains('Registro sanitario')),
        );
        expect(
          validarDocumentosMarcasProducto(
            const [ref],
            [
              marcaCon(const {
                'fichaTecnica': DocAdjunto(
                  url: 'https://example.test/ficha.pdf',
                  fechaVencimiento: null,
                ),
              }),
            ],
          ),
          contains('Registro sanitario'),
        );
        expect(
          validarDocumentosMarcasProducto(
            const [ref],
            [
              marcaCon({
                'fichaTecnica': const DocAdjunto(
                  url: 'https://example.test/ficha.pdf',
                  fechaVencimiento: null,
                ),
                'registroSanitario': DocAdjunto(
                  url: 'https://example.test/registro.pdf',
                  fechaVencimiento: Timestamp.fromDate(DateTime(2030, 1, 1)),
                ),
              }),
            ],
          ),
          isNull,
        );
        expect(
          validarDocumentosMarcasProducto(
            const [ref],
            [
              marcaCon({
                'fichaTecnica': DocAdjunto(
                  url: 'https://example.test/ficha.pdf',
                  estadoCalidad: 'pendiente_revision_calidad',
                ),
                'registroSanitario': DocAdjunto(
                  url: 'https://example.test/registro.pdf',
                  fechaVencimiento: Timestamp.fromDate(DateTime(2030, 1, 1)),
                ),
              }),
            ],
          ),
          isNull,
        );
      },
    );
  });

  group('filas de producto en recepción', () {
    test('impide agregar otra fila mientras la actual siga vacía', () {
      expect(
        validarNuevaFilaProductoRecepcion(filaAnteriorTieneProducto: false),
        contains('fila actual'),
      );
    });

    test('permite agregar al seleccionar el producto anterior', () {
      expect(
        validarNuevaFilaProductoRecepcion(filaAnteriorTieneProducto: true),
        isNull,
      );
    });
  });

  test(
    'el motor oculta el registro sanitario del proveedor y la ficha de recepción',
    () {
      ReqDocumentoDoc regla(String key, String nivel) => ReqDocumentoDoc(
        empresaId: 'empresa',
        categoriaApp: 'Todas',
        origen: 'AMBOS',
        nivel: nivel,
        etapa: nivel == 'PROVEEDOR' ? 'INICIAL' : 'CADA_PEDIDO',
        keyApp: key,
        documentoRequerido: key,
        obligatorio: 'SI',
      );

      final engine = ReqEngine([
        regla('rut', 'PROVEEDOR'),
        regla('soporteRegistroInvima', 'PROVEEDOR'),
        regla('fichaTecnica', 'RECEPCION'),
        regla('certCalidad', 'RECEPCION'),
      ]);

      // Compras, 11 sep 2026: el registro sanitario es del producto; al
      // proveedor ya no se le pide aunque la matriz lo traiga.
      expect(engine.docsProveedor(const ['Todas']).map((doc) => doc.keyApp), [
        'rut',
      ]);
      expect(
        engine
            .docsRecepcion(
              categoriaProducto: 'Todas',
              origenProducto: 'NACIONAL',
              etapa: 'CADA_PEDIDO',
            )
            .map((doc) => doc.keyApp),
        ['certCalidad'],
      );
    },
  );

  group('aviso de ficha técnica faltante', () {
    // Reclamo textual del 9 sep 2026: "si yo estoy creando una marca, no me
    // tiene que salir este producto".
    test('habla de la marca, no del producto', () {
      final aviso = avisoFichaTecnicaFaltante(marcaNombre: 'COLANTA');

      expect(aviso, contains('COLANTA'));
      expect(aviso.toLowerCase(), isNot(contains('este producto')));
    });

    test(
      'no culpa al proveedor de un documento que no existe en ninguna parte',
      () {
        // El aviso solo sale cuando no hay ficha por proveedor+producto+marca,
        // ni de la marca, ni del producto. Nombrar al proveedor mandaba a
        // buscarla bajo otro, donde tampoco está.
        expect(
          avisoFichaTecnicaFaltante(marcaNombre: 'ZENÚ').toLowerCase(),
          isNot(contains('proveedor')),
        );
      },
    );

    test('sin marca elegida no deja un hueco en la frase', () {
      final aviso = avisoFichaTecnicaFaltante(marcaNombre: '   ');

      expect(aviso, isNot(contains('  ')));
      expect(aviso, contains('producto'));
    });

    test('aclara que la ficha no bloquea la recepción', () {
      final aviso = avisoFichaTecnicaFaltante(marcaNombre: 'COLANTA');

      expect(aviso.toLowerCase(), contains('continuar la recepción'));
    });
  });

  group('devolver un documento a la cola de Calidad', () {
    test('lo rechazado ya se puede mover, no solo lo aprobado', () {
      // Antes un documento rechazado se quedaba rechazado para siempre: la
      // unica salida era borrar el archivo y volverlo a subir, perdiendo el
      // historial de quien lo subio y por que se rechazo.
      expect(
        validarReversionDocumento(
          aprobado: false,
          rechazado: true,
          rechazar: false,
        ),
        isNull,
      );
      expect(
        validarReversionDocumento(
          aprobado: true,
          rechazado: false,
          rechazar: false,
        ),
        isNull,
      );
    });

    test('lo pendiente no tiene nada que revertir', () {
      expect(
        validarReversionDocumento(
          aprobado: false,
          rechazado: false,
          rechazar: false,
        ),
        contains('pendiente'),
      );
    });

    test('rechazar lo que ya está rechazado no hace nada', () {
      expect(
        validarReversionDocumento(
          aprobado: false,
          rechazado: true,
          rechazar: true,
        ),
        contains('ya está rechazado'),
      );
    });

    test('devolver a revisión nunca deja el documento aprobado', () {
      // Aprobar sin que Calidad lo mire otra vez seria saltarse el control.
      expect(
        estadoTrasReversion(rechazar: false),
        'pendiente_revision_calidad',
      );
      expect(estadoTrasReversion(rechazar: true), 'rechazado');
    });

    test('el botón dice lo que va a pasar', () {
      expect(
        etiquetaReversionDocumento(aprobado: true, rechazado: false),
        'Revertir aprobación',
      );
      // "Revertir aprobación" sobre algo rechazado no se entiende.
      expect(
        etiquetaReversionDocumento(aprobado: false, rechazado: true),
        'Devolver a revisión',
      );
    });
  });

  group('botón de aprobar', () {
    test('desaparece cuando el documento ya está aprobado', () {
      // Volver a aprobar lo aprobado no cambia el estado, y el boton ocupaba
      // el sitio del unico que si sirve ahi.
      expect(muestraBotonAprobar(aprobado: true), isFalse);
    });

    test('sigue estando sobre lo pendiente y lo rechazado', () {
      // Revisar otra vez un rechazado y aprobarlo es la salida normal de un
      // rechazo.
      expect(muestraBotonAprobar(aprobado: false), isTrue);
    });
  });

  group('enlaces de Firebase Storage', () {
    test('reconoce los enlaces que sí se pueden comprobar', () {
      // El enlace vive en Firestore y el archivo en Storage: borrar el archivo
      // no invalida el enlace. Abrirlo a ciegas lleva a la pestaña con el JSON
      // de Google — '"error": {"code": 404}' — que fue lo reportado.
      expect(
        esUrlDeFirebaseStorage(
          'https://firebasestorage.googleapis.com/v0/b/integra360-94704'
          '.firebasestorage.app/o/compras%2Ffichas%2Fx.pdf?alt=media',
        ),
        isTrue,
      );
      expect(
        esUrlDeFirebaseStorage('https://storage.googleapis.com/bucket/x.pdf'),
        isTrue,
      );
    });

    test('no intenta comprobar lo que no es Storage', () {
      // De otro dominio no hay forma de preguntar, y no se bloquea por eso.
      expect(
        esUrlDeFirebaseStorage('https://drive.google.com/file/d/1'),
        isFalse,
      );
      expect(esUrlDeFirebaseStorage('https://ejemplo.com/a.pdf'), isFalse);
      expect(esUrlDeFirebaseStorage(''), isFalse);
      expect(esUrlDeFirebaseStorage('no es una url'), isFalse);
    });
  });

  group('semáforo de la ficha de una marca', () {
    test('verde aprobada, naranja pendiente, rojo rechazada', () {
      expect(
        estadoFichaMarca(
          tieneAprobada: true,
          tienePendiente: false,
          tieneRechazada: false,
        ),
        EstadoFichaMarca.aprobada,
      );
      expect(
        estadoFichaMarca(
          tieneAprobada: false,
          tienePendiente: true,
          tieneRechazada: false,
        ),
        EstadoFichaMarca.pendiente,
      );
      expect(
        estadoFichaMarca(
          tieneAprobada: false,
          tienePendiente: false,
          tieneRechazada: true,
        ),
        EstadoFichaMarca.rechazada,
      );
    });

    test('sin ninguna ficha no es lo mismo que rechazada', () {
      expect(
        estadoFichaMarca(
          tieneAprobada: false,
          tienePendiente: false,
          tieneRechazada: false,
        ),
        EstadoFichaMarca.sinFicha,
      );
    });

    test('manda lo mejor que tenga', () {
      // Una marca con una aprobada y otra pendiente ya puede operar. Bajarla a
      // naranja haría que cargar un documento nuevo empeorara el indicador de
      // una marca que estaba bien.
      expect(
        estadoFichaMarca(
          tieneAprobada: true,
          tienePendiente: true,
          tieneRechazada: true,
        ),
        EstadoFichaMarca.aprobada,
      );
      expect(
        estadoFichaMarca(
          tieneAprobada: false,
          tienePendiente: true,
          tieneRechazada: true,
        ),
        EstadoFichaMarca.pendiente,
      );
    });

    test('cada estado se puede leer sin ver el color', () {
      expect(etiquetaFichaMarca(EstadoFichaMarca.aprobada), 'Ficha aprobada');
      expect(etiquetaFichaMarca(EstadoFichaMarca.pendiente), 'Ficha pendiente');
      expect(etiquetaFichaMarca(EstadoFichaMarca.rechazada), 'Ficha rechazada');
      expect(etiquetaFichaMarca(EstadoFichaMarca.sinFicha), 'Sin ficha');
    });
  });
}
