import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../widgets/paged_list.dart';

/// Los filtros se desplazan con el contenido. El pie de página queda a mano.
class ListadoTesoreria<T> extends StatefulWidget {
  const ListadoTesoreria({
    super.key,
    required this.items,
    required this.etiqueta,
    required this.controles,
    required this.contenido,
    required this.padding,
    this.vacio,
    this.criterio,
  });

  final List<T> items;
  final String etiqueta;
  final List<Widget> controles;
  final Widget Function(List<T> pagina) contenido;
  final EdgeInsets padding;
  final Widget? vacio;
  final Object? criterio;

  @override
  State<ListadoTesoreria<T>> createState() => _ListadoTesoreriaState<T>();
}

class _ListadoTesoreriaState<T> extends State<ListadoTesoreria<T>> {
  final _desplazamiento = GlobalKey<NestedScrollViewState>();
  int _pagina = 0;

  @override
  void didUpdateWidget(ListadoTesoreria<T> anterior) {
    super.didUpdateWidget(anterior);
    _pagina = widget.criterio != anterior.criterio
        ? 0
        : _pagina.clamp(0, pageCountOf(widget.items.length) - 1);
  }

  @override
  Widget build(BuildContext context) {
    final pagina = _pagina.clamp(0, pageCountOf(widget.items.length) - 1);
    final filas = pageOf(widget.items, pagina);
    final padding = widget.padding;
    return Column(
      children: [
        Expanded(
          child: NestedScrollView(
            key: _desplazamiento,
            headerSliverBuilder: (context, _) => [
              SliverPadding(
                padding: padding.copyWith(bottom: 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.controles,
                  ),
                ),
              ),
            ],
            body: Padding(
              padding: padding.copyWith(top: 0, bottom: 0),
              child: filas.isEmpty && widget.vacio != null
                  ? ListView(children: [widget.vacio!])
                  : widget.contenido(filas),
            ),
          ),
        ),
        if (widget.items.length > kPageSize)
          Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: 2,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: padding.left),
              child: PagerBar(
                total: widget.items.length,
                page: pagina,
                etiqueta: widget.etiqueta,
                onPageChanged: (p) {
                  final filas = _desplazamiento.currentState?.innerController;
                  if (filas?.hasClients == true) filas!.jumpTo(0);
                  setState(() => _pagina = p);
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Un desplazamiento horizontal compartido por los títulos y las filas.
/// El desplazamiento vertical se aplica únicamente a las filas.
class TablaTesoreriaFija extends StatelessWidget {
  const TablaTesoreriaFija({
    super.key,
    required this.columnas,
    required this.anchos,
    required this.filas,
    this.seleccion = false,
    this.columnaOrden,
    this.ascendente = true,
    this.altoFila = 42,
  });

  final List<DataColumn> columnas;
  final List<double> anchos;
  final List<DataRow> filas;
  final bool seleccion;
  final int? columnaOrden;
  final bool ascendente;
  final double altoFila;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final tema = Theme.of(context);
      final margenSeleccion = seleccion ? 46.0 : 0.0;
      final minimo = anchos.fold<double>(0, (s, v) => s + v);
      final ancho = math.max(minimo + margenSeleccion, c.maxWidth - 2);
      final factor = (ancho - margenSeleccion) / minimo;
      final seleccionables = filas.where((f) => f.onSelectChanged != null);
      final marcadas = seleccionables.where((f) => f.selected).length;
      final bool? todosMarcados = marcadas == 0
          ? false
          : marcadas == seleccionables.length
          ? true
          : null;
      final columnasFijas = [
        if (seleccion)
          DataColumn(
            columnWidth: FixedColumnWidth(margenSeleccion),
            label: Flexible(
              child: Checkbox(
                tristate: true,
                value: todosMarcados,
                onChanged: seleccionables.isEmpty
                    ? null
                    : (_) {
                        for (final fila in seleccionables) {
                          fila.onSelectChanged!(todosMarcados != true);
                        }
                      },
              ),
            ),
          ),
        for (final (i, columna) in columnas.indexed)
          DataColumn(
            label: Flexible(
              child: DefaultTextStyle.merge(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: columna.label,
              ),
            ),
            tooltip: columna.tooltip,
            numeric: columna.numeric,
            onSort: columna.onSort,
            columnWidth: FixedColumnWidth(anchos[i] * factor),
          ),
      ];
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tema.colorScheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tema.colorScheme.outlineVariant),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: ancho,
            child: Column(
              children: [
                DataTable(
                  columns: columnasFijas,
                  rows: const [],
                  headingRowHeight: 38,
                  horizontalMargin: 10,
                  columnSpacing: 12,
                  sortColumnIndex: columnaOrden == null
                      ? null
                      : columnaOrden! + (seleccion ? 1 : 0),
                  sortAscending: ascendente,
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      DataTable(
                        headingRowHeight: 0,
                        horizontalMargin: 10,
                        columnSpacing: 12,
                        dataRowMinHeight: altoFila,
                        dataRowMaxHeight: altoFila,
                        showCheckboxColumn: false,
                        columns: [
                          for (final columna in columnasFijas)
                            DataColumn(
                              label: const SizedBox.shrink(),
                              numeric: columna.numeric,
                              columnWidth: columna.columnWidth,
                            ),
                        ],
                        rows: [
                          for (final fila in filas)
                            DataRow(
                              key: fila.key,
                              selected: fila.selected,
                              onSelectChanged: fila.onSelectChanged,
                              cells: [
                                if (seleccion)
                                  DataCell(
                                    Checkbox(
                                      value: fila.selected,
                                      onChanged: fila.onSelectChanged,
                                    ),
                                  ),
                                ...fila.cells,
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class TextoCeldaTesoreria extends StatelessWidget {
  const TextoCeldaTesoreria(this.texto, {super.key, this.estilo});

  final String texto;
  final TextStyle? estilo;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: texto,
    child: Text(
      texto,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: estilo,
    ),
  );
}
