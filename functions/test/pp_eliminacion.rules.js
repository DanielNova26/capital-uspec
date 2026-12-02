const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {initializeTestEnvironment, assertSucceeds, assertFails} = require('@firebase/rules-unit-testing');
const {doc, setDoc, deleteDoc, getDoc, getDocs, collection, where, query,
  serverTimestamp, writeBatch} = require('firebase/firestore');

let env;
const auth = id => env.authenticatedContext(id, {authVersion: 2, userDocId: id}).firestore();
const person = (rol, empresas = ['A', 'B'], extra = {}) => ({
  empresaId: empresas[0], empresas, appsPorEmpresa: true,
  empresasDetalle: Object.fromEntries(empresas.map(e => [e, {
    activo: true, apps: ['planillaspagodashboard'], rolPlanillas: rol,
  }])), ...extra,
});
const restantes = (db, empresaId = 'B') => getDocs(query(
  collection(db, 'TBL_PP_PLANILLAS'), where('empresaId', '==', empresaId), where('loteId', '==', 'l'),
));

test.before(async () => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST);
  env = await initializeTestEnvironment({projectId: 'demo-pp-delete', firestore: {
    rules: fs.readFileSync(path.resolve(__dirname, process.env.PP_RULES_PATH || '../../firestore.rules'), 'utf8'),
  }});
});
test.after(async () => env?.cleanup());
test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c => {
    const db = c.firestore();
    for (const [id, data] of Object.entries({
      dev: person('', ['A', 'B'], {roleId: 'A_rutas_desarrollador', role: 'rutas_desarrollador'}),
      local: person('', ['A', 'B'], {empresasDetalle: {A: {roleKey: 'desarrollador'}, B: {roleKey: 'desarrollador'}}}),
      admin: person('admin_doc'), tesoreria: person('tesoreria'),
      auditoria: person('auditoria'), gerencia: person('gerencia'),
      ajeno: person('admin_doc', ['A']),
      inactivo: person('admin_doc', ['A', 'B'], {activo: false}),
      revocado: person('', ['A', 'B'], {rolPlanillas: 'admin_doc'}),
      sinApp: person('admin_doc', ['B'], {empresasDetalle: {B: {
        activo: true, apps: [], rolPlanillas: 'admin_doc', rolPlanillasId: 'B_mod_planillas_admin',
      }}}),
      historico: {empresaId: 'B', empresas: ['B'], rolPlanillas: 'admin_doc'},
    })) await setDoc(doc(db, `TBL_USUARIOS/${id}`), data);
    await setDoc(doc(db, 'TBL_PP_PLANILLAS/p'), {empresaId: 'B', loteId: 'l', estado: 'rechazada'});
    await setDoc(doc(db, 'TBL_PP_LOTES/l'), {empresaId: 'B', totalPlanillas: 1, estado: 'completado'});
    for (const cache of ['_render_pages', '_pdf_base_chunks', '_pdf_base_inline']) {
      await setDoc(doc(db, `TBL_PP_PLANILLAS/p/${cache}/0`), {empresaId: 'B', contenido: 'cache'});
    }
    await setDoc(doc(db, 'TBL_PP_FLUJO/evento'), {empresaId: 'B', planillaId: 'p', accion: 'rechazado_auditoria'});
  });
});

for (const id of ['dev', 'local', 'admin', 'historico']) {
  test(`${id}: elimina cachés, planilla y lote vacío de su empresa habilitada`, async () => {
    const db = auth(id);
    for (const cache of ['_render_pages', '_pdf_base_chunks', '_pdf_base_inline']) {
      const docs = await assertSucceeds(getDocs(collection(db, `TBL_PP_PLANILLAS/p/${cache}`)));
      const batch = writeBatch(db);
      for (const item of docs.docs) batch.delete(item.ref);
      await assertSucceeds(batch.commit());
    }
    await assertSucceeds(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
    await assertSucceeds(getDoc(doc(db, 'TBL_PP_LOTES/l')));
    assert.equal((await assertSucceeds(restantes(db))).size, 0);
    await assertSucceeds(deleteDoc(doc(db, 'TBL_PP_LOTES/l')));
    assert.equal((await assertSucceeds(getDoc(doc(db, 'TBL_PP_FLUJO/evento')))).exists(), true);
    await assertFails(deleteDoc(doc(db, 'TBL_PP_FLUJO/evento')));
  });
}

test('el cliente histórico consulta solo por lote y recibe permission-denied después de borrar', async () => {
  const db = auth('dev');
  await assertSucceeds(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
  // Antes del 10 nov el cliente no enviaba empresaId al reconciliar el lote.
  // Las reglas no filtran resultados; ni Desarrollo puede demostrar aquí
  // que cada documento tiene una empresa válida/habilitada.
  await assertFails(getDocs(query(collection(db, 'TBL_PP_PLANILLAS'), where('loteId', '==', 'l'))));
  assert.equal((await assertSucceeds(restantes(db))).size, 0);
  assert.equal((await assertSucceeds(getDoc(doc(db, 'TBL_PP_LOTES/l')))).exists(), true);
});

test('reconcilia un lote con planillas restantes sin cambiar de empresa', async () => {
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), 'TBL_PP_PLANILLAS/otra'), {
    empresaId: 'B', loteId: 'l', estado: 'firmada',
  }));
  const db = auth('admin');
  await assertSucceeds(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
  assert.equal((await assertSucceeds(restantes(db))).size, 1);
  await assertSucceeds(setDoc(doc(db, 'TBL_PP_LOTES/l'), {
    empresaId: 'B', totalPlanillas: 1, totalPdfs: 1, planillasFirmadas: 1,
    planillasRechazadas: 0, estado: 'completado', updatedAt: serverTimestamp(),
  }, {merge: true}));
  await assertFails(setDoc(doc(db, 'TBL_PP_LOTES/l'), {empresaId: 'A'}, {merge: true}));
});

test('rechaza eliminación por niveles operativos, empresa ajena, inactividad y acceso retirado', async () => {
  for (const id of ['tesoreria', 'auditoria', 'gerencia', 'ajeno', 'inactivo', 'revocado', 'sinApp']) {
    const db = auth(id);
    await assertFails(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
    await assertFails(deleteDoc(doc(db, 'TBL_PP_LOTES/l')));
  }
  await assertFails(deleteDoc(doc(env.unauthenticatedContext().firestore(), 'TBL_PP_PLANILLAS/p')));
});

test('reactivar la app sin nivel no recupera el antiguo admin documental', async () => {
  const db = auth('revocado');
  await assertFails(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), 'TBL_USUARIOS/revocado'), person('tesoreria')));
  await assertFails(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), 'TBL_USUARIOS/revocado'), person('admin_doc')));
  await assertSucceeds(deleteDoc(doc(db, 'TBL_PP_PLANILLAS/p')));
});
