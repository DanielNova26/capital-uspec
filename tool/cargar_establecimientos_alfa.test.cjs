const test = require('node:test');
const assert = require('node:assert/strict');
const {empresaId, documentosEsperados, planificar} = require('./cargar_establecimientos_alfa.cjs');

test('25 identidades comunes y 25 direcciones reales, sin coordenadas inventadas', () => {
  const docs = documentosEsperados();
  assert.equal(docs.length, 50);
  assert.equal(new Set(docs.map(d => d.path)).size, 50);
  for (let i = 0; i < docs.length; i += 2) {
    const centro = docs[i], ubicacion = docs[i + 1];
    assert.equal(centro.data.empresaId, empresaId);
    assert.equal(ubicacion.data.centroId, centro.data.centroId);
    assert.equal(ubicacion.data.direccion, centro.data.direccion);
    assert.equal(ubicacion.path, `TBL_VISITAS_UBICACIONES/${empresaId}_${centro.data.centroId}`);
    assert.equal(centro.data.enabled, true);
    assert.equal(centro.data.enabledInterventoria, true);
    assert.equal(centro.data.enabledFacturacion, true);
    assert.equal('lat' in ubicacion.data || 'lng' in ubicacion.data, false);
  }
  const usme = docs.find(d => d.data.nombre === 'ESTACION DE POLICIA Usme');
  assert.equal(usme.data.direccion, 'Calle 95A Sur #14-28 – Usme');
  assert.equal(usme.data.direccionAnexo, 'Avenida Usme 97A 96 Sur');
});

test('repetir la carga no escribe y conserva los centros existentes', () => {
  const existentes = new Map(documentosEsperados().map(d => [d.path, d.data]));
  existentes.set('TBL_CENTROS_COSTOS/preexistente', {empresaId, nombre: 'Cota', enabled: false});
  assert.deepEqual(planificar(existentes), []);
  assert.equal(existentes.get('TBL_CENTROS_COSTOS/preexistente').enabled, false);
});

test('una identidad ocupada o inactivada detiene toda la carga', () => {
  const doc = documentosEsperados()[0];
  for (const cambio of [{empresaId: 'OTRA'}, {nombre: 'Otro'}, {enabled: false}, {direccion: 'Corregida'}]) {
    assert.throws(() => planificar(new Map([[doc.path, {...doc.data, ...cambio}]])), /Conflicto/);
  }
});

test('no duplica un centro ni un establecimiento propio con otro identificador', () => {
  const nombre = 'Estación de Policía USME';
  assert.throws(() => planificar(new Map([['TBL_CENTROS_COSTOS/otro', {empresaId, nombre}]])), /otro identificador/);
  assert.throws(() => planificar(new Map(), [{empresaId, nombre}]), /otro identificador/);
  assert.equal(planificar(new Map([['TBL_CENTROS_COSTOS/otra_empresa', {empresaId: 'OTRA', nombre}]])).length, 50);
});
