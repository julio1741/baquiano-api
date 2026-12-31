# Entorno gratuito de pruebas

Para probar con el equipo antes de pagar un servidor. **Solo con datos de
ejemplo**; el piloto con clientes va en `docs/despliegue.md`.

| Parte | Servicio |
|---|---|
| API y tareas programadas, base y Redis | Render (`render.yaml`) |
| Webs de clientes, admin y comercio | Vercel, un proyecto por repositorio |

## Límites

- La base se bloquea a los **30 días** y luego se borra. No hay respaldos.
- Es lenta: con los mismos límites, en el ensayo cada acción tomó 1 o 2 segundos.
- Tras 15 minutos sin visitas la API se duerme. Despertar tomó unos 50 segundos
  en el ensayo, y dormida no se cancelan los pedidos sin respuesta. Ábrela un
  minuto antes de probar.
- Un mismo teléfono espera 60 segundos entre un código y otro, también si entra
  a otra de las webs.
- Render puede reiniciarla cuando quiera, y Redis pierde lo que tenía en cola.
- El plan gratuito de Vercel es para uso personal o no comercial: no sirve para
  vender.
- Solo entran los teléfonos `PRUEBA_*`, todos con el mismo código. Quien
  conozca un teléfono y el código entra: no lo publiques.
- Las solicitudes de código se limitan a 10 cada 15 minutos por conexión, y
  detrás de Render varios probadores pueden compartir ese límite.

## Render

1. En dashboard.render.com, **New > Blueprint**, conectar GitHub y elegir
   `baquiano-api`, rama `feat/deploy`.
2. Completar lo que pide:
   - `PRUEBA_CODIGO`: 6 cifras al azar, no 123456.
   - `PRUEBA_ADMIN`, `PRUEBA_COMERCIO`, `PRUEBA_REPARTIDOR`: un celular cada uno;
     puede ser el mismo.
   - `PRUEBA_CLIENTES`: uno o varios celulares, separados por comas.
   - `CORS_ORIGINS`: por ahora `https://pendiente.vercel.app`.
3. Al terminar, `https://NOMBRE.onrender.com/health/jobs` responde `ok`. Crea
   solo el local de ejemplo y los usuarios.

## Vercel

**Add New > Project** para cada repositorio, con estas variables antes de
publicar (quedan escritas en la web al compilar). `API` es la dirección de Render.

| Proyecto | Variables |
|---|---|
| `pideloya-comercio` | `NEXT_PUBLIC_PIDELOYA_API_BASE_URL`=API |
| `pideloya-admin` | `NEXT_PUBLIC_PIDELOYA_API_BASE_URL`=API |
| `pideloya-web` | `NEXT_PUBLIC_PIDELOYA_API_BASE_URL`=API, `NEXT_PUBLIC_COMERCIO_APP_URL`=dirección de comercio, `NEXT_PUBLIC_PILOT_LATITUDE`=8.622, `NEXT_PUBLIC_PILOT_LONGITUDE`=-70.207, y para probar Pago Móvil, datos ficticios en `NEXT_PUBLIC_PAGO_MOVIL_BANK`, `_PHONE` y `_DOCUMENT` |

Por último, en Render, **Environment**: poner en `CORS_ORIGINS` las tres
direcciones, con `https://`, sin barra final y separadas por comas.
