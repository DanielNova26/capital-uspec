const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const admin=require('firebase-admin');
const {initializeTestEnvironment,assertFails,assertSucceeds}=require('@firebase/rules-unit-testing');
const {ref,uploadBytes,getBytes}=require('firebase/storage');
const {doc,updateDoc}=require('firebase/firestore');
const {operarTesoreria}=require('../lib/pp_tesoreria');
const {sha256}=require('../lib/security_policy');
let env,db;
const bytes=Buffer.from('%PDF-1.7\nDocumento de prueba\n%%EOF');
const context=id=>({auth:{uid:'todo_'+sha256(id),token:{userDocId:id,authVersion:2}}});
const call=(user,accion,datos,empresaId='A')=>operarTesoreria({empresaId,accion,datos},context(user));
test.before(async()=>{
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST&&process.env.FIREBASE_STORAGE_EMULATOR_HOST);
  const projectId='demo-pp-anexos';
  env=await initializeTestEnvironment({projectId,firestore:{rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.rules'),'utf8')},
    storage:{rules:fs.readFileSync(path.resolve(__dirname,'../../storage.rules'),'utf8')}});
  admin.initializeApp({projectId,storageBucket:projectId+'.appspot.com'});db=admin.firestore();
  for(const e of ['A','B']){
    await db.doc('TBL_EMPRESAS/'+e).set({nombre:e});
    await db.doc('TBL_PP_TESORERIA_CONFIG/'+e).set({operacionHabilitada:true});
    await db.doc('TBL_APPS/'+e+'_planillaspagodashboard').set({empresaId:e,enabled:true});
  }
  for(const rol of ['tesoreria','auditoria','gerencia','revocado']){
    await db.doc('TBL_USUARIOS/'+rol).set({empresaId:'A',empresas:['A','B'],appsPorEmpresa:true,
      empresasDetalle:{A:{activo:true,apps:['planillaspagodashboard'],rolPlanillas:rol,rolPlanillasId:'A_'+rol},B:{activo:true,apps:[]}}});
    await db.doc('TBL_ROLES/A_'+rol).set({empresaId:'A',type:'module_role',moduleId:'planillaspagodashboard',enabled:rol!=='revocado',baseRole:rol});
  }
  await db.doc('TBL_PP_BORRADORES/p').set({empresaId:'A',estado:'borrador',firmaPlanillaId:''});
});
test.after(async()=>{await env?.cleanup();await Promise.all(admin.apps.map(a=>a.delete()));});
test('carga, reintento sin duplicado, consulta bajo demanda y denegación de acceso cruzado',async()=>{
  const datos={id:'p',nombre:'Recibo.pdf',contenido:bytes.toString('base64')};
  const r=await call('tesoreria','subirAnexoPlanilla',datos);
  assert.equal(r.anexos.length,1);
  assert.equal((await call('tesoreria','subirAnexoPlanilla',datos)).anexos.length,1);
  const a=r.anexos[0];
  const preview=await call('auditoria','verAnexoPlanilla',{id:'p',anexoId:a.id});
  assert.deepEqual(Buffer.from(preview.contenido,'base64'),bytes);
  await assert.rejects(call('auditoria','subirAnexoPlanilla',datos),/no permite/);
  await assert.rejects(call('gerencia','quitarAnexoPlanilla',{id:'p',anexoId:a.id}),/no permite/);
  await assert.rejects(call('tesoreria','verAnexoPlanilla',{id:'p',anexoId:a.id},'B'),/no permite/);
  await assert.rejects(call('revocado','verAnexoPlanilla',{id:'p',anexoId:a.id}),/no permite/);
  await assert.rejects(call('auditoria','verAnexoPlanilla',{id:'p',anexoId:'otro'}),/no está vinculado/);
  const session=env.authenticatedContext(context('auditoria').auth.uid,context('auditoria').auth.token);
  await assertFails(getBytes(ref(session.storage(),a.path)));
  await assertFails(uploadBytes(ref(session.storage(),a.path),bytes,{contentType:'application/pdf'}));
});
test('los anexos del documento en firma son inmutables y sobreviven a otra versión del borrador',async()=>{
  const p=(await db.doc('TBL_PP_BORRADORES/p').get()).data();const a=p.anexos[0];
  await db.doc('TBL_PP_PLANILLAS/firma').set({empresaId:'A',estado:'en_revision_auditoria',tesoreriaPlanillaId:'p',anexosTesoreria:p.anexos});
  await db.doc('TBL_PP_BORRADORES/p').update({estado:'en_firma',firmaPlanillaId:'firma'});
  await assert.rejects(call('tesoreria','quitarAnexoPlanilla',{id:'p',anexoId:a.id}),/borrador/);
  const session=env.authenticatedContext(context('tesoreria').auth.uid,context('tesoreria').auth.token).firestore();
  await assertFails(updateDoc(doc(session,'TBL_PP_PLANILLAS/firma'),{anexosTesoreria:[]}));
  await db.doc('TBL_PP_BORRADORES/p').update({estado:'borrador',firmaPlanillaId:''});
  await call('tesoreria','quitarAnexoPlanilla',{id:'p',anexoId:a.id});
  assert.equal((await db.doc('TBL_PP_BORRADORES/p').get()).data().anexos.length,0);
  assert.deepEqual(Buffer.from((await call('gerencia','verAnexoPlanilla',{firmaId:'firma',anexoId:a.id})).contenido,'base64'),bytes);
  await db.doc('TBL_PP_PLANILLAS/ajena').set({empresaId:'B',tesoreriaPlanillaId:'p',anexosTesoreria:p.anexos});
  await assert.rejects(call('auditoria','verAnexoPlanilla',{firmaId:'ajena',anexoId:a.id}),/no pertenece/);
});
test('un operador habilitado en la empresa secundaria tampoco puede leer anexos de la principal',async()=>{
  await db.doc('TBL_ROLES/B_tesoreria').set({empresaId:'B',type:'module_role',moduleId:'planillaspagodashboard',enabled:true,baseRole:'tesoreria'});
  await db.doc('TBL_USUARIOS/tesoreria').update({'empresasDetalle.B.apps':['planillaspagodashboard'],
    'empresasDetalle.B.rolPlanillas':'tesoreria','empresasDetalle.B.rolPlanillasId':'B_tesoreria'});
  const f=(await db.doc('TBL_PP_PLANILLAS/firma').get()).data();
  await assert.rejects(call('tesoreria','verAnexoPlanilla',{firmaId:'firma',anexoId:f.anexosTesoreria[0].id},'B'),/no pertenece/);
  const r=await call('tesoreria','verAnexoPlanilla',{firmaId:'firma',anexoId:f.anexosTesoreria[0].id},'A');
  assert.equal(r.nombre,'Recibo.pdf');
});

test('los archivos de planillas siguen disponibles para Gerencia y se niegan al nivel Socio',async()=>{
  await db.doc('TBL_USUARIOS/socio').set({empresaId:'A',empresas:['A'],appsPorEmpresa:true,
    empresasDetalle:{A:{activo:true,apps:['planillaspagodashboard'],rolPlanillas:'socio'}}});
  const ruta='planillas_pago/A/lotes/prueba.pdf';
  const archivo=id=>ref(env.authenticatedContext(context(id).auth.uid,context(id).auth.token).storage(),ruta);
  await assertSucceeds(uploadBytes(archivo('tesoreria'),bytes,{contentType:'application/pdf'}));
  await assertSucceeds(getBytes(archivo('gerencia')));
  await assertFails(getBytes(archivo('socio')));
  await assertFails(uploadBytes(archivo('socio'),bytes,{contentType:'application/pdf'}));
});
