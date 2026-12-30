# Tesorería

Módulo **Tesorería** (antes Planillas de Pago), 16 de diciembre de 2026.
Conserva el identificador `planillaspagodashboard`, sus niveles por empresa
(Tesorería, Auditoría, Gerencia, Administrador documental) y el circuito de
firma Auditoría → Gerencia. No requiere otro perfil general ni otra app.
Antecedente: primera entrega «Presupuesto y tesorería · En ejecución» del
14 de diciembre (Codex), publicada como Web 2.8.51 (105).

## Entrada y pestañas

Tesorería abre en **Resumen**. El encabezado muestra el **nombre de la empresa
activa** y estas pestañas, en este orden:

1. **Maestros**, que agrupa **Terceros** y **Conceptos**.
2. **Presupuesto** mensual.
3. **Recibos de caja** para registrar ingresos recibidos y consultar su historial.
4. **Cuentas por pagar** con informe por edades.
5. **Planillas** de Tesorería.
6. **Firmas**, con verificación por tercero y avisos al abrir una planilla firmada.
7. **Resumen** con avance de entradas y egresos, y barras de egresos por concepto.

Si la empresa no tiene Tesorería habilitada para el nivel de la persona, la
app abre el tablero de firmas como antes. Todos los valores se muestran como
`$ 1.234.567`; meses y fechas se eligen en calendario, nunca se escriben.

«Atrás» del navegador o de Android vuelve a la pestaña anterior y solo sale del
módulo cuando ya no hay más. La flecha del encabezado siempre sale. Los campos
de dinero rechazan letras y símbolos mientras se escribe.

## Permisos

Sin configuración, entran Desarrollo y el rol de Gerencia autorizado en Admin.
Desarrollo puede habilitar los demás niveles. El servidor valida cada acción.

| Acción | Gerencia autorizada | Tesorería | Auditoría | Admin documental | Desarrollo |
|---|---|---|---|---|---|
| Consultar | Sí | Sí | Sí | Sí | Sí |
| Conceptos y presupuesto | Sí | No | No | No | Sí |
| Registrar entradas y ajustar ejecutado manual | Sí | Sí | No | Sí | Sí |
| Terceros, cuentas por pagar, planillas, pago y avisos | No | Sí | No | Sí | Sí |
| Ver número de cuenta | No | Sí | No | Sí | Sí |
| Firmar y enviar a Gerencia | — | — | Sí (Firmas) | — | — |
| Configuración (Admin) | No | No | No | No | Sí |

El nivel **Socio** queda fuera de la tabla: solo abre Resumen y su PDF. El
servidor le entrega los valores para calcularlo, sin terceros, facturas, bancos
ni planillas, y le niega toda otra acción aunque la cuenta tenga el rol de
Gerencia general. Tampoco lee planillas ni sus archivos. Se asigna en Admin ›
Apps, roles y permisos › Tesorería, como los demás niveles.

Gerencia significa el **rol canónico seleccionado en Admin** (en producción,
Gerencia general de cada empresa), no el nivel de firma «Gerencia».

## Terceros

- Unión por documento de Compras (`TBL_COMPRAS_PROVEEDORES`) y de
  Beneficiarios/cuentas de Planillas. No se duplica ni se cruza de empresa.
- Por defecto solo se listan terceros con banco o cuenta; los filtros
  «Por completar» y «Todos» muestran el resto. 20 por página.
- Formulario: tipo de documento, documento, **DV calculado** (NIT por
  algoritmo DIAN; cédula 0), razón social, **correo de pagos** (es el del RUT;
  ya no hay «correo RUT» aparte), banco por código (`0007 · BANCOLOMBIA`),
  tipo de cuenta (corriente, ahorros, **depósito electrónico**), número,
  dirección, teléfono, ciudad y contacto. Todo campo de la planilla es lista.
- **RUT enlazado al expediente de Compras** (`documentos.rut` del proveedor):
  - «Leer RUT del expediente de Compras» lee el PDF ya cargado en Compras.
  - «Leer datos del RUT (PDF)» lee uno subido; si el tercero no tiene RUT en
    Compras, al guardar queda en su expediente
    (`compras/{empresa}/documentos_asociados/…`), pendiente de revisión de
    Calidad. Nunca reemplaza uno existente.
  - «Traer datos de RUT (n)» recorre los terceros con RUT en Compras y
    completa solo lo vacío (dirección, teléfono, ciudad, correo, DV), de 10 en
    10; los RUT escaneados o en imagen se informan para completarlos a mano.
- Creado en Tesorería, exige todos los datos. Si no existía en Compras, se crea
  allí con la categoría pendiente y se notifica a Compras para elegirla.
- Informe Excel: NIT, RAZÓN SOCIAL, CORREO PAGOS, BANCO, TIPO CUENTA,
  No CUENTA (el número solo con nivel bancario).

## Bancos emisores

En **Maestros → Bancos**, Tesorería crea las cuentas emisoras de la empresa:
código interno único, código Superfinanciera, nombre del banco, nombre interno,
tipo y número de cuenta. Se seleccionan al crear la planilla y conservan sus
datos históricos aunque el maestro cambie o se inactive. La copia desde Admin
solo lleva la definición del banco: nunca el número ni el tipo de cuenta.

## Conceptos

Los conceptos se pueden editar o copiar dentro de la empresa activa. La
copia permite editar el nombre y el tipo antes de guardar. El servidor
asigna el primer código libre del tipo (`E01`, `S01`…). Un concepto
eliminado libera su código y el nuevo registro recibe un identificador
propio. Los conceptos inactivos conservan su código e historial.

## Presupuesto mensual

Tocar **Ejecutado** abre una ventana con fecha, origen, referencia e importe
de los movimientos del rubro, incluidos los ajustes manuales. El lápiz edita
el ajuste manual cuando el nivel lo permite. **Excel** exporta los meses
seleccionados en Resumen, Ingresos, Egresos y En firma, con importes numéricos.
Los Recibos de caja admiten número de recibo y **Nuevo** limpia el formulario
sin crear un registro.

- Mes por calendario; valores editados **en la celda** (Enter o salir guarda,
  Escape cancela) con revisión optimista: si otra persona cambió el valor, se
  avisa y se recarga.
- Tabla gerencial: CONCEPTO, PRESUPUESTO, EJECUTADO, EN PLANILLAS, FALTA,
  % EJECUCIÓN, agrupada en **Entradas** y **Erogaciones**, con totales y
  **caja neta** presupuestada y ejecutada (entradas menos erogaciones, con signo).
- El calendario permite elegir **varios meses**: los valores se suman y no se
  editan hasta volver a un solo mes.
- Torta con el porcentaje de cada concepto en las erogaciones, ejecutadas o
  presupuestadas. Con más de ocho conceptos, los menores se unen en OTROS.
- Las planillas pasan a **Ejecutado** en la fecha de la firma de Gerencia.
  Confirmar el pago más tarde actualiza cartera y anticipos. «En planillas»
  recoge las erogaciones que siguen en el circuito de firma.
- Los **Recibos de caja** se imputan según su fecha de ingreso y
  quedan asociados a un concepto, un valor y sus referencias. Los ajustes
  manuales se muestran por separado en el detalle del ejecutado. Para pagos
  históricos sin fecha de firma se usa la fecha de pago si está disponible.
- Gráfico agrupado presupuesto/ejecutado/en planillas e historial de meses.
- **WhatsApp diario a las 8:00 a. m.** (`ppTesoreriaResumenDiario`, hora de
  Bogotá) con el estado del mes y corte al día anterior, si Admin lo activa y
  hay lista asignada en la ruta `tesoreria_presupuesto_diario`.

  Este mensaje conserva «superávit/déficit» porque su texto está en Meta.

## Cuentas por pagar

- **Centro de costo o unidad de negocio**: usa el maestro de la empresa
  (`TBL_CENTROS_COSTOS`), que se administra fuera de Tesorería. Se asigna al
  registrar la factura, por nombre o código en el Excel, o después desde la lista
  (`asignarCentroCosto`). Un texto del Excel que no esté en el maestro se
  conserva como llegó. Hay filtro, agrupación, columna y hoja de Excel por centro.
- Los reportes PDF se abren en ventana nueva (visor del equipo en Android y
  iPhone), con % del total y el detalle de facturas agrupado por edad.

- Plantilla: EMPRESA (DEUDOR), NIT, TERCERO, FACTURA, FECHA FACTURA, FECHA
  VENCIMIENTO, VALOR FACTURA, SALDO, CENTRO DE COSTO. Ya no lleva código de
  concepto: el concepto se elige al preparar la planilla. Sigue aceptando la
  hoja histórica `DATOS`. Solo la empresa activa; duplicados y fechas
  inválidas se reportan. Lotes de 150 filas.
- **Cargar desde Excel** abre la revisión y compara el archivo con la cartera de
  la empresa. Identifica facturas ya registradas y sus diferencias, y
  permite corregir el valor o saldo de facturas nuevas con una observación.
  El usuario confirma cuáles facturas nuevas cargar. Cuentas por pagar y
  Resumen muestran la fecha y hora de la última modificación de la cartera.
- Registro manual de una factura con fechas por calendario.
- Facturas usadas en planilla o pagadas quedan **en gris**, visibles. Una
  factura con abono parcial vuelve a pendiente con su nuevo saldo y muestra lo
  abonado.
- **Anticipos** (`TBL_PP_TESORERIA_ANTICIPOS`): saldo a favor del tercero.
  Nacen de la carga Excel (saldo negativo), del registro manual de uno ya
  pagado o de una línea de anticipo pagada en planilla. Se cruzan dentro de la
  planilla (bajan el neto a transferir) o directamente con una factura
  («Cruzar anticipo»: no genera transferencia). El cruce reparte del anticipo
  más antiguo al más reciente y reserva el saldo mientras la planilla está en
  trámite.
- **Edades**: CORRIENTE, 1-10, 11-20, 21-30, 31-60 y MÁS DE 60 días según
  vencimiento. Puedes combinar varios tramos y seleccionar las facturas
  pendientes de uno o varios grupos para preparar una planilla. Los filtros se
  aplican a Facturas, Por edades y al PDF de cada vista. El informe contiene
  todas las filas filtradas y destaca en rojo los saldos de más de 30 días. La
  tabla se puede ordenar por tercero, categoría y saldos
  según la agrupación. El informe Excel incluye hojas por edad, categoría,
  tercero y detalle. El filtro muestra cada categoría de Compras por
  separado en Cuentas por pagar y Terceros. Una factura puede estar en
  varias categorías y se cuenta una sola vez en el total general.
- **Anticipos** muestra los días desde el registro, permite filtrar y ordenar
  por antigüedad y tiene su propio reporte PDF.
- La selección muestra el número de facturas y el saldo total. Desde ahí se
  crea una planilla o se agregan facturas a un borrador.
- Se muestran cuatro fichas de cartera, con la fecha de actualización junto a
  los saldos en pesos enteros. Las tablas de Facturas, Por edades y Terceros
  mantienen los títulos de columna y los controles de página al recorrer filas.

## Planillas

- La creación inicia en **Cuentas por pagar › Nueva planilla**. Incluye número
  consecutivo sugerido, fecha automática, banco emisor,
  nombre y líneas desde facturas o manuales (concepto, tercero, valor). Una
  línea manual puede marcarse como **anticipo** al tercero. Las facturas se
  agrupan por proveedor, con subtotal y concepto asignable al proveedor o a
  una factura. Cada grupo se puede plegar. El indicador del proveedor muestra
  si sus datos de pago están completos y permite editar los datos pendientes.
  El encabezado y el total se conservan al desplazar el detalle.
- Cada línea liquida **abono, retenciones y anticipo**: valor aplicado (todo
  el saldo o una parte), retenciones (fuente, IVA, ICA u otra, por valor o
  porcentaje) y anticipo a cruzar. Neto a transferir = aplicado − retenciones
  − anticipo, mayor que cero. El neto es lo que va al banco, al ejecutado del
  presupuesto y al aviso de pago; la factura baja su saldo en lo aplicado.
- Cada fila se despliega con terceros, conceptos y valores; muestra fecha,
  banco emisor, valor y estado.
- En borrador se agregan facturas al mismo número y se **liberan** líneas.
- **Guardar planilla** en Cuentas por pagar guarda, genera el PDF y lo envía
  directamente a revisión de Auditoría, sin otra confirmación. Si falla una
  etapa del envío, conserva la planilla guardada y muestra el error para
  retomarla desde Planillas. Mientras envía se bloquea una segunda operación.
- **Generar PDF para firma** permite retomar borradores anteriores y envíos
  pendientes, también sin confirmación adicional. Usa el mismo circuito
  (`TBL_PP_PLANILLAS`/`TBL_PP_LOTES` con `tesoreriaPlanillaId`) y el
  servidor la vincula tras verificar que las filas coincidan. Estados:
  Borrador, En firma, Rechazada, Aprobada para pago, Pagada, Anulada.
  Tras la firma de Gerencia, Tesorería actualiza la bandeja de aprobadas.
  Las correcciones de una planilla observada o rechazada se hacen al
  devolverla a borrador y generar el PDF actualizado.
- **Anular** devuelve las facturas a pendiente, salvo si está aprobada para
  pago o pagada.
- Confirmar pago con fecha ≤ hoy.
- **Firmas › Firmadas** muestra las facturas y valores por tercero en un
  panel inferior fijo. Una persona con permiso de operar puede confirmar el
  pago de una planilla vinculada a Tesorería. En un paso aparte puede seleccionar terceros
  y enviar avisos con el buzón configurado en Admin. Antes de confirmar
  la transferencia, el correo comunica la aprobación para pago. Con el
  pago confirmado en Tesorería, el correo comunica la transferencia.
  Ningún correo sale solo: se eligen los terceros y se envían.
  Cada envío registra el estado por tercero.
- **Archivo plano**: una transferencia por tercero y cuenta (suma de sus
  líneas), código ACH exacto del banco (incluidos Nequi 0507 y Daviplata
  0551), tipo de documento (NIT = 2) y DV del tercero. El depósito electrónico
  sale como `02`, el código que admite la hoja del banco (ACH lo abona como
  ahorros con el número del depósito); si el banco asigna otro, se cambia en
  `kPlanoCodigoDepositoElectronico`.
- En Firmas se seleccionan varias planillas y se envían juntas a Auditoría.

## Datos de prueba (solo Desarrollo)

Desarrollo ve un botón de borrar en conceptos, presupuesto del mes, facturas,
anticipos, planillas y terceros. El servidor lo exige (`eliminar`) aunque la
operación esté apagada y deja bitácora. Las reglas que protegen la coherencia:

- Planilla: se anula su PDF de firma; si estaba pagada, las facturas
  recuperan lo aplicado y los anticipos lo cruzado. Si el anticipo que creó ya
  se usó, primero se elimina ese uso.
- Concepto: la eliminación requiere que esté libre de planillas vigentes
  y entradas registradas. La eliminación borra sus valores de presupuesto.
- Anticipo: no se borra si está reservado o cruzado en una planilla; los
  cruces directos vuelven al saldo de sus facturas.
- Tercero: no se borra con facturas, anticipos o planillas; se borran sus
  datos de pago y su ficha de Compras solo si nació en Tesorería.

Para vaciar todo, **Admin › Limpieza › Tesorería** incluye planillas de
Tesorería, cuentas por pagar, anticipos, entradas, presupuesto y envíos
(conceptos como maestro); la bitácora se conserva.

## Admin

**Admin › Tesorería** permite a Gerencia autorizada y Desarrollo abrir la
edición y copia de conceptos de la empresa activa. Desarrollo configura el
rol de Gerencia autorizado, el nombre de la empresa en el Excel histórico,
la habilitación de los demás niveles, el **buzón de Correo** para los avisos
y el **resumen diario por WhatsApp**.
**Admin › WhatsApp**: lista para «Tesorería · presupuesto diario».

## Protección

`ppTesoreriaOperar` valida sesión, empresa, habilitación, estado de app,
nivel y vigencia del rol en cada transacción; no acepta totales calculados
por el cliente. `TBL_PP_CONCEPTOS`, `TBL_PP_PRESUPUESTO`, `TBL_PP_CXP`,
`TBL_PP_BORRADORES` y `TBL_PP_TESORERIA_*` (entradas, auditoría, configuración y
envíos) están cerradas al cliente. El número de cuenta solo llega a niveles
bancarios; la bitácora guarda valores enmascarados.

## Anexos de soporte de la planilla

«Adjuntar soportes» queda fijo junto a «Guardar planilla», sin tener que
recorrer todas las facturas. El bloque inferior conserva la lista y sus
vistas previas.

Al crear una planilla desde Cuentas por pagar, el bloque **Anexos de soporte
(opcional)** permite seleccionar varios recibos, facturas u otros soportes:
hasta diez archivos PDF, PNG o JPG, de máximo 5 MB cada uno. Puedes revisarlos
con el ojito y quitar los seleccionados antes de guardar.

Guardar carga los anexos antes de generar y enviar el PDF a Auditoría. Si una
carga falla, se conserva el borrador y «Reintentar» continúa sin crear otra
planilla. Los archivos que ya terminaron de cargarse no se repiten. También
puedes gestionar los soportes desde **Planillas → Anexos**, mientras siga en
borrador.

Auditoría y Gerencia ven los nombres y un botón de vista previa en **Anexos
de soporte**, sin abrir todos los archivos. La descarga de contenido ocurre
solo al tocar el ojito y comprueba los permisos vigentes y la empresa activa.
Los soportes enviados se conservan en esa versión de firma, incluso si luego
se devuelve el borrador para corregirlo.

## Elegir una firma personal

En **Identidad Digital**, «Agregar otra firma» permite dibujar o cargar un
PNG y asignarle un nombre. Cada persona conserva hasta cinco firmas en la
empresa activa, incluida la firma principal existente. No se reemplazan
las imágenes anteriores.

Al aprobar en Auditoría o firmar en Gerencia aparece la selección con vista
previa. La imagen elegida queda vinculada a esa etapa de la planilla;
Gerencia conserva la que utilizó Auditoría. El mismo selector se utiliza
para la firma interna de Biblioteca Documental.

## Buzones de Tesorería

Los buzones `tesoreria@capitaluspec.com`, `tesoreria@serviruspec.com` y
`tesoreria@utalfa.com` quedaron autorizados en Microsoft y asignados a sus
empresas el 27 dic 2026. La comprobación confirmó `Mail.Send`; queda pendiente
una entrega real autorizada desde Firmas a un destinatario definido.

## Resumen detallado y PDF por WhatsApp

Resumen muestra todos los rubros activos, también los que están en cero, con
presupuesto, ejecutado, porcentaje y total. Las tablas de Entradas y Egresos no
se paginan, por decisión del usuario. En Web amplia van lado a lado, con los
gráficos bajo Entradas; en el teléfono cada rubro ocupa dos líneas. Las entradas
separan lo registrado en recibos del ajuste manual.

«Resumen PDF» abre un informe con los mismos cálculos, detalle de conceptos,
recibos y saldos vigentes por edad. El archivo se genera en servidor para la
empresa activa y se consulta con los permisos de Tesorería.

El 30 dic 2026 se comprobó directamente en Meta la aprobación de las
plantillas de presupuesto en texto y cartera PDF de Capital, Servir y ALFA.
Se registró, con autorización del usuario, la variante
`tesoreria_resumen_pdf` con encabezado Documento en las tres empresas.
Esta variante requiere su propia aprobación. Admin › Tesorería permite
elegir «Adjuntar PDF al resumen diario»; conserva la lista de presupuesto
diario configurada en Admin › WhatsApp. El programador sigue a las 8:00 a. m.
con corte al día anterior. Registrar una plantilla no activa el envío diario
ni asigna destinatarios; la configuración existente permanece apagada.

## Cuentas de acceso de socios

Las cuentas de socios conservan la pertenencia y los roles canónicos por
empresa. No crean fichas laborales, cédulas de personal ni estructura
organizacional. La marca `tipoCuenta: socio` / `visibleEnPersonal: false`
las excluye de directorios, asignaciones e indicadores de personal, sin
inhabilitar el acceso. Admin y la auditoría conservan su identidad.
Sus credenciales se guardan únicamente en la colección privada de acceso.

## Pendientes

- Aprobar en Meta la nueva variante `tesoreria_resumen_pdf` antes de activar
  el envío con documento y revisar las listas destinatarias por empresa.
- Calibrar el lector de RUT con RUT reales de varias generaciones del formato
  DIAN; los escaneados no tienen texto y se completan a mano.
- Confirmar con el banco que acepta el depósito electrónico como `02`.
- Terceros que no son de compras se muestran «SIN CATEGORÍA» (aceptado).
- Exportadores bancarios por convenio distintos de la hoja `Pagos` actual.
- No se migraron facturas, presupuestos ni terceros de los Excel históricos:
  la carga Excel los incorpora cuando Tesorería la ejecute.
- Verificar en navegador autenticado y en Android/iPhone físicos.
