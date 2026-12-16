import 'package:flutter/material.dart';

import '../../core/guarded_module_page.dart';
import '../gd_firmas_screen.dart';
import 'pp_dashboard_screen.dart';
import 'tesoreria/tesoreria_screen.dart';

const kPlanillasPagoAppId = 'planillaspagodashboard';

/// Módulo Tesorería (antes Planillas de Pago). Abre las pestañas de Tesorería;
/// quien no tiene Tesorería habilitada en la empresa sigue viendo las firmas
/// de planillas como siempre.
class PlanillasPagoModuleScreen extends StatelessWidget {
  final String userId;
  final String empresaId;

  const PlanillasPagoModuleScreen({
    super.key,
    required this.userId,
    required this.empresaId,
  });

  @override
  Widget build(BuildContext context) {
    void abrirIdentidad() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GdFirmasScreen(empresaId: empresaId, userId: userId),
      ),
    );
    return GuardedModulePage(
      userIdentity: userId,
      appId: kPlanillasPagoAppId,
      pageTitle: 'Tesorería',
      fallbackEmpresaId: empresaId,
      child: TesoreriaInicio(
        userId: userId,
        empresaId: empresaId,
        onOpenIdentity: abrirIdentidad,
        sinTesoreria: (_) => PpDashboardScreen(
          userId: userId,
          empresaId: empresaId,
          onOpenIdentity: abrirIdentidad,
        ),
      ),
    );
  }
}
