import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../gestion_documental/planillas/pp_role_access.dart';
import '../gestion_documental/planillas/tesoreria/tesoreria_screen.dart';
import '../gestion_documental/planillas/tesoreria/tesoreria_service.dart';
import '../utils/user_company.dart';

class TesoreriaAdminCard extends StatefulWidget {
  const TesoreriaAdminCard({
    super.key,
    required this.userId,
    required this.empresaId,
  });
  final String userId;
  final String empresaId;
  @override
  State<TesoreriaAdminCard> createState() => _TesoreriaAdminCardState();
}

class _TesoreriaAdminCardState extends State<TesoreriaAdminCard> {
  late final _db = FirebaseFirestore.instance;
  late final _user = _db.collection('TBL_USUARIOS').doc(widget.userId).get();
  late final _config = _db
      .collection('TBL_PP_TESORERIA_CONFIG')
      .doc(widget.empresaId)
      .snapshots();
  final _empresaExcel = TextEditingController();
  bool _busy = false;
  bool _inicializada = false;
  bool _operacion = false;
  @override
  void dispose() {
    _empresaExcel.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _busy = true);
    try {
      await TesoreriaService(widget.empresaId).operar('configurar', {
        'operacionHabilitada': _operacion,
        'empresaExcel': _empresaExcel.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Configuración de tesorería guardada.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    future: _user,
    builder: (context, user) {
      final actor = user.data?.data() ?? {};
      final dev = isDeveloperUser(actor, empresaId: widget.empresaId);
      final nivel = ppCanAccess(actor, widget.empresaId)
          ? resolvePpPlanillasRole(actor, widget.empresaId)
          : null;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Presupuesto y tesorería · En ejecución',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              const Text(
                'Usa la misma app y los roles de Planillas. No requiere otra asignación. Acceso inicial: nivel Gerencia de Planillas y Desarrollo.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Gerencia y Desarrollo: conceptos y ajustes del presupuesto con motivo e historial. '
                'Tesorería y Administrador documental: cuentas por pagar y borradores. Auditoría: consulta. '
                'La firma conserva sus etapas actuales. Administrador documental no puede modificar el presupuesto.',
              ),
              const SizedBox(height: 12),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _config,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return const Text(
                      'No se pudo consultar la configuración. Revisa tu acceso a Admin en esta empresa.',
                    );
                  }
                  if (!snap.hasData) return const LinearProgressIndicator();
                  final config = snap.data?.data() ?? {};
                  if (!_inicializada) {
                    _empresaExcel.text = '${config['empresaExcel'] ?? ''}';
                    _operacion = config['operacionHabilitada'] == true;
                    _inicializada = true;
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (dev) ...[
                        TextField(
                          controller: _empresaExcel,
                          decoration: const InputDecoration(
                            labelText:
                                'Nombre exacto de esta empresa en el Excel histórico',
                            helperText:
                                'Vincula solo la razón social de la empresa activa.',
                            helperMaxLines: 2,
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Habilitar también a los demás roles de Planillas',
                          ),
                          subtitle: const Text(
                            'Apagado: solo Gerencia y Desarrollo. Encendido: Tesorería, Auditoría y Administrador documental, con sus permisos.',
                          ),
                          value: _operacion,
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _operacion = v),
                        ),
                        FilledButton(
                          onPressed: _busy ? null : _guardar,
                          child: const Text('Guardar configuración'),
                        ),
                      ] else
                        Text(
                          config['operacionHabilitada'] == true
                              ? 'Operación habilitada para los roles de Planillas.'
                              : 'Acceso inicial reservado a Gerencia y Desarrollo.',
                        ),
                      if (dev ||
                          nivel == 'gerencia' ||
                          (config['operacionHabilitada'] == true &&
                              nivel != null)) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PpTesoreriaScreen(
                                userId: widget.userId,
                                empresaId: widget.empresaId,
                              ),
                            ),
                          ),
                          icon: const Icon(
                            Icons.account_balance_wallet_outlined,
                          ),
                          label: const Text('Abrir presupuesto y tesorería'),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}
