const test = require('node:test');
const assert = require('node:assert/strict');
const {PDFDocument} = require('pdf-lib');

const {normalizarCarteraSchedule, diaCartera, filasCartera, generarCarteraPdf} =
  require('../lib/pp_cartera_whatsapp');
const {metaCompanyHeader, metaTemplateComponents, metaErrorReason, subirMuestraMeta, WhatsAppCloudProvider} =
  require('../lib/whatsapp');

const sinRango = {enabled: true, days: [1], desde: '', hasta: ''};
const cuenta = (extra) => ({empresaId: 'A', estado: 'pendiente', saldoCentavos: 1000,
  fechaFactura: '2026-12-10', vencimiento: '2026-12-15', proveedorNombre: 'P', ...extra});

test('la programación exige días válidos y un rango ordenado', () => {
  assert.deepEqual(normalizarCarteraSchedule({enabled: true, days: [5, 1, 1, 9, '2']}).days, [1, 5]);
  assert.throws(() => normalizarCarteraSchedule({enabled: true, days: []}));
  assert.throws(() => normalizarCarteraSchedule({desde: '2026-12-31', hasta: '2026-12-01'}));
  assert.throws(() => normalizarCarteraSchedule({desde: '2026-02-30'}));
  assert.equal(diaCartera('2026-12-21'), 1);
  assert.equal(diaCartera('2026-12-20'), 7);
});

test('el informe solo trae saldos vigentes de su empresa y del rango', () => {
  const filas = filasCartera([
    cuenta({factura: 'ok'}), cuenta({factura: 'otra', empresaId: 'B'}),
    cuenta({factura: 'pagada', estado: 'pagada'}), cuenta({factura: 'cero', saldoCentavos: 0}),
    cuenta({factura: 'vieja', fechaFactura: '2026-11-30'}), cuenta({factura: 'sinfecha', fechaFactura: ''}),
  ], 'A', {...sinRango, desde: '2026-12-01', hasta: '2026-12-31'});
  assert.deepEqual(filas.map((f) => f.factura), ['ok']);
});

test('el PDF pagina, suma lo vencido y no falla con emojis ni sin facturas', async () => {
  const filas = Array.from({length: 40}, (_, i) => cuenta({factura: `F${i}`, proveedorNombre: '🏢 Ñandú',
    vencimiento: i < 10 ? '2026-12-01' : '2026-12-31'}));
  const pdf = await generarCarteraPdf('UNIÓN TEMPORAL Á', '2026-12-22', sinRango, filas);
  assert.equal((await PDFDocument.load(pdf.bytes)).getPageCount(), 3);
  assert.equal(pdf.saldo, 40000);
  assert.equal(pdf.vencido, 10000);
  const vacio = await generarCarteraPdf('X', '2026-12-22', sinRango, []);
  assert.equal((await PDFDocument.load(vacio.bytes)).getPageCount(), 1);
});

test('la empresa va como título fijo admitido por Meta', () => {
  assert.equal(metaCompanyHeader('🏢 *UT  Alfa*\n#1'), 'UT Alfa 1');
  assert.equal(metaCompanyHeader('A'.repeat(80)).length, 60);
  assert.deepEqual(metaTemplateComponents({bodyText: 'Planilla {{1}}.', examples: ['12']}, 'UT Alfa'), [
    {type: 'HEADER', format: 'TEXT', text: 'UT Alfa'},
    {type: 'BODY', text: 'Planilla {{1}}.', example: {body_text: [['12']]}},
  ]);
  assert.deepEqual(metaTemplateComponents({bodyText: 'x', examples: []}, 'UT Alfa', 'h')[0],
    {type: 'HEADER', format: 'DOCUMENT', example: {header_handle: ['h']}});
});

test('la muestra del PDF se sube sola a la aplicación dueña del token', async (t) => {
  const llamadas = [];
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    llamadas.push({url: String(url), headers: options.headers});
    const body = String(url).includes('/app?') ? {id: '99'} :
      String(url).includes('/uploads?') ? {id: 'upload:abc'} : {h: '4::muestra'};
    return new Response(JSON.stringify(body));
  });
  const root = 'https://graph.facebook.com/v25.0';
  assert.equal(await subirMuestraMeta(root, 'tok', Buffer.from('%PDF')), '4::muestra');
  assert.equal(llamadas[1].url,
    `${root}/99/uploads?file_name=muestra_cartera.pdf&file_length=4&file_type=application%2Fpdf`);
  assert.equal(llamadas[2].url, `${root}/upload:abc`);
  assert.deepEqual(llamadas[2].headers, {Authorization: 'OAuth tok', file_offset: '0'});
  assert.ok(llamadas.every((l) => !l.url.includes('tok')));
});

test('el motivo de rechazo de Meta llega legible', () => {
  const m = 'WHATSAPP_META_TEMPLATE_CREATE_400:{"error":{"message":"Invalid parameter","error_user_msg":"El t\\u00edtulo no es v\\u00e1lido"}}';
  assert.equal(metaErrorReason(m), 'El título no es válido');
  assert.equal(metaErrorReason('WHATSAPP_META_TEMPLATE_CREATE_500:<html>'), '');
});

test('la cartera sale con el PDF en el encabezado y solo si Meta aprobó la plantilla', async (t) => {
  let body;
  t.mock.method(globalThis, 'fetch', async (_url, options) => {
    body = JSON.parse(options.body);
    return new Response(JSON.stringify({messages: [{id: 'wamid'}]}));
  });
  const config = {baseUrl: 'https://graph.facebook.com/v25.0/123/messages', apiKey: 'k', defaultCountryCode: '57'};
  const envio = {telefono: '3001234567', empresaId: 'A', prioridad: 'normal', mensaje: 'm',
    documento: {id: 'media', nombre: 'c.pdf'},
    metadata: {templateKey: 'tesoreria_cartera_pdf', templateVariables: {empresa: 'UT', corte: 'hoy', saldo: '1'}}};
  await assert.rejects(new WhatsAppCloudProvider({...config, metaTemplates: {}}).send(envio),
    /WHATSAPP_DOCUMENT_TEMPLATE_NOT_APPROVED/);
  assert.equal(body, undefined);
  await new WhatsAppCloudProvider({...config, metaTemplates: {tesoreria_cartera_pdf: {name: 'n', language: 'es',
    status: 'APPROVED', headerFormat: 'DOCUMENT', variableOrder: ['empresa', 'corte', 'saldo']}}}).send(envio);
  assert.deepEqual(body.template.components[0], {type: 'header',
    parameters: [{type: 'document', document: {id: 'media', filename: 'c.pdf'}}]});
  assert.deepEqual(body.template.components[1].parameters.map((p) => p.text), ['UT', 'hoy', '1']);
});
