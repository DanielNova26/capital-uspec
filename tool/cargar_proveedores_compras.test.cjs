const test = require('node:test');
const assert = require('node:assert/strict');
const {planificar, planActualizar, escrituraActualizar, documentos} = require('./cargar_proveedores_compras.cjs');
const doc = {path: 'compras/E/x.pdf', nombre: 'x.pdf'};
const m = {empresaId: 'E',
  proveedores: [{id: 'p1', razonSocial: 'Uno', datos: {nit: '900-1'}, categorias: ['Aseo'], documentos: {rut: doc}}],
  marcas: [{id: 'm1', descripcion: 'Peñón', codigo: 'MRC-0012', documentos: {}}],
  productos: [{id: 'r1', nombre: 'Jabón', marcas: ['m1']}],
  fichas: [{id: 'f1', prov: 'p1', provN: 'Uno', prod: 'r1', prodN: 'Jabón', marca: 'm1', marcaN: 'Peñón', pres: '', cat: 'Aseo', doc}]};
const vacio = () => ({proveedores: [], marcas: [], productos: [], fichas: []});

test('repetir la carga no crea nada', () => {
  const {nuevos, conflictos} = planificar(m, {proveedores: [{id: 'p1'}], marcas: [{id: 'm1'}], productos: [{id: 'r1'}], fichas: [{id: 'f1'}]});
  assert.deepEqual(conflictos, []);
  assert.ok(Object.values(nuevos).every(v => v.length === 0));
});
test('nombre equivalente o mismo NIT con otro id detiene la carga', () => {
  assert.equal(planificar(m, {...vacio(), marcas: [{id: 'z', descripcion: 'PENON'}]}).conflictos.length, 1);
  assert.equal(planificar(m, {...vacio(), proveedores: [{id: 'z', razonSocial: 'Otro', nit: '900'}]}).conflictos.length, 1);
});
test('los documentos quedan pendientes y no se dispara el aviso de alta', () => {
  const out = documentos(m, planificar(m, vacio()).nuevos, new Map([[doc.path, 'https://u']]), 'yo', new Date());
  const [, , prov] = out[0];
  assert.equal(prov.documentos.rut.estadoCalidad, 'pendiente_revision_calidad');
  assert.equal('notificarWhatsAppNuevoProveedor' in prov, false);
  assert.ok(out.every(([, , d]) => d.empresaId === 'E'));
  assert.equal(out[3][2].documentoAprobado, null);
});

const upd = {actualizaciones: [{tipo: 'proveedores', id: 'p1', nombre: 'Uno', poner: {email: 'a@b.co', nit: '900-1'},
  documentos: {rut: doc}, categorias: ['Aseo', 'Fruver']}]};
const con = x => ({...vacio(), proveedores: [{id: 'p1', updateTime: 't', nit: '900', categorias: ['Aseo'], ...x}]});
test('completar llena solo lo vacío y enmascara únicamente esos campos', () => {
  const {cambios, conflictos} = planActualizar(upd, con({documentos: {camaraComercio: {url: 'u'}}}));
  assert.deepEqual(conflictos, []);
  const w = escrituraActualizar(cambios[0], new Map([[doc.path, 'https://u']]), 'yo', new Date());
  assert.deepEqual(w.updateMask.fieldPaths.sort(), ['categorias', 'documentos.rut', 'email', 'nit']);
  assert.equal(w.currentDocument.updateTime, 't');
  assert.deepEqual(cambios[0].poner.categorias, ['Aseo', 'Fruver']);
});
test('un dato o archivo ya guardado detiene la carga y repetirla no cambia nada', () => {
  assert.equal(planActualizar(upd, con({email: 'otro@b.co'})).conflictos.length, 1);
  assert.equal(planActualizar(upd, con({documentos: {rut: {url: 'u', path: 'otro'}}})).conflictos.length, 1);
  assert.equal(planActualizar(upd, {...con({}), proveedores: [...con({}).proveedores, {id: 'z', nit: '900-1'}]}).conflictos.length, 1);
  const ya = planActualizar(upd, con({nit: '900-1', email: 'a@b.co', categorias: ['Aseo', 'Fruver'], documentos: {rut: {path: doc.path}}}));
  assert.deepEqual([ya.cambios.length, ya.conflictos.length], [0, 0]);
});
test('amplía un archivo solo si es el declarado y Calidad no lo ha revisado', () => {
  const previo = {url: 'u', path: 'viejo.pdf', estadoCalidad: 'pendiente_revision_calidad'};
  const plan = (x, reemplaza = 'viejo.pdf') => planActualizar({actualizaciones: [{tipo: 'proveedores', id: 'p1', nombre: 'Uno',
    poner: {transporteExterno: true}, documentos: {rut: {...doc, reemplaza}}}]}, con({documentos: {rut: {...previo, ...x}}}));
  assert.deepEqual([plan({}).conflictos.length, plan({}).cambios[0].poner.transporteExterno], [0, true]);
  assert.equal(plan({estadoCalidad: 'aprobado'}).conflictos.length, 1);
  assert.equal(plan({estadoCalidad: 'rechazado'}).conflictos.length, 1);
  assert.equal(plan({path: 'otro.pdf'}).conflictos.length, 1);
  assert.equal(plan({}, null).conflictos.length, 1);
});
