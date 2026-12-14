const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const admin = require('firebase-admin');
const {initializeTestEnvironment, assertFails} = require('@firebase/rules-unit-testing');
const {doc, setDoc, getDoc} = require('firebase/firestore');
const {operarTesoreria} = require('../lib/pp_tesoreria');
const {sha256} = require('../lib/security_policy');
let env, db;
const empresaId = 'A';
const contexto = (id) => ({auth: {uid: `todo_${sha256(id)}`, token: {userDocId: id, authVersion: 2}}});
const operar = (id, accion, datos = {}, empresa = empresaId) => operarTesoreria({empresaId: empresa, accion, datos}, contexto(id));
const ficha = (rol) => ({empresaId, empresas: ['A', 'B'], appsPorEmpresa: true,
  empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: rol, rolPlanillasId: `A_${rol}`}, B: {apps: []}}});
test.before(async () => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST, 'Estas pruebas requieren el emulador.');
  const projectId = 'demo-pp-tesoreria';
  env = await initializeTestEnvironment({projectId, firestore: {rules: fs.readFileSync(path.resolve(__dirname, '../../firestore.rules'), 'utf8')}});
  admin.initializeApp({projectId}); db = admin.firestore();
  await db.doc('TBL_USUARIOS/dev').set({empresaId, desarrollador: true});
  for (const rol of ['tesoreria', 'auditoria', 'gerencia', 'admin_doc']) {
    await db.doc(`TBL_USUARIOS/${rol}`).set(ficha(rol));
    await db.doc(`TBL_ROLES/A_${rol}`).set({empresaId, type: 'module_role', moduleId: 'planillaspagodashboard', enabled: true, baseRole: rol});
  }
  await db.doc('TBL_USUARIOS/gerencia').update({'empresasDetalle.A.rolGerenciaId': 'A_general',
    'empresasDetalle.A.apps': ['planillaspagodashboard', 'gerenciadashboard']});
  await db.doc('TBL_USUARIOS/solo_firma').set(ficha('gerencia'));
  await db.doc('TBL_ROLES/A_general').set({empresaId, type: 'module_role', moduleId: 'gerenciadashboard', enabled: true});
  await db.doc('TBL_EMPRESAS/A').set({nombre: 'Empresa A'});
  await db.doc('TBL_APPS/A_planillaspagodashboard').set({empresaId, enabled: true});
  await db.doc('TBL_COMPRAS_PROVEEDORES/prov').set({empresaId, nit: '001234567', razonSocial: 'Proveedor local', activo: true});
  await db.doc('TBL_PAGOS_BENEFICIARIOS/A_001234567').set({empresaId, cedula: '001234567', email: 'pagos@example.com'});
  await db.doc('TBL_PAGOS_BENEFICIARIOS_CUENTA/A_001234567').set({empresaId, numeroCuenta: '000987654'});
});
test.after(async () => { await env?.cleanup(); await Promise.all(admin.apps.map((a) => a.delete())); });

test('flujo de presupuesto, carga, reservas, anulación y aislamiento de empresa', async () => {
  await assert.rejects(operar('tesoreria', 'cargar'), /Acceso inicial/);
  await assert.rejects(operar('solo_firma', 'guardarConcepto', {codigo: 'NO', nombre: 'No autorizado', tipo: 'salida'}), /presupuesto/);
  await operar('dev', 'configurar', {operacionHabilitada: false, empresaExcel: 'Empresa A histórica', gerenciaRolId: 'A_general'});
  const c = await operar('gerencia', 'guardarConcepto', {codigo: 'PROV', nombre: 'Proveedores', tipo: 'salida'});
  await assert.rejects(operar('admin_doc', 'guardarPresupuesto', {conceptoId: c.id}), /presupuesto/);
  await operar('dev', 'configurar', {operacionHabilitada: true, empresaExcel: 'Empresa A histórica'});
  assert.equal((await operar('solo_firma', 'cargar')).puedeEditarPresupuesto, false);
  await assert.rejects(operar('solo_firma', 'guardarPresupuesto', {conceptoId: c.id}), /presupuesto/);
  await assert.rejects(operar('tesoreria', 'guardarPresupuesto', {conceptoId: c.id}), /presupuesto/);
  await operar('gerencia', 'guardarPresupuesto', {conceptoId: c.id, periodo: '2026-12', valorCentavos: 100000, motivo: 'Inicial', revision: 0});
  await assert.rejects(operar('gerencia', 'guardarPresupuesto', {conceptoId: c.id, periodo: '2026-12', valorCentavos: 0, motivo: 'Revisión antigua', revision: 0}), /presupuesto cambió/);
  await operar('gerencia', 'guardarPresupuesto', {conceptoId: c.id, periodo: '2026-12', valorCentavos: 0, motivo: 'Ajuste a cero', revision: 1});
  const fila = {empresaOrigen: 'Empresa A histórica', nit: '001234567', factura: 'FAC 1', vencimiento: '2026-12-14', saldoCentavos: 12500, conceptoId: c.id};
  await assert.rejects(operar('tesoreria', 'importarCuentas', {filas: [{...fila, empresaOrigen: 'Empresa B'}]}), /otra empresa/);
  await assert.rejects(operar('tesoreria', 'importarCuentas', {filas: [{...fila, vencimiento: '2026-02-30'}]}), /Fecha/);
  assert.deepEqual(await operar('tesoreria', 'importarCuentas', {filas: [fila]}), {creadas: 1, omitidas: 0});
  assert.deepEqual(await operar('tesoreria', 'importarCuentas', {filas: [{...fila, saldoCentavos: 1}]}), {creadas: 0, omitidas: 1});
  const datos = await operar('gerencia', 'cargar');
  assert.equal(datos.cuentas[0].saldoCentavos, 12500);
  assert.equal(datos.proveedores[0].numeroCuenta, '');
  assert.equal((await operar('dev', 'cargar')).proveedores[0].numeroCuenta, '000987654');
  const crear = {cuentaIds: datos.cuentas.map((f) => f.id), nombre: 'Semana 50', banco: 'BBVA', periodo: '2026-12', totalCentavos: 1};
  const carreras = await Promise.allSettled([operar('tesoreria', 'crearBorrador', crear), operar('tesoreria', 'crearBorrador', crear)]);
  assert.equal(carreras.filter((r) => r.status === 'fulfilled').length, 1);
  const estado = await operar('gerencia', 'cargar');
  assert.equal(estado.borradores[0].totalCentavos, 12500);
  assert.equal(estado.cuentas[0].estado, 'reservada');
  assert.equal(estado.borradores.length, 1);
  await assert.rejects(operar('tesoreria', 'anularBorrador', {id: estado.borradores[0].id}, 'B'));
  await operar('tesoreria', 'anularBorrador', {id: estado.borradores[0].id});
  assert.equal((await operar('gerencia', 'cargar')).cuentas[0].estado, 'pendiente');
  await assert.rejects(operar('tesoreria', 'anularBorrador', {id: estado.borradores[0].id}), /ya anulado/);
  const audit = await db.collection('TBL_PP_TESORERIA_AUDITORIA').where('empresaId', '==', 'A').get();
  assert.ok(audit.docs.some((d) => d.data().motivo === 'Ajuste a cero'));
});

test('los datos nuevos nunca se leen o escriben desde el fallback del cliente', async () => {
  const cliente = env.authenticatedContext('dev', {userDocId: 'dev', authVersion: 2}).firestore();
  for (const tabla of ['CONCEPTOS', 'PRESUPUESTO', 'CXP', 'BORRADORES', 'TESORERIA_AUDITORIA', 'TESORERIA_CONFIG']) {
    await assertFails(setDoc(doc(cliente, `TBL_PP_${tabla}/forjado`), {empresaId: 'A', valorCentavos: 1}));
    if (tabla !== 'TESORERIA_CONFIG') await assertFails(getDoc(doc(cliente, `TBL_PP_${tabla}/forjado`)));
  }
});

test('revocación y nueva concesión sin nivel no recuperan Gerencia ni una cuenta desactivada', async () => {
  await db.doc('TBL_USUARIOS/revocado').set({...ficha('gerencia'),
    empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: '', rolPlanillasId: ''}}});
  await assert.rejects(operar('revocado', 'cargar'), /presupuesto/);
  await db.doc('TBL_USUARIOS/inactivo').set({...ficha('gerencia'), activo: false});
  await assert.rejects(operar('inactivo', 'cargar'), /presupuesto/);
  const falso = contexto('gerencia'); falso.auth.uid = 'otro';
  await assert.rejects(operarTesoreria({empresaId, accion: 'cargar'}, falso), /sesión segura/);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled: false});
  await assert.rejects(operar('gerencia', 'cargar'), /presupuesto/);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled: true, baseRole: 'auditoria'});
  await assert.rejects(operar('gerencia', 'cargar'), /presupuesto/);
  await db.doc('TBL_ROLES/A_gerencia').update({baseRole: 'gerencia'});
  assert.equal((await operar('gerencia', 'cargar')).nivel, 'gerencia');
  await db.doc('TBL_ROLES/A_general').update({enabled: false});
  assert.equal((await operar('gerencia', 'cargar')).puedeEditarPresupuesto, false);
  await assert.rejects(operar('gerencia', 'guardarPresupuesto', {}), /presupuesto/);
});
