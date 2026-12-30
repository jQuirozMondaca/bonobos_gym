# Bonobos Gym

Aplicación Flutter para alumnos y administradores de Bonobos Gym. Incluye
autenticación con Firebase, rutinas y registro de progreso, reservas de bloques,
cronómetro de descanso y perfil de usuario.

## Requisitos

- Flutter y Dart compatibles con las versiones declaradas en `pubspec.yaml`.
- Un proyecto Firebase con Authentication, Cloud Firestore y Cloud Storage.
- Reglas de Firestore que validen identidad, propiedad de datos y permisos de
  administración/coach.

## Desarrollo

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

La inicialización de Firebase usa `lib/firebase_options.dart`. Revisa que sus
opciones y los identificadores de aplicación correspondan al proyecto y a cada
plataforma que vayas a publicar. Las reglas están versionadas en
`firestore.rules` y `storage.rules`, y referenciadas desde `firebase.json`.

## Publicación web en Netlify

El archivo `netlify.toml` configura el comando de compilación y publica
`build/web`. El script `tool/netlify_build.sh` instala Flutter 3.50.0 si no está
en la caché del entorno, restaura las dependencias desde `pubspec.lock` y crea
la versión web de producción.

Antes de habilitar el inicio de sesión, activa Google como proveedor en Firebase
Authentication y agrega el dominio exacto asignado por Netlify (por ejemplo,
`bonobos-gym.netlify.app`) y cualquier dominio propio a los dominios
autorizados. La publicación de Netlify es solo para la web; Android e iOS se
compilan y distribuyen por separado.

Para desplegarlas explícitamente al proyecto configurado:

```powershell
firebase deploy --only firestore:rules,storage --project bonobos-gym
```

El despliegue reemplaza las reglas remotas actuales. El propietario del proyecto
debe revisar el diff y confirmar el proyecto antes de ejecutar ese comando.
Para habilitar el panel, cambia manualmente `users/{uid}.role` a `admin` o
`coach` desde Firebase Console. También se reconoce el valor histórico
`entrenador`. Las reglas no permiten que un usuario se asigne esos roles desde
la aplicación. Después de actualizar la aplicación, vuelve a desplegar las
reglas al mismo proyecto Firebase; el código cliente no actualiza las reglas
remotas automáticamente.

En la ficha de socios, el administrador puede asignar o quitar el plan
contratado. Solo puede eliminar socios sin reservas ni registros de
entrenamiento; se conserva cualquier otro historial. La eliminación retira la
ficha de Firestore y crea una marca que impide que la app vuelva a crearla, pero
no elimina la cuenta de Firebase Authentication; eso requiere una función de
servidor confiable. Esta protección depende de desplegar las reglas de Firestore
actualizadas; el inicio de sesión no consulta directamente la colección de marcas,
para seguir siendo compatible mientras las reglas remotas se actualizan.

Las reservas usan la colección `bookings` y la colección auxiliar
`booking_slot_counts`. Al abrir el panel de administración se migran una sola
vez los conteos de las reservas antiguas, sin borrar esos documentos. Después,
las reservas y los conteos se actualizan en una transacción de Firestore. La
migración requiere reglas de coach; los alumnos solo pueden leer los conteos
agregados y sus propias reservas. El aforo parte de 12 personas por bloque y
administradores/coaches pueden ajustarlo entre 1 y 100 sin bajar de las reservas
existentes. También pueden suspender un bloque o todas las clases del día; las
reglas rechazan reservas nuevas que excedan el aforo o sean para clases
suspendidas.

Los pesos y repeticiones se editan desde el teclado y se guardan localmente
mientras se entrena, incluso si se cierra la app. Cada ejercicio tiene cuatro
series; en el primero, las tres iniciales se identifican como aproximación y
la última, junto con las series de los demás ejercicios, como trabajo. El socio
puede iniciar y finalizar la rutina para registrar el tiempo de la sesión. El
perfil muestra el máximo de peso y las repeticiones de la última sesión, además
de los avances del último mes (incluido el día actual); administración/coach
también puede consultar ese historial. La pestaña de ejercicios solo muestra
asignaciones de la fecha actual, se limpia al cambiar el día y ofrece un estado
vacío si no hay rutina. Las rutinas aparecen en tiempo real.

## Avisos y notificaciones push

La pestaña `Info` permite enviar avisos a todos los socios o a uno específico.
El socio recibe un diálogo en tiempo real y el estado leído se guarda por socio
en `avisos/{avisoId}/lecturas/{uid}`. En Android/iOS la app solicita permiso
push, registra tokens FCM en `users/{uid}/fcm_tokens` y muestra notificaciones
locales cuando llegan mensajes con la app en primer plano.

Para enviar push cuando se crea un aviso, configura el backend:

1. Despliega las reglas actualizadas y activa Firebase Cloud Messaging.
2. En Android, verifica Google Services y los permisos de notificaciones. En
   iOS, configura APNs en Firebase y habilita Push Notifications en Xcode.
3. Crea una Cloud Function con Admin SDK que escuche `avisos/{avisoId}`. Para
   `destinatarioId == "todos"`, consulta los usuarios con rol `student`; para
   un UID, consulta solo ese usuario.
4. Lee sus tokens de `users/{uid}/fcm_tokens` y envía un mensaje FCM con título
   `Aviso del entrenador`, cuerpo `mensaje` y `noticeId` en `data`. Elimina
   tokens que FCM marque como inválidos y divide los envíos en lotes de hasta
   500 tokens.
5. Despliega la función con `firebase deploy --only functions`.

El envío FCM no se hace desde Flutter para no exponer credenciales de servidor.
La Web necesita además una clave VAPID y un service worker de Firebase
Messaging; el registro push cliente actual está habilitado para Android e iOS.

## Firma Android de producción

Las compilaciones `debug` no necesitan credenciales de firma. Una compilación
`release` requiere las variables de entorno siguientes; no guardes sus valores
en el repositorio:

```powershell
$env:BONOBOS_RELEASE_STORE_FILE = "C:\ruta\privada\bonobos-release.jks"
$env:BONOBOS_RELEASE_STORE_PASSWORD = "<contraseña del keystore>"
$env:BONOBOS_RELEASE_KEY_ALIAS = "<alias>"
$env:BONOBOS_RELEASE_KEY_PASSWORD = "<contraseña de la clave>"
flutter build appbundle --release
```
