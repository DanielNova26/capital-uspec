// Tesorería contra el emulador de Firestore: permisos, transacciones y
// coherencia de saldos (abonos, retenciones, anticipos, borrado de pruebas).
// npx firebase emulators:exec --only firestore "cd functions && node --test test/pp_tesoreria.rules.js"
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
const leer = async (ruta) => (await db.doc(ruta).get()).data();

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
});
test.after(async () => {
  await env?.cleanup(); await Promise.all(admin.apps.map((a) => a.delete()));
});

test('acceso inicial, conceptos y presupuesto con revisión', async () => {
  await assert.rejects(operar('tesoreria', 'cargar'), /no permite/);
  await operar('dev', 'configurar', {operacionHabilitada: false, empresaExcel: 'Empresa A histórica', gerenciaRolId: 'A_general'});
  await assert.rejects(operar('solo_firma', 'guardarConcepto', {nombre: 'No autorizado', tipo: 'salida'}), /no permite/);
  const c = await operar('gerencia', 'guardarConcepto', {nombre: '  proveedores   de   alimentos ', tipo: 'salida'});
  assert.equal(c.codigo, 'S01');
  assert.equal((await leer(`TBL_PP_CONCEPTOS/${c.id}`)).nombre, 'PROVEEDORES DE ALIMENTOS');
  await operar('dev', 'configurar', {operacionHabilitada: true, empresaExcel: 'Empresa A histórica'});
  await assert.rejects(operar('tesoreria', 'guardarPresupuesto', {conceptoId: c.id}), /no permite/);
  await operar('gerencia', 'guardarPresupuesto', {conceptoId: c.id, periodo: '2026-12', valorCentavos: 100000000, revision: 0});
  await assert.rejects(operar('gerencia', 'guardarPresupuesto', {conceptoId: c.id, periodo: '2026-12', valorCentavos: 1, revision: 0}), /Otra persona/);
  assert.equal((await operar('solo_firma', 'cargar')).puedeEditarPresupuesto, false);
  assert.equal((await operar('tesoreria', 'cargar')).puedeEliminar, false);
  assert.equal((await operar('dev', 'cargar')).puedeEliminar, true);
});

test('terceros, cartera, anticipos y planilla con abono, retenciones y cruce', async () => {
  const {conceptos} = await operar('dev', 'cargar');
  const conceptoId = conceptos[0].id;
  // Tercero nuevo desde Tesorería: queda en Compras con categoría pendiente.
  await assert.rejects(operar('tesoreria', 'guardarTercero', {tipoDocumento: 'NIT', documento: '900123456', dv: '1'}), /dígito/);
  const t = await operar('tesoreria', 'guardarTercero', {tipoDocumento: 'NIT', documento: '900123456', razonSocial: 'Proveedor uno sas',
    correoPagos: 'pagos@example.com', bancoCodigo: '7', tipoCuenta: '3', numeroCuenta: '3001234567',
    direccion: 'Calle 1', telefono: '6011234567'});
  assert.equal(t.nuevo, true);
  assert.equal(t.dv, '8');
  const prov = await leer(`TBL_COMPRAS_PROVEEDORES/${t.proveedorId}`);
  assert.equal(prov.pendienteCategoria, true);
  assert.equal(prov.razonSocial, 'PROVEEDOR UNO SAS');
  const cuenta = await leer('TBL_PAGOS_BENEFICIARIOS_CUENTA/A_900123456');
  assert.equal(cuenta.numeroCuenta, '3001234567');

  const fila = (factura, saldo) => ({empresaOrigen: 'Empresa A histórica', nit: '900123456', factura,
    vencimiento: '2026-12-01', saldoCentavos: saldo});
  await assert.rejects(operar('tesoreria', 'importarCuentas', {filas: [{...fila('X', 1), empresaOrigen: 'Empresa B'}]}), /otra empresa/);
  assert.deepEqual(await operar('tesoreria', 'importarCuentas', {origen: 'excel', filas: [fila('F1', 1000000), fila('F2', 300000)]}),
    {creadas: 2, omitidas: 0});
  assert.deepEqual(await operar('tesoreria', 'importarAnticipos', {filas: [{empresaOrigen: 'Empresa A', nit: '900123456',
    tercero: 'X', referencia: 'SALDO-1', valorCentavos: 150000}]}), {creados: 1, omitidos: 0});
  assert.deepEqual(await operar('tesoreria', 'importarAnticipos', {filas: [{empresaOrigen: 'Empresa A', nit: '900123456',
    tercero: 'X', referencia: 'SALDO-1', valorCentavos: 150000}]}), {creados: 0, omitidos: 1});

  let datos = await operar('tesoreria', 'cargar');
  const f1 = datos.cuentas.find((x) => x.factura === 'F1');
  const f2 = datos.cuentas.find((x) => x.factura === 'F2');
  assert.equal(datos.anticipos[0].disponibleCentavos, 150000);
  await assert.rejects(operar('tesoreria', 'crearPlanilla', {nombre: 'X', banco: 'BBVA', lineas: [{cuentaId: f1.id, conceptoId,
    anticipoCentavos: 900000}]}), /no tiene anticipos disponibles/);

  // F1: abono de $ 6.000 con retención de $ 240 y anticipo de $ 1.000; F2 completa;
  // más un anticipo nuevo al mismo tercero.
  const lineas = [
    {cuentaId: f1.id, conceptoId, aplicadoCentavos: 600000, retenciones: [{tipo: 'RETEFUENTE', valorCentavos: 24000}],
      anticipoCentavos: 100000},
    {cuentaId: f2.id, conceptoId},
    {nit: '900123456', tipoDocumento: 'NIT', conceptoId, valorCentavos: 50000, esAnticipo: true},
  ];
  const carreras = await Promise.allSettled([
    operar('tesoreria', 'crearPlanilla', {nombre: 'semana 50', banco: 'BBVA', lineas}),
    operar('tesoreria', 'crearPlanilla', {nombre: 'semana 50 bis', banco: 'BBVA', lineas})]);
  assert.equal(carreras.filter((r) => r.status === 'fulfilled').length, 1);
  datos = await operar('tesoreria', 'cargar');
  const p = datos.borradores.find((x) => x.estado === 'borrador');
  assert.equal(p.numero, 1);
  assert.equal(p.totalCentavos, (600000 - 24000 - 100000) + 300000 + 50000);
  assert.equal(p.lineas.find((l) => l.cuentaId === f1.id).esAbono, true);
  assert.equal(datos.anticipos[0].disponibleCentavos, 50000);
  assert.equal(datos.cuentas.find((x) => x.id === f1.id).estado, 'reservada');

  // Liberar la línea con anticipo devuelve su reserva.
  const lf1 = p.lineas.find((l) => l.cuentaId === f1.id);
  await operar('tesoreria', 'editarPlanilla', {id: p.id, liberar: [lf1.id]});
  datos = await operar('tesoreria', 'cargar');
  assert.equal(datos.anticipos[0].disponibleCentavos, 150000);
  assert.equal(datos.cuentas.find((x) => x.id === f1.id).estado, 'pendiente');
  await operar('tesoreria', 'editarPlanilla', {id: p.id, agregar: [lineas[0]]});

  // Firma simulada: el PDF se vincula y Gerencia firma.
  await db.doc('TBL_PP_PLANILLAS/firma1').set({empresaId, estado: 'en_revision_auditoria', tesoreriaPlanillaId: p.id, loteId: 'L1'});
  await operar('tesoreria', 'vincularFirma', {id: p.id, planillaFirmaId: 'firma1'});
  await assert.rejects(operar('tesoreria', 'editarPlanilla', {id: p.id, nombre: 'otro'}), /borrador/);
  await db.doc('TBL_PP_PLANILLAS/firma1').update({estado: 'firmada'});
  await assert.rejects(operar('tesoreria', 'anularPlanilla', {id: p.id}), /aprobada para pago/);
  await assert.rejects(operar('tesoreria', 'confirmarPago', {id: p.id, fechaPago: '2099-01-01'}), /futura/);
  await operar('tesoreria', 'confirmarPago', {id: p.id, fechaPago: '2026-12-10'});

  const c1 = await leer(`TBL_PP_CXP/${f1.id}`);
  assert.equal(c1.saldoCentavos, 400000);
  assert.equal(c1.estado, 'pendiente');
  assert.equal(c1.abonos[0].netoCentavos, 476000);
  assert.equal((await leer(`TBL_PP_CXP/${f2.id}`)).estado, 'pagada');
  datos = await operar('tesoreria', 'cargar');
  const deExcel = datos.anticipos.find((a) => a.origen === 'excel');
  const dePlanilla = datos.anticipos.find((a) => a.origen === 'planilla');
  assert.equal(deExcel.saldoCentavos, 50000);
  assert.deepEqual(deExcel.reservas, {});
  assert.equal(dePlanilla.saldoCentavos, 50000);

  // Cruce directo: el anticipo de la planilla salda parte de F1 sin transferir.
  await assert.rejects(operar('auditoria', 'cruzarAnticipo', {cuentaId: f1.id, anticipoId: dePlanilla.id, valorCentavos: 1}), /no permite/);
  await operar('tesoreria', 'cruzarAnticipo', {cuentaId: f1.id, anticipoId: dePlanilla.id, valorCentavos: 50000});
  assert.equal((await leer(`TBL_PP_CXP/${f1.id}`)).saldoCentavos, 350000);
  assert.equal((await leer(`TBL_PP_TESORERIA_ANTICIPOS/${dePlanilla.id}`)).estado, 'cruzado');

  // Borrado de pruebas: solo Desarrollo y restaurando saldos.
  await assert.rejects(operar('tesoreria', 'eliminar', {tipo: 'planilla', id: p.id}), /no permite/);
  await assert.rejects(operar('dev', 'eliminar', {tipo: 'planilla', id: p.id}), /ya se usó/);
  await operar('dev', 'eliminar', {tipo: 'anticipo', id: dePlanilla.id});
  assert.equal((await leer(`TBL_PP_CXP/${f1.id}`)).saldoCentavos, 400000);
  await assert.rejects(operar('dev', 'eliminar', {tipo: 'concepto', id: conceptoId}), /planilla N\.º 1/);
  await operar('dev', 'eliminar', {tipo: 'planilla', id: p.id});
  const restaurada = await leer(`TBL_PP_CXP/${f1.id}`);
  assert.equal(restaurada.saldoCentavos, 1000000);
  assert.deepEqual(restaurada.abonos, []);
  assert.equal((await leer(`TBL_PP_CXP/${f2.id}`)).saldoCentavos, 300000);
  assert.equal((await leer(`TBL_PP_TESORERIA_ANTICIPOS/${deExcel.id}`)).saldoCentavos, 150000);
  assert.equal((await leer('TBL_PP_PLANILLAS/firma1')).estado, 'anulada');
  await assert.rejects(operar('dev', 'eliminar', {tipo: 'tercero', documento: '900123456'}), /elimínalos primero/);
  for (const x of [f1, f2]) await operar('dev', 'eliminar', {tipo: 'cuenta', id: x.id});
  await operar('dev', 'eliminar', {tipo: 'anticipo', id: deExcel.id});
  await operar('dev', 'eliminar', {tipo: 'tercero', documento: '900123456'});
  assert.equal((await db.doc(`TBL_COMPRAS_PROVEEDORES/${t.proveedorId}`).get()).exists, false);
  assert.equal((await db.doc('TBL_PAGOS_BENEFICIARIOS/A_900123456').get()).exists, false);
  await operar('dev', 'eliminar', {tipo: 'presupuesto', periodo: '2026-12'});
  await operar('dev', 'eliminar', {tipo: 'concepto', id: conceptoId});
  datos = await operar('dev', 'cargar');
  assert.deepEqual([datos.conceptos.length, datos.presupuesto.length, datos.cuentas.length, datos.anticipos.length,
    datos.borradores.length], [0, 0, 0, 0, 0]);
  const audit = await db.collection('TBL_PP_TESORERIA_AUDITORIA').where('accion', '==', 'eliminar').get();
  assert.ok(audit.size >= 7);
});

test('un tercero que ya era de Compras conserva su ficha al borrarlo', async () => {
  await db.doc('TBL_COMPRAS_PROVEEDORES/compras1').set({empresaId, nit: '800197268', razonSocial: 'DE COMPRAS', activo: true, origen: 'compras'});
  await operar('tesoreria', 'guardarTercero', {tipoDocumento: 'NIT', documento: '800197268', razonSocial: 'otro nombre',
    correoPagos: 'p@example.com', bancoCodigo: '13', tipoCuenta: '2', numeroCuenta: '1234', direccion: 'Cra 2', telefono: '3001234567'});
  assert.equal((await leer('TBL_COMPRAS_PROVEEDORES/compras1')).razonSocial, 'DE COMPRAS');
  await operar('dev', 'eliminar', {tipo: 'tercero', documento: '800197268'});
  assert.equal((await db.doc('TBL_COMPRAS_PROVEEDORES/compras1').get()).exists, true);
  assert.equal((await db.doc('TBL_PAGOS_BENEFICIARIOS/A_800197268').get()).exists, false);
});

test('los datos de Tesorería nunca se leen o escriben desde el cliente', async () => {
  const cliente = env.authenticatedContext('dev', {userDocId: 'dev', authVersion: 2}).firestore();
  for (const tabla of ['CONCEPTOS', 'PRESUPUESTO', 'CXP', 'BORRADORES', 'TESORERIA_AUDITORIA', 'TESORERIA_CONFIG',
    'TESORERIA_ANTICIPOS', 'TESORERIA_ENVIOS']) {
    await assertFails(setDoc(doc(cliente, `TBL_PP_${tabla}/forjado`), {empresaId: 'A', valorCentavos: 1}));
    if (tabla !== 'TESORERIA_CONFIG') await assertFails(getDoc(doc(cliente, `TBL_PP_${tabla}/forjado`)));
  }
});

test('revocación y nueva concesión sin nivel no recuperan acceso', async () => {
  await db.doc('TBL_USUARIOS/revocado').set({...ficha('gerencia'),
    empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: '', rolPlanillasId: ''}}});
  await assert.rejects(operar('revocado', 'cargar'), /no permite/);
  await db.doc('TBL_USUARIOS/inactivo').set({...ficha('gerencia'), activo: false});
  await assert.rejects(operar('inactivo', 'cargar'), /no permite/);
  const falso = contexto('gerencia'); falso.auth.uid = 'otro';
  await assert.rejects(operarTesoreria({empresaId, accion: 'cargar'}, falso), /sesión segura/);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled: false});
  await assert.rejects(operar('gerencia', 'cargar'), /no permite/);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled: true});
  assert.equal((await operar('gerencia', 'cargar')).nivel, 'gerencia');
  await db.doc('TBL_ROLES/A_general').update({enabled: false});
  assert.equal((await operar('gerencia', 'cargar')).puedeEditarPresupuesto, false);
});


test('RUT del expediente: bucket explícito, completar vacíos, errores por PDF y aislamiento por empresa', async () => {
  const {PDFDocument, StandardFonts} = require('pdf-lib');
  const docPdf = await PDFDocument.create(); const page = docPdf.addPage();
  const font = await docPdf.embedFont(StandardFonts.Helvetica);
  const lineas = ['Actualizacion 0 2', '141239919374', '9 0 0 1 2 3 4 5 6 8', 'Persona juridica 1',
    'NOMBRE DEL RUT', 'COLOMBIA 1 6 9 Narino 5 2 Pasto 0 0 1', 'CL 1 2 3', 'rut@example.com', '3 0 0 1 2 3 4 5 6 7'];
  lineas.forEach((text, i) => page.drawText(text, {x: 40, y: 740 - i * 20, size: 10, font}));
  const pdf = Buffer.from(await docPdf.save());
  const storage = admin.storage(); const original = storage.bucket;
  const paths = [];
  storage.bucket = (name) => {
    assert.equal(name, 'integra360-94704.firebasestorage.app');
    return {file: (ruta) => {
      paths.push(ruta);
      return {getMetadata: async () => [{size: pdf.length}], download: async () =>
        [ruta.endsWith('imagen.pdf') ? Buffer.from('%PDF-1.7\n') : pdf]};
    }};
  };
  try {
    for (const [id, nit, ruta] of [['rut1', '900123456', 'ok.pdf'], ['rut2', '800197269', 'imagen.pdf'],
      ['rut3', '890903938', 'ajeno.pdf'], ['rut4', '901368212', 'mismatch.pdf']]) {
      await db.doc('TBL_COMPRAS_PROVEEDORES/' + id).set({empresaId, nit, razonSocial: 'NOMBRE CONSERVADO',
        documentos: {rut: {path: 'compras/' + (id === 'rut3' ? 'B' : empresaId) + '/' + ruta}}});
    }
    await db.doc('TBL_PAGOS_BENEFICIARIOS/A_900123456').set({empresaId, nit: '900123456',
      email: 'conservar@example.com', direccion: 'DIRECCION CONSERVADA'});
    await db.doc('TBL_PAGOS_BENEFICIARIOS_CUENTA/A_900123456').set({empresaId, numeroCuenta: '123456'});
    const r = await operar('tesoreria', 'completarDesdeRut', {documentos: ['900123456', '800197269', '890903938', '901368212']});
    assert.equal(r.completados, 1);
    assert.match(r.resultados[1].error, /no contiene texto/);
    assert.match(r.resultados[2].error, /no pertenece a esta empresa/);
    assert.match(r.resultados[3].error, /otro documento/);
    const prov = await leer('TBL_COMPRAS_PROVEEDORES/rut1');
    assert.equal(prov.razonSocial, 'NOMBRE CONSERVADO'); assert.equal(prov.ciudad, 'Pasto');
    assert.equal(prov.direccion, 'CL 1 2 3'); assert.equal(prov.telefono, '3001234567');
    const benef = await leer('TBL_PAGOS_BENEFICIARIOS/A_900123456');
    assert.equal(benef.email, 'conservar@example.com'); assert.equal(benef.direccion, 'DIRECCION CONSERVADA');
    assert.equal((await leer('TBL_PAGOS_BENEFICIARIOS_CUENTA/A_900123456')).numeroCuenta, '123456');
    assert.equal((await leer('TBL_COMPRAS_PROVEEDORES/rut4')).direccion, undefined);
    assert.equal(paths.some((p) => p.includes('/B/')), false);
    await assert.rejects(operar('auditoria', 'completarDesdeRut', {documentos: ['900123456']}), /no permite/);
    await assert.rejects(operar('tesoreria', 'leerRut', {documento: '900123456'}, 'B'), /no permite/);
  } finally { storage.bucket = original; }
});
