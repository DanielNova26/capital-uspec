import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../correo/correo_models.dart';
import '../correo/correo_service.dart';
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
  late final _roles = _db
      .collection('TBL_ROLES')
      .where('empresaId', isEqualTo: widget.empresaId)
      .get();
  late final Future<List<CorreoCuenta>> _buzones = CorreoService()
      .listarCuentas(widget.empresaId);
  String _gerenciaRolId = '';
  String _correoCuentaId = '';
  bool _resumenDiario = false;
  bool _resumenPdf = false;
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
        'gerenciaRolId': _gerenciaRolId,
        'correoCuentaId': _correoCuentaId,
        'resumenDiarioWhatsApp': _resumenDiario,
        'resumenDiarioPdf': _resumenPdf,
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
                'Tesorería',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              const Text(
                'Mientras la operación esté apagada, entran Desarrollo y el rol de Gerencia autorizado aquí. La edición del presupuesto requiere el rol de Gerencia seleccionado o acceso de Desarrollo.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Gerencia autorizada y Desarrollo: conceptos y presupuesto. '
                'Tesorería y Administrador documental: terceros, cuentas por pagar, planillas, pagos y avisos. Auditoría: consulta y firma. '
                'Administrador documental no modifica el presupuesto.',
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
                    _gerenciaRolId = '${config['gerenciaRolId'] ?? ''}';
                    _correoCuentaId = '${config['correoCuentaId'] ?? ''}';
                    _resumenDiario = config['resumenDiarioWhatsApp'] == true;
                    _resumenPdf = config['resumenDiarioPdf'] == true;
                    _inicializada = true;
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (dev) ...[
                        FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          future: _roles,
                          builder: (context, roles) {
                            if (roles.hasError) {
                              return const Text(
                                'No se pudieron consultar los roles de Gerencia.',
                              );
                            }
                            if (!roles.hasData) {
                              return const LinearProgressIndicator();
                            }
                            final opciones = roles.data!.docs
                                .where(
                                  (r) =>
                                      r.data()['moduleId'] ==
                                          'gerenciadashboard' &&
                                      r.data()['type'] == 'module_role',
                                )
                                .toList();
                            return DropdownButtonFormField<String>(
                              initialValue:
                                  opciones.any((r) => r.id == _gerenciaRolId)
                                  ? _gerenciaRolId
                                  : '',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText:
                                    'Rol de Gerencia que puede modificar presupuesto',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('Ninguno · solo Desarrollo'),
                                ),
                                for (final r in opciones)
                                  DropdownMenuItem(
                                    value: r.id,
                                    child: Text(
                                      '${r.data()['nombre']}${r.data()['enabled'] == false ? ' · Inactivo' : ''}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (v) => _gerenciaRolId = v ?? '',
                            );
                          },
                        ),
                        const SizedBox(height: 12),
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
                        const SizedBox(height: 12),
                        FutureBuilder<List<CorreoCuenta>>(
                          future: _buzones,
                          builder: (context, buzones) {
                            if (buzones.hasError) {
                              return const Text(
                                'No se pudieron consultar los buzones de Correo.',
                              );
                            }
                            if (!buzones.hasData) {
                              return const LinearProgressIndicator();
                            }
                            final lista = buzones.data!;
                            return DropdownButtonFormField<String>(
                              initialValue:
                                  lista.any((c) => c.id == _correoCuentaId)
                                  ? _correoCuentaId
                                  : '',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText:
                                    'Buzón que envía los avisos de pago a terceros',
                                helperText:
                                    'Buzones conectados en el módulo Correo de esta empresa.',
                                helperMaxLines: 2,
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('Sin buzón · no se envían avisos'),
                                ),
                                for (final c in lista)
                                  DropdownMenuItem(
                                    value: c.id,
                                    child: Text(
                                      '${c.nombre} · ${c.email}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (v) => _correoCuentaId = v ?? '',
                            );
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Resumen diario del presupuesto por WhatsApp',
                          ),
                          subtitle: const Text(
                            'A las 8:00 a. m., con corte al día anterior. Asigna la lista en Admin › WhatsApp › Tesorería · presupuesto diario.',
                          ),
                          value: _resumenDiario,
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _resumenDiario = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Adjuntar PDF al resumen diario'),
                          subtitle: const Text('Usa la plantilla «Tesorería · resumen con PDF». Debe estar aprobada en Meta. Conserva la lista de presupuesto diario.'),
                          value: _resumenPdf,
                          onChanged: _busy ? null : (v) => setState(() => _resumenPdf = v),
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
                              : 'Acceso inicial reservado al rol de Gerencia autorizado y Desarrollo.',
                        ),
                      if (dev ||
                          (userHasApp(
                                actor,
                                'gerenciadashboard',
                                empresaId: widget.empresaId,
                              ) &&
                              _gerenciaRolId.isNotEmpty &&
                              getUserCompanyDetail(
                                    actor,
                                    widget.empresaId,
                                  )?['rolGerenciaId'] ==
                                  _gerenciaRolId) ||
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
                          label: const Text('Abrir Tesorería'),
                        ),
                        if (dev || (_gerenciaRolId.isNotEmpty &&
                            getUserCompanyDetail(actor, widget.empresaId)?['rolGerenciaId'] == _gerenciaRolId &&
                            userHasApp(actor, 'gerenciadashboard', empresaId: widget.empresaId)))
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => PpTesoreriaScreen(
                                  userId: widget.userId,
                                  empresaId: widget.empresaId,
                                  abrirConceptos: true,
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.category_outlined),
                            label: const Text('Copiar y editar conceptos'),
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
