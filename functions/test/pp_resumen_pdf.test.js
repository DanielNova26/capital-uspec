const test=require('node:test'),assert=require('node:assert/strict');
const {PDFDocument}=require('pdf-lib');
const {generarResumenTesoreriaPdf,RESUMEN_PDF_TEMPLATE,pesosResumen}=require('../lib/pp_resumen_pdf');
const {resumenPresupuesto}=require('../lib/pp_tesoreria_policy');
const {WhatsAppCloudProvider}=require('../lib/whatsapp');

test('resumen PDF conserva presupuesto, recibos, firma de Gerencia y escala entera',async()=>{
  const conceptos=[{id:'e',codigo:'E01',nombre:'RECAUDO',tipo:'entrada'},{id:'s',codigo:'S01',nombre:'PROVEEDORES',tipo:'salida'}];
  const entradas=[{fecha:'2026-12-28',conceptoId:'e',numeroRecibo:'EJ-1',valorCentavos:20000}];
  const r=resumenPresupuesto({periodo:'2026-12',corte:'2026-12-30',conceptos,
    presupuesto:[{conceptoId:'e',periodo:'2026-12',valorCentavos:50000,ejecutadoCentavos:1000},{conceptoId:'s',periodo:'2026-12',valorCentavos:40000}],
    entradas,planillas:[{estadoVisible:'aprobada_pago',fechaFirmaGerencia:'2026-12-29',lineas:[{conceptoId:'s',valorCentavos:5000}]}]});
  assert.equal(r.entradas.ejecutado,21000);assert.equal(r.salidas.ejecutado,5000);
  const bytes=await generarResumenTesoreriaPdf({empresa:'EMPRESA EJEMPLO',corte:'2026-12-30',resumen:r,entradas,cuentas:[]});
  assert.equal(Buffer.from(bytes).subarray(0,5).toString(),'%PDF-');
  const pdf=await PDFDocument.load(bytes);assert.ok(pdf.getPageCount()>=1);
  assert.equal(pesosResumen(123456),'$ 1.235');
});
test('muchos conceptos y observaciones largas producen varias páginas válidas',async()=>{
  const filas=Array.from({length:120},(_,i)=>({conceptoId:'e'+i,codigo:'E'+i,nombre:'RECAUDO EXTENSO ÁREA DE OPERACIÓN '.repeat(3),tipo:'entrada',presupuesto:100000,ejecutado:60000,reservado:0}));
  const bytes=await generarResumenTesoreriaPdf({empresa:'Empresa de prueba',corte:'2026-12-30',resumen:{filas,entradas:{presupuesto:12000000,ejecutado:7200000},salidas:{presupuesto:0,ejecutado:0,reservado:0}},
    entradas:filas.map(f=>({conceptoId:f.conceptoId,fecha:'2026-12-28',numeroRecibo:'EJ-'+f.codigo,referencia:'Referencia de prueba',observacion:'Observación '.repeat(20),valorCentavos:60000})),cuentas:[]});
  const pdf=await PDFDocument.load(bytes);assert.ok(pdf.getPageCount()>5);assert.ok(bytes.length<1000000);
});
test('WhatsApp usa documento más la plantilla aprobada de resumen y no envía si está pendiente',async(t)=>{
  let body;t.mock.method(globalThis,'fetch',async(_url,options)=>{body=JSON.parse(options.body);return new Response(JSON.stringify({messages:[{id:'prueba'}]}));});
  const config={baseUrl:'https://graph.facebook.com/v25.0/123/messages',apiKey:'k',defaultCountryCode:'57'};
  const envio={telefono:'3001234567',empresaId:'A',prioridad:'normal',mensaje:'Resumen de prueba',documento:{id:'media',nombre:'resumen.pdf'},
    metadata:{templateKey:'tesoreria_resumen_pdf',templateVariables:{empresa:'EJEMPLO',periodo:'diciembre 2026',corte:'30/12/2026',entradas:'$ 200',salidas:'$ 50',resultado:'$ 150'}}};
  await assert.rejects(new WhatsAppCloudProvider({...config,metaTemplates:{}}).send(envio),/WHATSAPP_DOCUMENT_TEMPLATE_NOT_APPROVED/);
  assert.equal(body,undefined);
  await new WhatsAppCloudProvider({...config,metaTemplates:{tesoreria_resumen_pdf:{name:'resumen_aprobado',language:'es',status:'APPROVED',headerFormat:'DOCUMENT',variableOrder:RESUMEN_PDF_TEMPLATE.placeholders}}}).send(envio);
  assert.equal(body.type,'template');assert.equal(body.template.name,'resumen_aprobado');
  assert.equal(body.template.components[0].parameters[0].document.filename,'resumen.pdf');
  assert.deepEqual(body.template.components[1].parameters.map(p=>p.text),['EJEMPLO','diciembre 2026','30/12/2026','$ 200','$ 50','$ 150']);
});
