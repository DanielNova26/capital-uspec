# Tesorería

Módulo **Tesorería** (antes Planillas de Pago), 16 de diciembre de 2026.
Conserva el identificador `planillaspagodashboard`, sus niveles por empresa
(Tesorería, Auditoría, Gerencia, Administrador documental) y el circuito de
firma Auditoría → Gerencia. No requiere otro perfil general ni otra app.
Antecedente: primera entrega «Presupuesto y tesorería · En ejecución» del
14 de diciembre (Codex), publicada como Web 2.8.51 (105).

## Entrada y pestañas

Al abrir la app, el encabezado muestra el **nombre de la empresa activa** (no
su código) y estas pestañas, en este orden:

1. **Terceros** (primera para quien opera; Auditoría y Gerencia abren Firmas).
2. **Conceptos**.
3. **Presupuesto** mensual.
4. **Cuentas por pagar** con informe por edades.
5. **Planillas** de Tesorería.
6. **Firmas**: el tablero de firma existente, unificado y embebido.
7. **Resumen** con gráficos (sin el panel «Ruta del pago»).

Si la empresa no tiene Tesorería habilitada para el nivel de la persona, la
app abre el tablero de firmas como antes. Todos los valores se muestran como
`$ 1.234.567`; meses y fechas se eligen en calendario, nunca se escriben.

## Permisos

Sin configuración, entran Desarrollo y el rol de Gerencia autorizado en Admin.
Desarrollo puede habilitar los demás niveles. El servidor valida cada acción.

| Acción | Gerencia autorizada | Tesorería | Auditoría | Admin documental | Desarrollo |
|---|---|---|---|---|---|
| Consultar | Sí | Sí | Sí | Sí | Sí |
| Conceptos y presupuesto | Sí | No | No | No | Sí |
| Registrar ejecutado manual | Sí | Sí | No | Sí | Sí |
| Terceros, cuentas por pagar, planillas, pago y avisos | No | Sí | No | Sí | Sí |
| Ver número de cuenta | No | Sí | No | Sí | Sí |
| Firmar y enviar a Gerencia | — | — | Sí (Firmas) | — | — |
| Configuración (Admin) | No | No | No | No | Sí |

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
- **Leer datos del RUT (PDF)**: el servidor extrae documento, DV, razón social,
  dirección, ciudad, teléfono y correo. La persona revisa antes de guardar.
- Creado en Tesorería, exige todos los datos. Si no existía en Compras, se crea
  allí con la categoría pendiente y se notifica a Compras para elegirla.
- Informe Excel: NIT, RAZÓN SOCIAL, CORREO PAGOS, BANCO, TIPO CUENTA,
  No CUENTA (el número solo con nivel bancario).

## Conceptos

Se elige primero el tipo. El código se asigna **al guardar** con consecutivo
por tipo (`E01`, `S01`…); el nombre se guarda en mayúscula y sin espacios
sobrantes. Inactivar no borra presupuesto ni historia.

## Presupuesto mensual

- Mes por calendario; valores editados **en la celda** (Enter o salir guarda,
  Escape cancela) con revisión optimista: si otra persona cambió el valor, se
  avisa y se recarga.
- Tabla gerencial: CONCEPTO, PRESUPUESTO, EJECUTADO, EN PLANILLAS, FALTA,
  % EJECUCIÓN, agrupada en **Entradas** y **Erogaciones**, con totales y
  resultado: **superávit** (positivo) o **déficit** (negativo).
- Ejecutado = registro manual + planillas **pagadas**; «En planillas» =
  planillas en trámite (consumen presupuesto pero aún no son pago).
- Gráfico agrupado presupuesto/ejecutado/en planillas e historial de meses.
- **WhatsApp diario a las 8:00 a. m.** (`ppTesoreriaResumenDiario`, hora de
  Bogotá) con el estado del mes y corte al día anterior, si Admin lo activa y
  hay lista asignada en la ruta `tesoreria_presupuesto_diario`.

## Cuentas por pagar

- Plantilla: EMPRESA (DEUDOR), NIT, TERCERO, FACTURA, FECHA FACTURA, FECHA
  VENCIMIENTO, VALOR FACTURA, SALDO, CENTRO DE COSTO. Ya no lleva código de
  concepto: el concepto se elige al preparar la planilla. Sigue aceptando la
  hoja histórica `DATOS`. Solo la empresa activa; duplicados y fechas
  inválidas se reportan. Lotes de 150 filas.
- Registro manual de una factura con fechas por calendario.
- Facturas usadas en planilla o pagadas quedan **en gris**, visibles.
- **Edades**: CORRIENTE, 1-10, 11-20, 21-30, 31-60 y MÁS DE 60 días según
  vencimiento; agrupación por edad, categoría de Compras o tercero, de mayor a
  menor, en gráfico y tabla. Informe Excel con hojas por edad, categoría,
  tercero y detalle.
- Desde la selección: nueva planilla o agregar a una planilla en borrador.

## Planillas

- Crear: número consecutivo sugerido, fecha automática, banco emisor,
  nombre y líneas desde facturas o manuales (concepto, tercero, valor).
- Cada fila se despliega con terceros, conceptos y valores; muestra fecha,
  banco emisor, valor y estado.
- En borrador se agregan facturas al mismo número y se **liberan** líneas.
- **Generar PDF para firma**: crea la planilla en el circuito existente
  (`TBL_PP_PLANILLAS`/`TBL_PP_LOTES` con `tesoreriaPlanillaId`) y el
  servidor la vincula. Estados: Borrador, En firma, Rechazada, Aprobada para
  pago, Pagada, Anulada. Una rechazada puede devolverse a borrador.
- **Anular** devuelve las facturas a pendiente, salvo si está aprobada para
  pago o pagada.
- Confirmar pago con fecha ≤ hoy.
- **Avisos de pago**: tras la aprobación, se eligen varios o todos los
  terceros y se envía el correo con el formato del aviso desde el buzón
  configurado en Admin. Cada envío queda registrado; reenviar es explícito.
- En Firmas se seleccionan varias planillas y se envían juntas a Auditoría.

## Admin

**Admin › Tesorería** (solo Desarrollo): rol de Gerencia autorizado, nombre
de la empresa en el Excel histórico, habilitación de los demás niveles,
**buzón de Correo** que envía los avisos y **resumen diario por WhatsApp**.
**Admin › WhatsApp**: lista para «Tesorería · presupuesto diario».

## Protección

`ppTesoreriaOperar` valida sesión, empresa, habilitación, estado de app,
nivel y vigencia del rol en cada transacción; no acepta totales calculados
por el cliente. `TBL_PP_CONCEPTOS`, `TBL_PP_PRESUPUESTO`, `TBL_PP_CXP`,
`TBL_PP_BORRADORES` y `TBL_PP_TESORERIA_*` (auditoría, configuración y
envíos) están cerradas al cliente. El número de cuenta solo llega a niveles
bancarios; la bitácora guarda valores enmascarados.

## Pendientes

- Guardar el PDF del RUT en el expediente del proveedor en Compras y
  calibrar el lector con RUT reales de varias generaciones del formato DIAN.
- El archivo plano bancario aún no acepta «depósito electrónico».
- Aprobar en Meta la plantilla `tesoreria_presupuesto_diario`.
- Categorías de Compras para terceros que no son de compras (se muestran
  «SIN CATEGORÍA»).
- Abonos parciales, anticipos y retenciones; exportadores bancarios por
  convenio.
- No se migraron facturas, presupuestos ni terceros de los Excel históricos.
- Verificar en navegador autenticado y en Android/iPhone físicos.
