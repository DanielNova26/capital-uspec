import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../gd_models.dart';
import '../gd_service.dart';

Future<String?> elegirFirmaDocumento(
  BuildContext context, {
  required String empresaId,
  required String userId,
  String titulo = 'Seleccionar firma',
  GdService? service,
}) => mostrarSelectorFirmaDocumento(
  context,
  (service ?? GdService()).getFirmaUsuario(
    empresaId: empresaId,
    userId: userId,
  ),
  titulo: titulo,
);

Future<String?> mostrarSelectorFirmaDocumento(
  BuildContext context,
  Future<FirmaUsuarioDoc?> perfil, {
  String titulo = 'Seleccionar firma',
}) {
  String? seleccion;
  return showDialog<String>(
    context: context,
    builder: (ctx) => PointerInterceptor(
      child: StatefulBuilder(
        builder: (ctx, actualizar) => FutureBuilder<FirmaUsuarioDoc?>(
          future: perfil,
          builder: (ctx, snap) {
            final opciones = snap.data?.opciones ?? const <FirmaOpcionDoc>[];
            final lista =
                snap.connectionState == ConnectionState.done && !snap.hasError;
            if (lista) seleccion ??= opciones.firstOrNull?.id ?? '';
            final firma = opciones.where((f) => f.id == seleccion).firstOrNull;
            return AlertDialog(
              title: Text(titulo),
              content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!lista && !snap.hasError)
                        const LinearProgressIndicator(),
                      if (snap.hasError)
                        const Text(
                          'No se pudieron consultar tus firmas. Cierra y vuelve a intentar.',
                        ),
                      if (lista && opciones.isEmpty)
                        const Text(
                          'No tienes una imagen de firma registrada. Se firmará con tu nombre y cargo.',
                        ),
                      if (lista && opciones.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          initialValue: seleccion,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Firma que se usará en este documento',
                          ),
                          items: [
                            for (final f in opciones)
                              DropdownMenuItem(
                                value: f.id,
                                child: Text(
                                  f.nombre,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) => actualizar(() => seleccion = v),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 120,
                          child: firma?.firmaBlob?.isNotEmpty == true
                              ? Image.memory(
                                  firma!.firmaBlob!,
                                  fit: BoxFit.contain,
                                )
                              : (firma?.urlFirma?.isNotEmpty == true
                                    ? Image.network(
                                        firma!.urlFirma!,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) => const Center(
                                          child: Text(
                                            'Vista previa no disponible',
                                          ),
                                        ),
                                      )
                                    : const Center(
                                        child: Text('Firma registrada'),
                                      )),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${snap.data?.nombre ?? ''}\n${snap.data?.cargo ?? ''}',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                FilledButton.icon(
                  onPressed: !lista
                      ? null
                      : () => Navigator.pop(ctx, seleccion),
                  icon: const Icon(Icons.draw_outlined),
                  label: const Text('Confirmar firma'),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
