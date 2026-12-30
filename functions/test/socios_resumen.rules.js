const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const admin=require('firebase-admin');
const {initializeTestEnvironment,assertFails,assertSucceeds}=require('@firebase/rules-unit-testing');
const {doc,getDoc,updateDoc}=require('firebase/firestore');
const {operarTesoreria}=require('../lib/pp_tesoreria');
const {sha256}=require('../lib/security_policy');
let env,db;
const auth={uid:'todo_'+sha256('SOCIO_PRUEBA'),token:{userDocId:'SOCIO_PRUEBA',authVersion:2}};
const call=(empresaId,accion,datos={})=>operarTesoreria({empresaId,accion,datos},{auth});
test.before(async()=>{
  assert.ok(process.env.FIRESTORE_EMULATOR_HOST);
  const projectId='demo-socios-resumen';
  env=await initializeTestEnvironment({projectId,firestore:{rules:fs.readFileSync(path.resolve(__dirname,'../../firestore.rules'),'utf8')}});
  admin.initializeApp({projectId});db=admin.firestore();
  const detalle={};
  for(const e of ['A','B']){
    detalle[e]={activo:true,apps:['gerenciadashboard','planillaspagodashboard'],rolPlanillas:'gerencia',rolPlanillasId:e+'_gerencia',rolPlanillasVersion:1,
      rolGerenciaId:e+'_general',rolGerenciaNombre:'Gerencia general',rolGerenciaVersion:1,permisosGerencia:{pestanaDashboard:true,todasLasAreas:true}};
    await db.doc('TBL_EMPRESAS/'+e).set({nombre:'Empresa '+e});
    await db.doc('TBL_ROLES/'+e+'_gerencia').set({empresaId:e,type:'module_role',moduleId:'planillaspagodashboard',baseRole:'gerencia',enabled:true,revision:1});
    await db.doc('TBL_ROLES/'+e+'_general').set({empresaId:e,type:'module_role',moduleId:'gerenciadashboard',enabled:true,revision:1,permissions:detalle[e].permisosGerencia});
    await db.doc('TBL_APPS/'+e+'_planillaspagodashboard').set({empresaId:e,enabled:true});
    await db.doc('TBL_PP_TESORERIA_CONFIG/'+e).set({empresaId:e,operacionHabilitada:true,gerenciaRolId:e+'_general'});
  }
  await db.doc('TBL_USUARIOS/SOCIO_PRUEBA').set({empresaId:'A',empresas:['A','B'],ultimaEmpresaId:'A',appsPorEmpresa:true,activo:true,tipoCuenta:'socio',visibleEnPersonal:false,empresasDetalle:detalle});
  await db.doc('TBL_PP_PLANILLAS/planilla').set({empresaId:'A',estado:'firmada'});
});
test.after(async()=>{await env?.cleanup();await Promise.all(admin.apps.map(a=>a.delete()));});
test('una cuenta fuera del personal conserva accesos canónicos en ambas empresas, sin crear planillas ni administrar',async()=>{
  const ctx=env.authenticatedContext(auth.uid,auth.token).firestore();
  await assertSucceeds(getDoc(doc(ctx,'TBL_USUARIOS/SOCIO_PRUEBA')));
  await assertSucceeds(getDoc(doc(ctx,'TBL_PP_PLANILLAS/planilla')));
  for(const e of ['A','B']){const r=await call(e,'cargar');assert.equal(r.nivel,'gerencia');assert.equal(r.puedeEditarPresupuesto,true);assert.equal(r.puedeOperar,false);}
  await assert.rejects(call('AJENA','cargar'),/no permite/);
  await assert.rejects(call('A','crearPlanilla'),/no permite/);
  await assertFails(updateDoc(doc(ctx,'TBL_USUARIOS/SOCIO_PRUEBA'),{visibleEnPersonal:true}));
  await assertFails(updateDoc(doc(ctx,'TBL_USUARIOS/SOCIO_PRUEBA'),{'empresasDetalle.A.apps':['admindashboard']}));
  await assertFails(getDoc(doc(ctx,'TBL_AUTH_CREDENTIALS/privada')));
});
test('el PDF usa solo la empresa solicitada y el permiso se comprueba de nuevo al revocar o desactivar el rol',async()=>{
  const date=new Date().toLocaleDateString('en-CA',{timeZone:'America/Bogota'}),periodo=date.slice(0,7);
  await db.doc('TBL_PP_CONCEPTOS/eA').set({empresaId:'A',tipo:'entrada',codigo:'E01',nombre:'Recaudo A'});
  await db.doc('TBL_PP_CONCEPTOS/eB').set({empresaId:'B',tipo:'entrada',codigo:'E01',nombre:'Recaudo B'});
  await db.doc('TBL_PP_PRESUPUESTO/pA').set({empresaId:'A',periodo,conceptoId:'eA',valorCentavos:100000});
  await db.doc('TBL_PP_PRESUPUESTO/pB').set({empresaId:'B',periodo,conceptoId:'eB',valorCentavos:900000});
  const pdf=await call('A','resumenPdf');assert.match(pdf.nombre,/resumen_tesoreria_A_/);assert.equal(Buffer.from(pdf.contenido,'base64').subarray(0,5).toString(),'%PDF-');
  const datos=await call('A','cargar');assert.equal(datos.presupuesto.length,1);assert.equal(datos.presupuesto[0].valorCentavos,100000);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled:false});
  await assert.rejects(call('A','resumenPdf'),/no permite/);
  await db.doc('TBL_ROLES/A_gerencia').update({enabled:true});
  await db.doc('TBL_USUARIOS/SOCIO_PRUEBA').update({'empresasDetalle.A.apps':[],'empresasDetalle.A.rolPlanillas':'','empresasDetalle.A.rolPlanillasId':''});
  await assert.rejects(call('A','resumenPdf'),/no permite/);
  await db.doc('TBL_USUARIOS/SOCIO_PRUEBA').update({'empresasDetalle.A.apps':['planillaspagodashboard']});
  await assert.rejects(call('A','resumenPdf'),/no permite/);
  assert.equal((await call('B','cargar')).nivel,'gerencia');
});

test('nivel Socio: solo Resumen, sin planillas ni edición aunque conserve Gerencia general',async()=>{
  for(const e of ['A','B']){
    await db.doc('TBL_ROLES/'+e+'_socio').set({empresaId:e,type:'module_role',moduleId:'planillaspagodashboard',baseRole:'socio',enabled:true,revision:1});
    await db.doc('TBL_USUARIOS/SOCIO_PRUEBA').update({['empresasDetalle.'+e+'.apps']:['gerenciadashboard','planillaspagodashboard'],
      ['empresasDetalle.'+e+'.rolPlanillas']:'socio',['empresasDetalle.'+e+'.rolPlanillasId']:e+'_socio'});
  }
  await db.doc('TBL_PP_CXP/f1').set({empresaId:'A',estado:'pendiente',saldoCentavos:100,vencimiento:'2026-12-01',nit:'900',proveedorNombre:'Tercero'});
  const r=await call('A','cargar');
  assert.equal(r.nivel,'socio');assert.equal(r.puedeEditarPresupuesto,false);assert.equal(r.terceros,undefined);
  assert.deepEqual(r.cuentas,[{estado:'pendiente',saldoCentavos:100,vencimiento:'2026-12-01'}]);
  assert.match((await call('B','resumenPdf')).nombre,/resumen_tesoreria_B_/);
  for(const a of ['guardarPresupuesto','guardarConcepto','registrarEntrada','crearPlanilla','verAnexoPlanilla','detalleAvisosFirma','enviarAvisosPago','completarDesdeRut'])
    await assert.rejects(call('A',a,{id:'planilla',anexoId:'otro',firmaId:'planilla',nits:['900'],documentos:['900']}),/no permite/,a);
  const ctx=env.authenticatedContext(auth.uid,auth.token).firestore();
  await assertFails(getDoc(doc(ctx,'TBL_PP_PLANILLAS/planilla')));
  await assertFails(updateDoc(doc(ctx,'TBL_PP_PLANILLAS/planilla'),{estado:'firmada'}));
  await db.doc('TBL_ROLES/A_socio').update({enabled:false});
  await assert.rejects(call('A','cargar'),/no permite/);
});
