const test = require('node:test');
const assert = require('node:assert/strict');
const {planificar, documentos} = require('./cargar_proveedores_compras.cjs');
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
