const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createHash, scryptSync} = require('node:crypto');
const admin = require('firebase-admin');
const {securityRegistrarUsuarioNuevo} = require('../lib/security_admin');
const {initializeTestEnvironment, assertSucceeds, assertFails} = require('@firebase/rules-unit-testing');
const {doc, setDoc, updateDoc, getDoc, runTransaction, writeBatch, serverTimestamp} = require('firebase/firestore');

let env;
const auth = id => env.authenticatedContext(id, {authVersion: 2, userDocId: id}).firestore();
const levels = ['consulta', 'solicitante', 'reclutador', 'gestor', 'administrador'];
const person = (id, company = 'A') => ({
  usuario: id, cedula: id, nombres: 'Persona de prueba', apellidos: '',
  empresaId: company, empresas: [company], estado: 'activo',
  empresasDetalle: {[company]: {estadoLaboral: 'activo', apps: ['tareasdashboard']}},
  appsPorEmpresa: true, apps: ['tareasdashboard'], role: 'usuario',
});
const scoped = {cargo: 'Auxiliar', cargoId: 'cargoA', area: 'Operaciones', areaNombre: 'Operaciones',
  areaId: 'areaA', correo: 'prueba@example.invalid', jefeId: '', jefeNombre: '', cargoJefe: '',
  centroId: 'centroA', centroCostos: 'Centro A', centrosOperacionIds: ['centroA'],
  centrosOperacionNombres: ['Centro A'], centroOperacionId: 'centroA', centroOperacion: 'Centro A',
  centrosTrabajoIds: [], centrosTrabajoNombres: [], centroTrabajoId: '', centroTrabajo: '',
  gruposInterventoria: [], estadoLaboral: 'activo'};

test.before(async () => {
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST, 'Usa el emulador.');
  if (!admin.apps.length) admin.initializeApp({projectId: 'demo-talento-personal'});
  env = await initializeTestEnvironment({projectId: 'demo-talento-personal', firestore: {
    rules: fs.readFileSync(process.env.TALENTO_RULES_FILE || path.resolve(__dirname, '../../firestore.rules'), 'utf8'),
  }});
  await env.withSecurityRulesDisabled(async c => {
    for (const id of [...levels, 'historico', 'sinApp', 'inhabilitado', 'admin']) {
      await setDoc(doc(c.firestore(), `TBL_USUARIOS/${id}`), {
        ...person(id), ultimaEmpresaId: 'A', empresas: ['A', 'B'],
        empresasDetalle: {
          A: {activo: true, estadoLaboral: id === 'inhabilitado' ? 'inactivo' : 'activo',
            roleKey: 'colaborador', roleId: 'A_colaborador',
            apps: id === 'sinApp' ? [] : [id === 'admin' ? 'admindashboard' : 'talentohumanodashboard']},
          B: {activo: true, apps: ['talentohumanodashboard']},
        },
      });
      if (id !== 'historico') await setDoc(doc(c.firestore(), `TBL_TALENTO_HUMANO_ROLES/A_${id}`), {
        empresaId: 'A', userId: id, rol: levels.includes(id) ? id : 'administrador',
      });
      await setDoc(doc(c.firestore(), `TBL_TALENTO_HUMANO_ROLES/B_${id}`), {
        empresaId: 'B', userId: id, rol: 'consulta',
      });
    }
    await setDoc(doc(c.firestore(), 'TBL_USUARIOS/empleado'), person('empleado'));
    await setDoc(doc(c.firestore(), 'TBL_USUARIOS/ajeno'), person('ajeno', 'B'));
    await setDoc(doc(c.firestore(), 'TBL_USUARIOS/multi'), {
      ...person('multi', 'B'), empresas: ['B', 'A'],
      empresasDetalle: {A: {apps: ['tareasdashboard']}, B: {cargo: 'Intacto', apps: ['admindashboard']}},
    });
    await setDoc(doc(c.firestore(), 'TBL_TH_REQUERIMIENTOS_PERSONAL/vacante'), {
      empresaId: 'A', cargo: 'Auxiliar', cantidad: 1, etapa: 'documentos', candidatos: [], contratados: [],
    });
  });
});
test.after(async () => {
  await env?.cleanup();
  await Promise.all(admin.apps.map(app => app.delete()));
});

test('contratación crea usuario sin secretos y cierra la vacante en una transacción', async () => {
  const db = auth('reclutador');
  await assertSucceeds(runTransaction(db, async tx => {
    const req = doc(db, 'TBL_TH_REQUERIMIENTOS_PERSONAL/vacante');
    const user = doc(db, 'TBL_USUARIOS/12345');
    await tx.get(req);
    assert.equal((await tx.get(user)).exists(), false);
    tx.set(user, {...person('12345'), tipoDocumento: 'CC', estadoLaboral: 'activo',
      empresasDetalle: {A: {cargo: 'Auxiliar', cargoNombre: 'Auxiliar', centroCostos: 'Centro A',
        estado: 'activo', estadoLaboral: 'activo', fechaIngreso: new Date(), apps: ['tareasdashboard']}},
      createdAt: serverTimestamp(), updatedAt: serverTimestamp()});
    tx.update(req, {etapa: 'contratado', estado: 'contratado', cantidadContratada: 1,
      contratados: [{documento: '12345'}], candidatos: [{documento: '12345', etapa: 'contratado'}],
      actualizadoPor: 'reclutador', updatedAt: serverTimestamp()});
  }));
  assert.equal((await getDoc(doc(db, 'TBL_TH_REQUERIMIENTOS_PERSONAL/vacante'))).data().cantidadContratada, 1);
  // Ejecutar el disparador real sobre la ficha sin contraseña: el alta debe
  // producir la credencial privada y seguir sin secretos en TBL_USUARIOS.
  const userRef = admin.firestore().doc('TBL_USUARIOS/12345');
  await securityRegistrarUsuarioNuevo.run(await userRef.get(), {});
  const key = createHash('sha256').update('todo-auth:12345').digest('hex');
  const privateRef = admin.firestore().doc(`TBL_AUTH_CREDENTIALS/${key}`);
  const credential = (await privateRef.get()).data();
  const salt = Buffer.from(credential.passwordSalt, 'base64');
  assert.equal(credential.passwordHash, scryptSync('123456', salt, 64).toString('base64'));
  const user = (await userRef.get()).data();
  assert.equal(user.password, undefined);
  assert.equal(user.authVersion, 2);
  assert.equal(user.needsPasswordChange, true);
  // Una entrega repetida del evento no reemplaza una credencial existente.
  await securityRegistrarUsuarioNuevo.run(await userRef.get(), {});
  assert.deepEqual((await privateRef.get()).data(), credential);
});

test('Personal guarda ficha, estructura y espejo de empleados en un mismo lote', async () => {
  const db = auth('gestor');
  const batch = writeBatch(db);
  batch.update(doc(db, 'TBL_USUARIOS/empleado'), {cedula: 'empleado', empresas: ['A'],
    ...Object.fromEntries(Object.entries(scoped).filter(([k]) => k !== 'estadoLaboral')),
    ...Object.fromEntries(Object.entries(scoped).map(([k, v]) => [`empresasDetalle.A.${k}`, v])),
    updatedAt: serverTimestamp()});
  batch.set(doc(db, 'TBL_ESTRUCTURA_ORGANIZACIONAL/empleado'), {
    cedula: 'empleado', empresaId: 'A', empresas: ['A'], nombre: 'Persona',
    ...scoped, empresasDetalle: {A: scoped}, updatedAt: serverTimestamp()});
  batch.set(doc(db, 'TBL_EMPLEADOS/A_empleado'), {empresaId: 'A', cedula: 'empleado', ...scoped});
  await assertSucceeds(batch.commit());
});

test('alta desde Personal no necesita app Admin ni contraseña en texto plano', async () => {
  const db = auth('gestor');
  await assertSucceeds(setDoc(doc(db, 'TBL_USUARIOS/alta_personal'), {
    usuario: 'alta_personal', cedula: 'alta_personal', tipo_documento: 'CC',
    nombre: 'Persona', nombres: 'Persona', apellidos: '', empresaId: 'A', empresas: ['A'],
    ...Object.fromEntries(Object.entries(scoped).filter(([k]) => k !== 'estadoLaboral')),
    empresasDetalle: {A: scoped}, estado: 'activo', createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
  }));
});

test('consulta, solicitante, app revocada e inhabilitación no permiten altas ni cambios laborales', async () => {
  for (const id of ['consulta', 'solicitante', 'sinApp', 'inhabilitado']) {
    await assertFails(setDoc(doc(auth(id), `TBL_USUARIOS/alta_${id}`), person(`alta_${id}`)));
    await assertFails(updateDoc(doc(auth(id), 'TBL_USUARIOS/empleado'), {'empresasDetalle.A.cargo': 'No permitido'}));
  }
  for (const id of ['historico', 'administrador', 'admin']) {
    await assertSucceeds(setDoc(doc(auth(id), `TBL_USUARIOS/alta_${id}`), person(`alta_${id}`)));
  }
});

test('empresa secundaria conserva principal, permisos y datos de la otra empresa', async () => {
  const db = auth('gestor');
  await assertSucceeds(updateDoc(doc(db, 'TBL_USUARIOS/multi'), {'empresasDetalle.A.cargo': 'Nuevo en A'}));
  const data = (await getDoc(doc(db, 'TBL_USUARIOS/multi'))).data();
  assert.equal(data.empresaId, 'B');
  assert.deepEqual(data.empresasDetalle.B, {cargo: 'Intacto', apps: ['admindashboard']});
  await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/multi'), {cargo: 'Alterar raíz de B'}));
  await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/multi'), {'empresasDetalle.B.cargo': 'Alterar B'}));
  await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/ajeno'), {'empresasDetalle.A.cargo': 'Ajeno'}));
  await assertFails(setDoc(doc(db, 'TBL_USUARIOS/alta_b'), person('alta_b', 'B')));
});

test('recontratación actualiza la ficha existente sin tocar contraseña ni permisos ajenos', async () => {
  const db = auth('reclutador');
  const ref = doc(db, 'TBL_USUARIOS/multi');
  const before = (await getDoc(ref)).data();
  await assertSucceeds(setDoc(ref, {...before, usuario: 'multi', tipoDocumento: 'CC',
    nombres: 'Persona', apellidos: 'Prueba', nombreCompleto: 'Persona Prueba',
    empresasDetalle: {...before.empresasDetalle, A: {...before.empresasDetalle.A,
      cargo: 'Auxiliar', cargoNombre: 'Auxiliar', centroCostos: 'Centro A',
      estado: 'activo', estadoLaboral: 'activo', fechaIngreso: new Date(),
      apps: ['tareasdashboard', 'rutasdashboard']}}, updatedAt: serverTimestamp()}));
  const after = (await getDoc(ref)).data();
  assert.deepEqual(after.empresasDetalle.B, before.empresasDetalle.B);
  assert.deepEqual(after.apps, before.apps);
  await assertFails(updateDoc(ref, {'empresasDetalle.A.jefeId': 'gestor'}));
});

test('la edición laboral no cambia privilegios, credenciales, estado global ni datos de autenticación', async () => {
  const db = auth('gestor');
  for (const patch of [{role: 'admin'}, {roleKey: 'desarrollador'}, {uid: 'otro'}, {authVersion: 2},
    {estado: 'inactivo'}, {activo: false}, {empresaId: 'B'}, {empresas: ['A', 'B']}, {password: '123456'},
    {needsPasswordChange: true}, {'empresasDetalle.A.roleKey': 'desarrollador'},
    {'empresasDetalle.A.permissions': ['*']}, {'empresasDetalle.A.apps': ['admindashboard']},
    {'empresasDetalle.A.extra': 'No permitido'}, {createdAt: new Date()}, {nombres: 'x'.repeat(100000)},
    {'empresasDetalle.A.estadoLaboral': 123}]) {
    await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/empleado'), patch));
  }
  for (const extra of [{password: '123456'}, {role: 'desarrollador'}, {uid: 'otro'},
    {apps: ['admindashboard']}, {empresasDetalle: {A: {roleKey: 'desarrollador'}}}]) {
    await assertFails(setDoc(doc(db, 'TBL_USUARIOS/alta_invalida'), {...person('alta_invalida'), ...extra}));
  }
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'TBL_USUARIOS/anonimo'), person('anonimo')));
});

test('revocar y reactivar con consulta no devuelve la gestión laboral anterior', async () => {
  const db = auth('administrador');
  await env.withSecurityRulesDisabled(c => updateDoc(doc(c.firestore(), 'TBL_USUARIOS/administrador'), {'empresasDetalle.A.apps': []}));
  await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/empleado'), {'empresasDetalle.A.cargo': 'Revocado'}));
  await env.withSecurityRulesDisabled(async c => {
    await updateDoc(doc(c.firestore(), 'TBL_TALENTO_HUMANO_ROLES/A_administrador'), {rol: 'consulta'});
    await updateDoc(doc(c.firestore(), 'TBL_USUARIOS/administrador'), {'empresasDetalle.A.apps': ['talentohumanodashboard']});
  });
  await assertFails(updateDoc(doc(db, 'TBL_USUARIOS/empleado'), {'empresasDetalle.A.cargo': 'Reactivado con consulta'}));
});
