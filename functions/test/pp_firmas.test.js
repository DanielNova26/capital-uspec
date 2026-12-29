const test = require('node:test');
const assert = require('node:assert/strict');
const {rutasFirmasAdicionales} = require('../lib/pp_stamp_pdf');
test('el sellador solo admite las firmas adicionales registradas de la persona y empresa',()=>{
  const paths=['firmas_doc/A/persona/segunda.png','firmas_doc/B/persona/segunda.png',
    'firmas_doc/A/otra/segunda.png','firmas_doc/A/persona/../otra.png','firmas_doc/A/persona/extra.txt'];
  assert.deepEqual(rutasFirmasAdicionales({firmasDocumentales:paths.map(pathFirma=>({pathFirma}))},'A','persona'),[paths[0]]);
  assert.deepEqual(rutasFirmasAdicionales({},'A','persona'),[]);
});
