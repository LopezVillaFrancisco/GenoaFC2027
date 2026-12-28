# Genoa FC 2027

Planilla del equipo (F5 / F7): partidos, asistencia, goles, puntuación, arquero, goles en contra y MVP.

La app está en `index.html`. En Vercel guarda los datos en Supabase; abierta suelta, solo en ese navegador.

- **Ver:** cualquiera con el link.
- **Cargar, editar o borrar:** hace falta la clave del equipo.
- **Votar:** con la misma clave, cada uno puntúa del 1 al 10 a los que jugaron. El voto se guarda sin nombre y la página solo muestra promedios, desde el tercer votante.

## Supabase

`supabase/schema.sql` crea la base completa. Las instrucciones están al principio del archivo.
La clave del equipo se elige en Supabase y no va en el repositorio ni en Vercel.

## Vercel

Importar el repositorio. Las variables de entorno son opcionales, para usar otro proyecto de Supabase:

- `SUPABASE_URL`: la URL del proyecto
- `SUPABASE_KEY`: la clave pública (`sb_publishable_...`), nunca la secreta

El resto ya está en `vercel.json`. Cada cambio en `main` se publica solo.
Si cambian las variables, hay que volver a hacer el deploy.
