// Resumen de Tesorería: el mes en curso, la cartera por edades y lo que
// falta por hacer, con un vistazo gráfico y su detalle.

import 'package:flutter/material.dart';

import 'tesoreria_graficos.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_widgets.dart';
import 'tesoreria_resumen_detalle.dart';

class ResumenTab extends StatelessWidget {
  const ResumenTab({super.key, required this.ctx, required this.irA});
  final TesoreriaCtx ctx;

  /// Abre otra pestaña por su nombre: terceros, presupuesto, cuentas, planillas.
  final ValueChanged<String> irA;

  @override
  Widget build(BuildContext context) {
    final periodo = periodoDe(ctx.hoy);
    final r = resumenPresupuestoMes(
      periodo: periodo,
      conceptos: ctx.conceptos,
      presupuesto: ctx.filas('presupuesto'),
      planillas: ctx.planillas,
      entradas: ctx.entradas,
      corte: ctx.hoyIso,
    );
    final cuentas = ctx.filas('cuentas');
    final porEdad = agruparCartera(
      cuentas,
      hoy: ctx.hoy,
      por: AgrupacionCartera.edad,
    );
    final totales = totalesPorEdad(porEdad);
    final cartera = totales.values.fold<int>(0, (a, b) => a + b);
    final vencida = cartera - (totales[kEdadesCartera.first] ?? 0);
    final egresos = r.salidas.where((f) => f.ejecutado != 0).toList()
      ..sort((a, b) => b.ejecutado.abs().compareTo(a.ejecutado.abs()));
    final mayorEgreso = egresos.isEmpty ? 1 : egresos.first.ejecutado.abs();
    // Socio no tiene otras pestañas a dónde ir.
    Widget? enlace(String texto, String clave) => ctx.esSocio
        ? null
        : TextButton(onPressed: () => irA(clave), child: Text(texto));
    final porCompletar = ctx.terceros
        .where(
          (t) =>
              t['conDatosPago'] == true &&
              ((t['faltantes'] as List?) ?? const []).isNotEmpty,
        )
        .length;
    final resultado = r.resultadoEjecutado;

    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        final graficoMes = _Tarjeta(
          titulo: 'Presupuesto y ejecución · ${mesLargo(periodo)}',
          accion: enlace('Ver detalle', 'presupuesto'),
          child: GraficoPresupuestoMes(r, alto: 220),
        );
        final graficoEdades = _Tarjeta(
          titulo: 'Cuentas por pagar por edades',
          accion: enlace('Ver detalle', 'cuentas'),
          child: cartera == 0
              ? const VacioTesoreria('Sin cuentas por pagar abiertas.')
              : GraficoEdades(totales, alto: 220),
        );
        return ListView(
          padding: EdgeInsets.all(amplia ? 24 : 16),
          children: [
            EncabezadoTesoreria(
              titulo: 'Resumen',
              acciones: [BotonPdfResumenTesoreria(ctx: ctx)],
              ayuda:
                  'Vista general de la empresa activa: presupuesto y ejecución '
                  'de todos los rubros del mes en curso, cuentas por pagar por '
                  'edades y egresos.${ctx.esSocio ? '' : ' Toca "Ver detalle" para ir a cada pestaña.'}',
            ),
            const SizedBox(height: 12),
            ActualizacionCarteraTesoreria(ctx: ctx),
            if (porCompletar > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.person_search_outlined),
                  onPressed: () => irA('terceros'),
                  label: Text(
                    '$porCompletar tercero${porCompletar == 1 ? '' : 's'} por completar',
                  ),
                ),
              ),
            const SizedBox(height: 12),
            FilaKpi([
              KpiTesoreria(
                titulo: 'Entradas del mes',
                valor: copTesoreria(r.entradasEjecutado, entero: true),
                detalle:
                    'de ${copTesoreria(r.entradasPresupuesto, entero: true)} presupuestado',
                avance: r.entradasPresupuesto > 0
                    ? r.entradasEjecutado / r.entradasPresupuesto
                    : null,
                icono: Icons.south_west,
                color: colorPresupuesto(context),
              ),
              KpiTesoreria(
                titulo: 'Egresos ejecutados',
                valor: copTesoreria(r.salidasEjecutado, entero: true),
                detalle:
                    'de ${copTesoreria(r.salidasPresupuesto, entero: true)} presupuestado',
                avance: r.salidasPresupuesto > 0
                    ? r.salidasEjecutado / r.salidasPresupuesto
                    : null,
                icono: Icons.north_east,
                color: colorEjecutado(context),
              ),
              KpiTesoreria(
                titulo: 'Caja neta ejecutada',
                valor: copTesoreria(resultado, entero: true),
                detalle:
                    'Caja neta presupuestada ${copTesoreria(r.resultadoPresupuestado, entero: true)}',
                icono: resultado >= 0 ? Icons.trending_up : Icons.trending_down,
                color: resultado >= 0
                    ? colorBueno(context)
                    : colorCritico(context),
              ),
              KpiTesoreria(
                titulo: 'Cuentas por pagar',
                valor: copTesoreria(cartera, entero: true),
                detalle: 'Vencido ${copTesoreria(vencida, entero: true)}',
                avance: cartera > 0 ? vencida / cartera : null,
                etiquetaAvance: 'vencido',
                icono: Icons.receipt_long_outlined,
                color: vencida > 0 ? colorCritico(context) : null,
              ),
            ]),
            const SizedBox(height: 16),
            DetalleResumenPresupuesto(
              resumen: r,
              graficos: [graficoMes, graficoEdades],
            ),
            const SizedBox(height: 16),
            _Tarjeta(
              titulo: 'Egresos del mes · ${copTesoreria(r.salidasEjecutado, entero: true)}',
              accion: enlace('Ver presupuesto', 'presupuesto'),
              child: egresos.isEmpty
                  ? const Text('Sin egresos ejecutados en el mes.')
                  : _BarrasEgresos(egresos, mayor: mayorEgreso, dosColumnas: amplia),
            ),
          ],
        );
      },
    );
  }
}

/// Todos los rubros con egresos, de mayor a menor; en Web amplia, en dos columnas.
class _BarrasEgresos extends StatelessWidget {
  const _BarrasEgresos(
    this.filas, {
    required this.mayor,
    required this.dosColumnas,
  });
  final List<FilaPresupuesto> filas;
  final int mayor;
  final bool dosColumnas;

  @override
  Widget build(BuildContext context) {
    Widget columna(Iterable<FilaPresupuesto> filas) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in filas)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 2,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text('${f.concepto['codigo']} · ${f.concepto['nombre']}'),
                    Text(
                      copTesoreria(f.ejecutado, entero: true),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: f.ejecutado.abs() / mayor,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                  color: colorEjecutado(context),
                ),
              ],
            ),
          ),
      ],
    );
    if (!dosColumnas || filas.length < 2) return columna(filas);
    final mitad = (filas.length + 1) ~/ 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: columna(filas.take(mitad))),
        const SizedBox(width: 32),
        Expanded(child: columna(filas.skip(mitad))),
      ],
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.child, this.accion});
  final String titulo;
  final Widget child;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Con texto grande la acción baja a la siguiente línea.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                titulo,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              ?accion,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}
