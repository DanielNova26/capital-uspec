# Verificación OAuth de Google — textos para el envío

Proyecto: `integra360-94704` · Scopes solicitados: `gmail.readonly` y
`gmail.compose` (los mismos de `GMAIL_SCOPE` en `functions/src/correo.ts`).
El usuario autorizó el 22 dic 2026 lectura, borradores y envío.
Los textos van en inglés: el equipo de revisión de Google trabaja en inglés.

**Estado (22 dic 2026):** la marca está verificada. Los dos permisos, la función
«Productividad del correo electrónico» y la justificación están guardados en
Google Auth Platform. Solo falta el video; la solicitud no se ha enviado. Hay un
único cliente OAuth («To-Do – Correo»). La consola se abre con
`desarrollo.software.it.2025@gmail.com`, la única persona con acceso al proyecto.

---

## 1. Justificación de los permisos

El texto para el formulario (máximo 1000 caracteres) está en
`docs/oauth-justificacion-1000.txt`. No usar versiones anteriores que decían
«read-only» o «never sends mail»: contradicen el permiso solicitado y la app.

---

## 2. Uso de datos previsto (cómo usas los datos)

- Data is read only from the organization mailbox that an administrator
  explicitly connects. The app does not access end users' personal mailboxes.
- Message metadata, content and attachments are used to show the mailbox, apply
  the organization's filters, and create and track correspondence records.
- Drafts and replies are created from To-Do by authorized users and sent only
  when an authorized user requests it, after approval when it is required.
  Authorized Treasury users can also send payment notices from the mailbox.
- Data is stored in Google Cloud (Firestore and Cloud Storage), segregated by
  company and protected by role-based permissions.
- When the organization configures alerts, the sender, subject, date and
  category of a matching message are sent through the WhatsApp Business Platform
  (Meta) to the recipients chosen by the organization.
- Data is never sold, never used for advertising, and never used to train
  machine-learning models.
- Access can be revoked at any time from the Google Account security settings.
- Refresh tokens are stored encrypted and used only by our Cloud Functions.

---

## 3. Video de demostración (pendiente de grabar)

Cuenta: el Gmail de desarrollo, por decisión del usuario (22 dic 2026). Antes de
grabar, revisar que la bandeja no muestre información privada. Súbelo a YouTube
como **no listado**, hablado o rotulado en inglés. Conviene grabar en la empresa
`DEMO_EMPRESA_APP_REVIEW`: las demás tienen correspondencia real. La pantalla de
«app no verificada» debe verse en el video. Orden:

1. Entrar a To-Do y abrir **Admin › Correo › Conectar Gmail**.
2. La **pantalla de consentimiento real**, en inglés, con el nombre "To-Do", los
   permisos de lectura y de redacción/envío, y la barra de direcciones con el
   `client_id` visible.
3. `gmail.readonly`: la bandeja sincronizada, un mensaje con adjunto y su
   conversión en registro de correspondencia asignado a un área.
4. `gmail.compose`: escribir la respuesta, guardarla como borrador, mostrar el
   borrador en Gmail, enviarla desde To-Do y mostrar el enviado en el hilo.
5. Revocar el acceso desde la configuración de seguridad de la cuenta de Google.
   Correo no tiene hoy un botón propio para desconectar Gmail.

---

## 4. Información adicional (campo de 1000 caracteres)

This app is distributed only to authorized client organizations; it is not a
consumer product and accounts cannot be self-created. Reviewers can sign in with
the demo account below, which uses a sample company with no real data.

Username: 900000001
Password: Review2025!

The Gmail integration is configured per organization by an administrator under
the "Correo" module. The demo company has no mailbox connected, so the OAuth
flow is shown in the demonstration video instead.

---

## 5. Lo que viene después, y conviene saberlo ya

`gmail.readonly` y `gmail.compose` son **scopes restringidos**. Además de esta verificación, Google
exige una **evaluación de seguridad anual por un tercero (CASA)**, que tiene
costo y toma semanas.

Mientras la app siga sin verificar, el consentimiento OAuth queda limitado a
**100 usuarios** y muestra la pantalla de "app no verificada".

Si el módulo de Correo no es indispensable a corto plazo, hay una salida: quitar
el scope de Gmail del proyecto deja la app fuera del régimen de scopes
restringidos y elimina el requisito de CASA. Es una decisión de producto, no
técnica.
