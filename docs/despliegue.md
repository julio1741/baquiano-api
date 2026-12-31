# Despliegue del piloto

Todo corre en un servidor: base de datos, Redis, API, tareas programadas, las
tres webs y Caddy, que obtiene los certificados HTTPS. Los archivos están en
`deploy/`.

**No abras al público sin un proveedor que envíe los códigos de acceso.** Hasta
entonces solo se entra con `pilot:login_code` (más abajo).

## Preparar el servidor

1. Servidor Ubuntu 24.04 de 4 GB de RAM y 2 CPU, procesador x86 (la imagen de
   PostGIS no existe para ARM), con acceso solo por llave SSH y los puertos
   22, 80 y 443 abiertos.
2. Registros DNS tipo A hacia el servidor para el dominio, `www`, `admin`,
   `comercio` y `api`.
3. Memoria de reserva para compilar, y Docker con sus instrucciones oficiales
   (docs.docker.com/engine/install/ubuntu):

   ```bash
   fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
   echo '/swapfile none swap sw 0 0' >> /etc/fstab
   ```
4. Los cuatro repositorios en carpetas hermanas, en `/opt/pideloya`:
   `baquiano-api`, `pideloya-web`, `pideloya-admin` y `pideloya-comercio`.

## Primera publicación

```bash
cd /opt/pideloya/baquiano-api/deploy
./preparar.sh          # crea .env con claves nuevas
nano .env              # dominio, cuenta de Pago Móvil, teléfonos
./publicar.sh
```

Guarda una copia de `.env` en un gestor de contraseñas, fuera del servidor.
**Un respaldo de la base sin esas claves no sirve:** los teléfonos y documentos
están cifrados con ellas.

Los datos de `.env` que ve el cliente (Pago Móvil, teléfono, dominio) quedan
dentro de las webs al compilar: después de cambiarlos, corre `./publicar.sh`.

Luego, el primer administrador, la tarifa y las planillas de `docs/piloto`:

```bash
docker compose exec api bin/rails pilot:admin TELEFONO=0412-1234567 NOMBRE=Ana APELLIDO=Pérez
docker compose exec api bin/rails pilot:delivery_fee MONTO=250
docker compose cp ./piloto api:/tmp/piloto
docker compose exec api bin/rails pilot:check DIR=/tmp/piloto
docker compose exec api bin/rails pilot:load DIR=/tmp/piloto
```

Para dar un código a alguien que no lo recibe (pide el código en la web
primero, y usa este en su lugar):

```bash
docker compose exec api bin/rails pilot:login_code TELEFONO=0412-1234567
```

## Publicar cambios

`git pull` en los repositorios que cambiaron y `./publicar.sh`. Respalda la
base antes y aplica las migraciones. Hay un corte de menos de un minuto:
hazlo fuera de las horas de comida.

Para volver atrás, `git checkout` del commit anterior y `./publicar.sh`. Si el
cambio traía una migración, revisa antes si el código anterior la soporta.

## Respaldos

`crontab -e` en el servidor, a las 4 a. m. de Venezuela (8:00 UTC):

```
0 8 * * * /opt/pideloya/baquiano-api/deploy/respaldar.sh >> /var/log/pideloya-respaldo.log 2>&1
```

Quedan 14 días en `/var/backups/pideloya`. Para tener copia fuera del servidor,
configura `rclone` y agrega `RESPALDO_REMOTO=nombre:carpeta` a `.env`.

`./restaurar.sh ARCHIVO` restaura en una base nueva, sin tocar la actual, y dice
cómo cambiarse a ella. Pruébalo antes de salir y una vez al mes.

## Vigilancia

En un monitor externo (UptimeRobot u otro), avisar si alguno falla:

- `https://DOMINIO/pedir`
- `https://api.DOMINIO/health/ready`: API, base y Redis.
- `https://api.DOMINIO/health/jobs`: si falla, los pedidos sin respuesta no se
  cancelan solos.

Para mirar: `docker compose ps`, `docker compose logs --tail 100 api` y `df -h`.

## Lista para el día de salida

- [ ] Llegan los códigos de acceso a un teléfono Movistar, uno Digitel y uno Movilnet
- [ ] La cuenta de Pago Móvil que muestra la web es la correcta (paga Bs 1 de prueba)
- [ ] Tarifa de envío, teléfono de operaciones y correo de contacto reales
- [ ] Zona de entrega revisada con los repartidores
- [ ] Menús y precios confirmados por cada local
- [ ] Un pedido completo por Pago Móvil y otro en efectivo, con teléfonos reales
- [ ] Un pedido rechazado, con su reembolso
- [ ] Respaldo restaurado con éxito, y `.env` guardado fuera del servidor
- [ ] Monitor externo activo y probado
- [ ] Definido quién atiende el admin, en qué horario, y cómo se avisa al repartidor
