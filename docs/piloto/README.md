# Cargar el piloto

Los comercios, menús y repartidores se cargan desde tres planillas. Copia
`docs/piloto/plantillas/` a otra carpeta, reemplaza los ejemplos y guarda cada
planilla como CSV. No subas tus archivos a git: llevan teléfonos.

```bash
# 1. Una sola vez: quién administra y cuánto cuesta el envío
bin/rails pilot:admin TELEFONO=0412-1234567 NOMBRE=Ana APELLIDO=Pérez
bin/rails pilot:delivery_fee MONTO=250

# 2. Revisar sin guardar, corregir lo que indique, y cargar
bin/rails pilot:check DIR=tmp/piloto
bin/rails pilot:load DIR=tmp/piloto
```

Con cualquier fila mal, no se guarda nada. Se puede cargar las veces que haga
falta: actualiza lo que ya existe.

- **comercios.csv**: `tipo` es restaurante, comida rápida, panadería, abasto u
  otro. `latitud` y `longitud` salen de Google Maps (clic derecho sobre el
  local; el primer número es la latitud). `radio_km` es hasta dónde entrega.
  El dueño entra a su panel con `telefono_dueno`.
- **menu.csv**: el orden de las filas nuevas es el orden del menú. Un producto
  que ya no esté en la planilla **deja de venderse**, así que incluye siempre
  el menú completo de cada comercio que aparezca. Cambiarle el nombre a un
  producto crea uno nuevo.
- **repartidores.csv**: `tope_efectivo` es cuánto efectivo puede llevar encima
  antes de entregarlo.

Un comercio que se registró en la web y fue aprobado se completa igual: usa el
mismo nombre y teléfono.

Los horarios no se controlan: el local pausa los pedidos desde su panel al cerrar.
