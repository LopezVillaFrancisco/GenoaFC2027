# Genoa FC 2027

Planilla del equipo (F5 / F7): partidos, asistencia, goles, puntuación, arquero, goles en contra y MVP.

La app está en `index.html`. En Vercel guarda los datos en Supabase; abierta suelta, solo en ese navegador.

- **Ver:** cualquiera con el link.
- **Cargar, editar o borrar:** hace falta la clave del equipo.

## Supabase

`supabase/schema.sql` crea la base completa. Las instrucciones están al principio del archivo.
La clave del equipo se elige en Supabase y no va en el repositorio ni en Vercel.

## Vercel

Importar el repositorio y cargar estas variables de entorno antes del deploy:

- `SUPABASE_URL`: la URL del proyecto
- `SUPABASE_KEY`: la clave pública (`sb_publishable_...`), nunca la secreta

El resto ya está en `vercel.json`. Cada cambio en `main` se publica solo.
Si cambian las variables, hay que volver a hacer el deploy.
