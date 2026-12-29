const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {initializeTestEnvironment, assertFails, assertSucceeds} = require('@firebase/rules-unit-testing');
const {doc, setDoc, updateDoc, getDoc, serverTimestamp, Bytes} = require('firebase/firestore');
const {ref, uploadBytes} = require('firebase/storage');
let env;
const person = () => ({empresaId:'A',ultimaEmpresaId:'A',estado:'activo',empresas:['A','B'],appsPorEmpresa:true,
  empresasDetalle:{A:{activo:true,apps:['planillaspagodashboard']},B:{activo:true,apps:['planillaspagodashboard']}}});
const actor = id => env.authenticatedContext(id,{authVersion:2,userDocId:id});
const firma = (id, propietario = 'uno', empresa = 'A') => ({id,nombre:'Firma '+id,
  pathFirma:`firmas_doc/${empresa}/${propietario}/${id}.png`,urlFirma:'https://example.test/'+id,
  firmaBlob:Bytes.fromUint8Array(Uint8Array.from([1,2,3]))});
const cambios = (firmas, empresa = 'A') => ({
  [`empresasDetalle.${empresa}.firmasDocumentales`]:firmas,
  [`empresasDetalle.${empresa}.firmaActiva`]:true,
  [`empresasDetalle.${empresa}.urlFirma`]:firmas[0].urlFirma,
  [`empresasDetalle.${empresa}.pathFirma`]:firmas[0].pathFirma,
  [`empresasDetalle.${empresa}.firmaBlob`]:firmas[0].firmaBlob,
  [`empresasDetalle.${empresa}.firmaActualizadaEn`]:serverTimestamp(),updatedAt:serverTimestamp(),
});
test.before(async()=>{
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST && process.env.FIREBASE_STORAGE_EMULATOR_HOST);
  env=await initializeTestEnvironment({projectId:'demo-firmas-documentales',
    firestore:{rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.rules'),'utf8')},
    storage:{rules:fs.readFileSync(path.resolve(__dirname,'../../storage.rules'),'utf8')}});
});
test.beforeEach(async()=>{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c=>{
    for(const id of ['uno','dos']) await setDoc(doc(c.firestore(),'TBL_USUARIOS/'+id),person());
  });
});
test.after(async()=>{await env?.cleanup();});
test('cada persona agrega otra firma conservando las anteriores y el resto de la ficha',async()=>{
  const db=actor('uno').firestore(), d=doc(db,'TBL_USUARIOS/uno');
  await assertSucceeds(updateDoc(d,cambios([firma('firma1')])));
  await assertSucceeds(updateDoc(d,cambios([firma('firma1'),firma('firma2')])));
  assert.equal((await getDoc(d)).data().empresasDetalle.A.firmasDocumentales.length,2);
  for (const n of [3,4,5]) await assertSucceeds(updateDoc(d,cambios(Array.from({length:n},(_,i)=>firma('firma'+(i+1))))));
  await assertFails(updateDoc(d,cambios([firma('firma2')])));
  await assertFails(updateDoc(d,{...cambios([firma('firma1'),firma('firma2')]),roleKey:'desarrollador'}));
});
test('no permite firmas de otra persona, otra empresa ni asignaciones sin la app',async()=>{
  const db=actor('uno').firestore();
  await assertFails(updateDoc(doc(db,'TBL_USUARIOS/dos'),cambios([firma('firma1','dos')])));
  await assertFails(updateDoc(doc(db,'TBL_USUARIOS/uno'),cambios([firma('firma1','dos')])));
  await assertFails(updateDoc(doc(db,'TBL_USUARIOS/uno'),cambios([firma('firma1','uno','B')])));
  await assertFails(updateDoc(doc(db,'TBL_USUARIOS/uno'),cambios([firma('firma1','uno','B')],'B')));
  await env.withSecurityRulesDisabled(c=>updateDoc(doc(c.firestore(),'TBL_USUARIOS/uno'),{'empresasDetalle.A.apps':[]}));
  await assertFails(updateDoc(doc(db,'TBL_USUARIOS/uno'),cambios([firma('firma1')])));
});
test('se puede conservar la firma anterior al agregar una nueva sin sobrescribirla',async()=>{
  const legacy={...firma('principal'),pathFirma:'firmas_doc/A/uno/firma.png'};
  await env.withSecurityRulesDisabled(c=>updateDoc(doc(c.firestore(),'TBL_USUARIOS/uno'),{
    pathFirma:legacy.pathFirma,urlFirma:legacy.urlFirma,firmaBlob:legacy.firmaBlob,firmaActiva:true}));
  await assertSucceeds(updateDoc(doc(actor('uno').firestore(),'TBL_USUARIOS/uno'),cambios([legacy,firma('nueva')])));
});
test('una empresa secundaria habilitada guarda un catálogo independiente',async()=>{
  await env.withSecurityRulesDisabled(c=>updateDoc(doc(c.firestore(),'TBL_USUARIOS/uno'),{ultimaEmpresaId:'B'}));
  const d=doc(actor('uno').firestore(),'TBL_USUARIOS/uno');
  await assertSucceeds(updateDoc(d,cambios([firma('propiaB','uno','B')],'B')));
  const perfil=(await getDoc(d)).data();
  assert.equal(perfil.empresasDetalle.A.firmasDocumentales,undefined);
  assert.equal(perfil.empresasDetalle.B.firmasDocumentales.length,1);
});
test('Storage acepta archivos propios nuevos y rechaza reemplazos o firmas ajenas',async()=>{
  const storage=actor('uno').storage(), bytes=Uint8Array.from([1,2,3]);
  const propia=ref(storage,'firmas_doc/A/uno/prueba_storage.png');
  await assertSucceeds(uploadBytes(propia,bytes,{contentType:'image/png'}));
  await assertFails(uploadBytes(propia,Uint8Array.from([4,5,6]),{contentType:'image/png'}));
  await assertSucceeds(uploadBytes(ref(storage,'firmas_doc/A/uno/prueba_segunda.png'),bytes,{contentType:'image/png'}));
  await assertFails(uploadBytes(ref(storage,'firmas_doc/A/dos/ajena.png'),bytes,{contentType:'image/png'}));
});
