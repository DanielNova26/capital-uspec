import 'package:flutter/material.dart';

import '../widgets/paged_list.dart';

const String _fuente = 'Arial';
const Color _primario = Color(0xFF1565C0);
const Color _tinta = Color(0xFF0F172A);
const Color _tintaSuave = Color(0xFF475569);

/// Interruptor «Contratación de transporte externo» del expediente del
/// proveedor. Al activarlo, la certificación reemplaza los documentos del
/// vehículo y del conductor.
class ProveedorTransporteExternoCard extends StatelessWidget {
  final bool transporteExterno;
  final bool guardando;

  /// Documentos propios ya cargados que dejaron de aplicar.
  final int documentosConservados;
  final ValueChanged<bool> onChanged;

  const ProveedorTransporteExternoCard({
    super.key,
    required this.transporteExterno,
    required this.onChanged,
    this.guardando = false,
    this.documentosConservados = 0,
  });

  @override
  Widget build(BuildContext context) {
    final conservados = documentosConservados == 1
        ? 'El documento de transporte que ya estaba cargado se conserva y '
              'vuelve si desactivas esta opción.'
        : 'Los $documentosConservados documentos de transporte que ya estaban '
              'cargados se conservan y vuelven si desactivas esta opción.';
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Material(
        color: transporteExterno
            ? _primario.withValues(alpha: 0.07)
            : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: transporteExterno ? _primario : const Color(0xFFCBD5E1),
            width: transporteExterno ? 1.4 : 1,
          ),
        ),
        child: SwitchListTile(
          value: transporteExterno,
          onChanged: guardando ? null : onChanged,
          activeThumbColor: _primario,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 6,
          ),
          secondary: Icon(
            Icons.local_shipping_outlined,
            color: transporteExterno ? _primario : _tintaSuave,
          ),
          title: const Text(
            'Contratación de transporte externo',
            style: TextStyle(
              fontFamily: _fuente,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _tinta,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              transporteExterno
                  ? 'Adjunta la certificación del transporte externo. No se '
                        'piden el acta del vehículo, el examen médico ni el '
                        'curso del conductor.'
                        '${documentosConservados > 0 ? ' $conservados' : ''}'
                  : 'Actívalo si un tercero transporta los productos: solo se '
                        'pedirá la certificación del transporte externo.',
              style: const TextStyle(
                fontFamily: _fuente,
                fontSize: 12,
                height: 1.35,
                color: _tintaSuave,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una ficha técnica enlazada desde la consulta de un proveedor o un producto.
class FichaVinculada {
  final String titulo;
  final String detalle;
  final String estado;
  final Color color;

  /// Abre la entidad del otro lado (producto o proveedor).
  final VoidCallback? onAbrirEntidad;
  final String tooltipEntidad;

  /// Abre la ficha con su historial en la pestaña de fichas técnicas.
  final VoidCallback? onVerFicha;
  final VoidCallback? onVerDocumento;

  const FichaVinculada({
    required this.titulo,
    required this.detalle,
    required this.estado,
    required this.color,
    this.onAbrirEntidad,
    this.tooltipEntidad = '',
    this.onVerFicha,
    this.onVerDocumento,
  });
}

/// Bloque de fichas técnicas enlazadas, paginado como el resto de listados.
class FichasVinculadasSection extends StatelessWidget {
  final String titulo;
  final String mensajeVacio;
  final List<FichaVinculada> fichas;

  const FichasVinculadasSection({
    super.key,
    required this.titulo,
    required this.mensajeVacio,
    required this.fichas,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.description_outlined, size: 16, color: _primario),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '$titulo (${fichas.length})',
                style: const TextStyle(
                  fontFamily: _fuente,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _primario,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (fichas.isEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Text(
              mensajeVacio,
              style: const TextStyle(
                fontFamily: _fuente,
                fontSize: 11.5,
                color: _tintaSuave,
              ),
            ),
          )
        else
          PagedListSection<FichaVinculada>(
            items: fichas,
            etiqueta: 'fichas',
            itemBuilder: (_, ficha, _) => _FichaVinculadaTile(ficha),
          ),
      ],
    );
  }
}

class _FichaVinculadaTile extends StatelessWidget {
  final FichaVinculada ficha;
  const _FichaVinculadaTile(this.ficha);

  @override
  Widget build(BuildContext context) {
    final enlazada = ficha.onAbrirEntidad != null;
    final texto = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                ficha.titulo,
                style: TextStyle(
                  fontFamily: _fuente,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: enlazada ? _primario : _tinta,
                ),
              ),
            ),
            if (enlazada)
              const Icon(Icons.chevron_right, size: 16, color: _primario),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          ficha.detalle,
          style: const TextStyle(
            fontFamily: _fuente,
            fontSize: 11,
            color: _tintaSuave,
          ),
        ),
      ],
    );
    final estado = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ficha.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ficha.color.withValues(alpha: 0.3)),
      ),
      child: Text(
        ficha.estado,
        style: TextStyle(
          fontFamily: _fuente,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: ficha.color,
        ),
      ),
    );
    final acciones = [
      if (ficha.onVerFicha != null)
        IconButton(
          onPressed: ficha.onVerFicha,
          icon: const Icon(Icons.history, size: 18),
          tooltip: 'Ver detalle e historial',
          color: _primario,
        ),
      if (ficha.onVerDocumento != null)
        IconButton(
          onPressed: ficha.onVerDocumento,
          icon: const Icon(Icons.open_in_new, size: 17),
          tooltip: 'Abrir ficha técnica',
          color: _primario,
        ),
    ];
    final entidad = Tooltip(
      message: enlazada ? ficha.tooltipEntidad : '',
      child: InkWell(
        onTap: ficha.onAbrirEntidad,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: texto,
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // En el teléfono, o con letra grande, el estado y las acciones
            // bajan de línea para no estrechar los nombres.
            final escala = MediaQuery.textScalerOf(context).scale(1);
            if (constraints.maxWidth < 520 * escala) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  entidad,
                  Padding(
                    padding: const EdgeInsets.only(left: 10, right: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: estado,
                          ),
                        ),
                        ...acciones,
                      ],
                    ),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: entidad),
                estado,
                const SizedBox(width: 4),
                ...acciones,
              ],
            );
          },
        ),
      ),
    );
  }
}
