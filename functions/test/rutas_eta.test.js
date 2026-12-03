const test = require('node:test');
const assert = require('node:assert/strict');
const {ordenFuentesEta} = require('../lib/rutas_movilidad');

test('el ETA consulta la fuente principal y deja la otra de respaldo', () => {
  const ambas = {google: 'g', tomtom: 't'};
  assert.deepEqual(ordenFuentesEta('tomtom', ambas), ['tomtom', 'google']);
  assert.deepEqual(ordenFuentesEta('google', ambas), ['google', 'tomtom']);
  assert.deepEqual(ordenFuentesEta('otra', ambas), ['google', 'tomtom']);
});

test('sin key de una fuente solo se usa la que sí la tiene', () => {
  assert.deepEqual(ordenFuentesEta('tomtom', {google: 'g', tomtom: ''}), ['google']);
  assert.deepEqual(ordenFuentesEta('google', {google: '', tomtom: 't'}), ['tomtom']);
  assert.deepEqual(ordenFuentesEta('google', {google: '', tomtom: ''}), []);
});
