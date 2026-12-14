const test = require('node:test');
const assert = require('node:assert/strict');
const p = require('../lib/pp_tesoreria_policy');

const user = (rol) => ({empresaId: 'A', empresas: ['A', 'B'], appsPorEmpresa: true,
  empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: rol}, B: {apps: []}}});

test('presupuesto: solo Gerencia y Desarrollo; el piloto no habilita otros niveles', () => {
  for (const nivel of ['tesoreria', 'auditoria', 'admin_doc', '', 'administrador']) {
    assert.equal(p.permisoTesoreria(nivel, 'guardarPresupuesto', true), false);
  }
  assert.equal(p.permisoTesoreria('gerencia', 'guardarPresupuesto'), false);
  assert.equal(p.permisoTesoreria('gerencia', 'guardarPresupuesto', false, true), true);
  assert.equal(p.permisoTesoreria('desarrollador', 'guardarPresupuesto'), true);
  assert.equal(p.permisoTesoreria('tesoreria', 'importarCuentas'), false);
  assert.equal(p.permisoTesoreria('tesoreria', 'importarCuentas', true), true);
  assert.equal(p.permisoTesoreria('gerencia', 'crearBorrador', true), false);
  assert.equal(p.permisoTesoreria('admin_doc', 'configurar', true), false);
  assert.equal(p.permisoTesoreria('desarrollador', 'registrarPago', true), false);
});

test('firma Gerencia no concede presupuesto: exige el rol canónico autorizado y app de Gerencia', () => {
  const u = user('gerencia');
  const config = {gerenciaRolId: 'A_general'};
  const rol = {empresaId: 'A', type: 'module_role', moduleId: 'gerenciadashboard', enabled: true};
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, rol), false);
  u.empresasDetalle.A.rolGerenciaId = 'A_general';
  u.empresasDetalle.A.apps.push('gerenciadashboard');
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, rol), true);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'B', config, rol), false);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, {...rol, enabled: false}), false);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', {gerenciaRolId: 'otro'}, rol), false);
});

test('empresa secundaria, rol histórico, revocación, reactivación y cuenta inactiva', () => {
  const u = user('gerencia');
  assert.equal(p.nivelTesoreria(u, 'A'), 'gerencia');
  assert.equal(p.nivelTesoreria(u, 'B'), '');
  assert.equal(p.nivelTesoreria({...u, rolPlanillas: 'gerencia', empresasDetalle: {A: {rolPlanillas: ''}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({empresaId: 'A', rolPlanillas: 'gerencia'}, 'A'), 'gerencia');
  assert.equal(p.nivelTesoreria({...u, activo: false}, 'A'), '');
  assert.equal(p.nivelTesoreria({...u, empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: '', rolPlanillasId: ''}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({...u, empresasDetalle: {A: {apps: [], rolPlanillas: 'gerencia', rolPlanillasId: 'A_ger'}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({desarrollador: true, empresasDetalle: {A: {estadoLaboral: 'inactivo'}}}, 'A'), '');
});

test('app canónica, alias histórico y habilitación coherentes con Home y Admin', () => {
  assert.equal(p.appTesoreriaHabilitada([], 'A'), true);
  assert.equal(p.appTesoreriaHabilitada([{id: 'A_planillas', enabled: false}], 'A'), false);
  assert.equal(p.appTesoreriaHabilitada([{id: 'A_planillas', enabled: false},
    {id: 'A_planillaspagodashboard', enabled: true}], 'A'), true);
  assert.equal(p.appTesoreriaHabilitada([{id: 'viejo', appId: 'planillas', enabled: false, updatedAt: {toMillis: () => 2}},
    {id: 'mas_viejo', appId: 'planillas', enabled: true, updatedAt: {toMillis: () => 1}}], 'A'), false);
});

test('un rol inactivo o cambiado no conserva capacidades antiguas mientras sincroniza', () => {
  const r = {empresaId: 'A', moduleId: 'planillaspagodashboard', type: 'module_role', baseRole: 'gerencia', enabled: true};
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', r), true);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', {...r, enabled: false}), false);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', {...r, baseRole: 'auditoria'}), false);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'B', r), false);
});

test('selección múltiple usa saldos del servidor y rechaza duplicados/reservas', () => {
  const cuentas = [{id: '1', estado: 'pendiente', saldoCentavos: 12345}, {id: '2', estado: 'pendiente', saldoCentavos: 1}];
  assert.equal(p.seleccionarCuentas(['1', '2'], cuentas, '2026-12').totalCentavos, 12346);
  assert.throws(() => p.seleccionarCuentas(['1', '1'], cuentas, '2026-12'));
  assert.throws(() => p.seleccionarCuentas(['1'], [{...cuentas[0], borradorId: 'previo'}], '2026-12'));
  assert.throws(() => p.seleccionarCuentas(['3'], cuentas, '2026-12'));
  assert.throws(() => p.centavosTesoreria(1.5));
  assert.throws(() => p.centavosTesoreria(-1));
  assert.throws(() => p.periodoTesoreria('2026-13'));
  assert.equal(p.centavosTesoreria(0, true), 0);
});
