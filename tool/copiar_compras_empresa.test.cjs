const test = require('node:test');
const assert = require('node:assert/strict');
const {planear, mismoNit, conUrls} = require('./copiar_compras_empresa.cjs');
const doc = n => ({url: 'u', path: `compras/A/proveedores/${n}.pdf`, nombre: n, estadoCalidad: 'aprobado', revisadoPor: 'x'});
const origen = {
  proveedores: [{id: 'p1', razonSocial: 'Uno SAS', nit: '900-1', email: 'a@b.co', categorias: ['Aseo'], transporteExterno: true,
    documentos: {rut: doc('rut'), certTransporteExterno: doc('cert')}}],
  marcas: [{id: 'm1', codigo: 'MRC-0001', descripcion: 'Peñón'}],
  productos: [{id: 'r1', nombre: 'Jabón', codigo: '', categoria: 'Aseo', marcas: [{marcaId: 'm1'}]}],
  fichas: [1, 2].map(i => ({id: `f${i}`, proveedorId: 'p1', productoId: 'r1', marcaId: 'm1', presentacion: `${i}`, documentoActual: doc(`f${i}`)}))};
const nada = () => ({proveedores: [], marcas: [], productos: [], fichas: []});
const plan = (destino, extra = {}) => planear({origen, destino, empresaOrigen: 'A', empresaDestino: 'B', autor: 'yo', ahora: new Date(), ...extra});

test('crea todo en la empresa destino, enlazado y pendiente de Calidad', () => {
  const p = plan(nada());
  const de = t => p.crear.filter(([x]) => x === t).map(([, id, d]) => ({id, ...d}));
  assert.ok(p.crear.every(([, , d]) => d.empresaId === 'B'));
  assert.equal(de('fichas').length, 2);
  assert.equal(de('fichas')[0].proveedorId, de('proveedores')[0].id);
  assert.equal(de('fichas')[0].productoId, de('productos')[0].id);
  assert.equal(de('productos')[0].marcas[0].marcaId, de('marcas')[0].id);
  assert.equal(de('proveedores')[0].notificarWhatsAppNuevoProveedor, false);
  assert.equal(de('proveedores')[0].documentos.rut.estadoCalidad, 'pendiente_revision_calidad');
  assert.equal('revisadoPor' in de('proveedores')[0].documentos.rut, false);
  assert.ok([...p.archivos.values()].every(r => r.startsWith('compras/B/')));
});
test('repetir la copia no escribe nada', () => {
  const destino = nada();
  for (const [t, id, d] of plan(nada()).crear) destino[t].push({id, ...d});
  const p = plan(destino);
  assert.equal(p.crear.length + p.cambios.length + p.archivos.size, 0);
});
test('en lo existente solo llena vacíos', () => {
  const p = plan({...nada(), proveedores: [{id: 'z', razonSocial: 'UNO', nit: '900', email: 'otro@b.co', documentos: {rut: doc('suyo')}}]});
  assert.deepEqual(p.cambios.map(c => [c.id, Object.keys(c.docs)]), [['z', ['certTransporteExterno']]]);
  assert.deepEqual(p.cambios[0].poner, {categorias: ['Aseo'], transporteExterno: true});
  assert.equal(p.crear.find(([t]) => t === 'fichas')[2].proveedorId, 'z');
});
test('no cambia el transporte propio que ya cargó el destino', () => {
  const p = plan({...nada(), proveedores: [{id: 'z', nit: '900-1', email: 'x', categorias: ['Aseo'], documentos: {rut: doc('a'), examenMedico: doc('b')}}]});
  assert.equal(p.cambios.length, 0);
});
test('la marca nueva toma el siguiente código libre', () => {
  const p = plan({...nada(), marcas: [{id: 'q', codigo: 'MRC-0006', descripcion: 'Otra'}]}, {marcaSeq: 4});
  assert.equal(p.crear.find(([t]) => t === 'marcas')[2].codigo, 'MRC-0007');
  assert.equal(p.marcaSeq, 7);
});
test('NIT con y sin dígito, mismo nombre con otro NIT y alias', () => {
  assert.ok(mismoNit('901891861-5', '9018918615') && mismoNit('835001216', '835001216-8'));
  assert.ok(!mismoNit('902069708-5', '9020697008-5') && !mismoNit('', ''));
  const destino = {...nada(), proveedores: [{id: 'z', razonSocial: 'Uno S.A.S', nit: '9001234'}]};
  assert.throws(() => plan(destino), /alias/);
  assert.equal(plan(destino, {alias: {p1: 'z'}}).cambios[0].id, 'z');
});
test('un archivo sin copiar detiene la escritura', () => {
  assert.throws(() => conUrls({url: {copiaDe: 'x'}}, new Map()), /sin copiar/);
});
