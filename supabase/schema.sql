-- Genoa FC 2027: base de datos completa para Supabase.
-- Pegar todo en Supabase > SQL Editor > Run. Se puede volver a correr sin perder datos.
--
-- DESPUÉS, en una consulta aparte, elegir la clave del equipo (mínimo 10 caracteres):
--     select privado.fijar_clave('la clave que quieran');
-- No escribir la clave en este archivo: el repositorio es público.
--
-- Cualquiera con el link puede VER. Para cargar, editar o borrar hace falta la clave.

begin;

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- tablas

create table if not exists public.jugadores (
  id        text primary key check (length(id) between 1 and 40),
  nombre    text not null check (length(trim(nombre)) between 1 and 30),
  numero    int  check (numero between 0 and 99),
  posicion  text not null default 'campo' check (posicion in ('campo', 'arq')),
  activo    boolean not null default true,
  orden     int not null default 99
);
create unique index if not exists jugadores_nombre_unico on public.jugadores (lower(nombre));

create table if not exists public.partidos (
  id                   text primary key check (length(id) between 1 and 40),
  fecha                date not null,
  modalidad            text not null default 'F5' check (modalidad in ('F5', 'F7')),
  rival                text not null default '' check (length(rival) <= 60),
  cancha               text not null default '' check (length(cancha) <= 80),
  valor_cancha         numeric(12,2) check (valor_cancha >= 0),
  mvp_id               text references public.jugadores (id),
  notas                text not null default '' check (length(notas) <= 300),
  goles_invitados      int not null default 0 check (goles_invitados between 0 and 99),
  recibidos_invitados  int not null default 0 check (recibidos_invitados between 0 and 99),
  creado               timestamptz not null default now()
);
create index if not exists partidos_fecha on public.partidos (fecha);
create index if not exists partidos_mvp on public.partidos (mvp_id);

-- Una fila por cada jugador que FUE al partido. Si no hay fila, faltó.
create table if not exists public.participaciones (
  partido_id  text not null references public.partidos (id) on delete cascade,
  jugador_id  text not null references public.jugadores (id),
  goles       int not null default 0 check (goles between 0 and 99),
  atajo       boolean not null default false,
  recibidos   int not null default 0 check (recibidos between 0 and 99),
  puntaje     numeric(3,1) check (puntaje between 1 and 10 and puntaje * 2 = trunc(puntaje * 2)),
  primary key (partido_id, jugador_id),
  check (atajo or recibidos = 0)
);
create index if not exists participaciones_jugador on public.participaciones (jugador_id);

-- La foto va aparte para que la lista de jugadores cargue rápido.
-- La página la recorta y achica antes de guardarla.
create table if not exists public.fotos (
  jugador_id   text primary key references public.jugadores (id) on delete cascade,
  imagen       text not null check (length(imagen) <= 400000
                 and imagen ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$'),
  actualizada  timestamptz not null default now()
);

-- Votos anónimos: cada uno puntúa del 1 al 10 a los que jugaron.
-- "votante" es un código que cambia en cada partido: no dice quién votó ni sirve para seguirlo.
-- Sin fecha ni hora a propósito. Nadie puede leer esta tabla desde la página.
-- partido_id no tiene referencia para que los votos sobrevivan si se borra un partido y se deshace.
create table if not exists public.votos (
  partido_id  text not null,
  jugador_id  text not null references public.jugadores (id) on delete cascade,
  votante     text not null,
  puntaje     int  not null check (puntaje between 1 and 10),
  primary key (partido_id, votante, jugador_id)
);

-- ---------------------------------------------------------------- plantel inicial

-- Solo la primera vez, con la tabla vacía.
insert into public.jugadores (id, nombre, numero, posicion, orden)
select * from (values
  ('martin', 'Martin', 1, 'arq',   0),
  ('joaco',  'Joaco',  2, 'campo', 1),
  ('pipi',   'Pipi',   3, 'campo', 2),
  ('herni',  'Herni',  4, 'campo', 3),
  ('facha',  'Facha',  5, 'campo', 4),
  ('juli',   'Juli',   6, 'campo', 5),
  ('juani',  'Juani',  7, 'campo', 6)
) as inicial
where not exists (select 1 from public.jugadores);

-- ---------------------------------------------------------------- estadísticas

-- Lo único que se puede ver de los votos: cuántos votaron y, desde el tercero, los promedios
-- de los que recibieron al menos dos votos.
create or replace function public.resumen_votos()
returns table (partido_id text, votantes int, jugador_id text, votos int, promedio numeric)
language sql stable security definer set search_path = '' as $$
  with validos as (
    select v.partido_id, v.jugador_id, v.votante, v.puntaje
    from public.votos v
    join public.participaciones x on x.partido_id = v.partido_id and x.jugador_id = v.jugador_id
  ), gente as (
    select v.partido_id, count(distinct v.votante)::int as total from validos v group by v.partido_id
  )
  select g.partido_id, g.total, p.jugador_id, p.votos, p.promedio
  from gente g
  left join (
    select v.partido_id, v.jugador_id, count(*)::int as votos, round(avg(v.puntaje), 2) as promedio
    from validos v group by v.partido_id, v.jugador_id
    having count(*) >= 2  -- con uno solo, el promedio sería ese voto
  ) p on p.partido_id = g.partido_id and g.total >= 3;
$$;

-- El puntaje de cada partido: promedio de los votos. El que se carga con el partido cuenta como un voto más.
create or replace view public.puntajes with (security_invoker = true) as
select x.partido_id, x.jugador_id,
       case when v.votos is null then x.puntaje
            else round((coalesce(x.puntaje, 0) + v.promedio * v.votos)
                       / (v.votos + case when x.puntaje is null then 0 else 1 end), 1) end as puntaje,
       coalesce(v.votos, 0) as votos
from public.participaciones x
left join public.resumen_votos() v on v.partido_id = x.partido_id and v.jugador_id = x.jugador_id;

-- Cada partido con su número de fecha y el resultado.
create or replace view public.resultados with (security_invoker = true) as
select t.*,
       case when t.goles_favor > t.goles_contra then 'G'
            when t.goles_favor < t.goles_contra then 'P'
            else 'E' end as resultado
from (
  select p.*,
         extract(year from p.fecha)::int as temporada,
         row_number() over (partition by extract(year from p.fecha) order by p.fecha, p.creado, p.id)::int as numero_fecha,
         (p.goles_invitados + coalesce(s.goles, 0))::int as goles_favor,
         (p.recibidos_invitados + coalesce(s.recibidos, 0))::int as goles_contra,
         coalesce(s.asistentes, 0)::int as asistentes
  from public.partidos p
  left join (
    select partido_id, sum(goles) as goles, sum(recibidos) as recibidos, count(*) as asistentes
    from public.participaciones group by partido_id
  ) s on s.partido_id = p.id
) t;

-- Limpieza de una versión anterior de este archivo (capitán fijo). No afecta a una base nueva.
drop view if exists public.tabla_anual;
alter table public.jugadores drop constraint if exists la_10_es_del_capitan;
alter table public.jugadores drop column if exists capitan;

-- La tabla anual: reemplaza la hoja "Resumen" del Excel, con puntaje y ranking.
-- Puntos: 1 por jugar, 2 por gol, 3 por MVP, 3 por atajar con la valla invicta.
create or replace view public.tabla_anual with (security_invoker = true) as
with fechas as (
  select temporada, count(*)::int as total from public.resultados group by temporada
), numeros as (
  select r.temporada, x.jugador_id,
         count(*)::int as partidos,
         sum(x.goles)::int as goles,
         round(avg(q.puntaje), 2) as puntaje_promedio,
         (count(*) filter (where x.atajo))::int as veces_al_arco,
         sum(x.recibidos)::int as goles_en_contra,
         (count(*) filter (where x.atajo and r.goles_contra = 0))::int as vallas_invictas
  from public.participaciones x
  join public.resultados r on r.id = x.partido_id
  join public.puntajes q on q.partido_id = x.partido_id and q.jugador_id = x.jugador_id
  group by r.temporada, x.jugador_id
), figuras as (
  select temporada, mvp_id, count(*)::int as mvp
  from public.resultados where mvp_id is not null group by temporada, mvp_id
), junto as (
  select f.temporada, j.id as jugador_id, j.nombre, j.numero, j.posicion, j.activo,
         coalesce(n.partidos, 0) as partidos,
         round(100.0 * coalesce(n.partidos, 0) / f.total) as asistencia_pct,
         coalesce(n.goles, 0) as goles,
         round(n.goles::numeric / n.partidos, 2) as goles_por_partido,
         n.puntaje_promedio,
         coalesce(m.mvp, 0) as mvp,
         coalesce(n.veces_al_arco, 0) as veces_al_arco,
         coalesce(n.goles_en_contra, 0) as goles_en_contra,
         round(n.goles_en_contra::numeric / nullif(n.veces_al_arco, 0), 2) as en_contra_por_partido,
         coalesce(n.vallas_invictas, 0) as vallas_invictas,
         coalesce(n.partidos, 0) + 2 * coalesce(n.goles, 0) + 3 * coalesce(m.mvp, 0)
           + 3 * coalesce(n.vallas_invictas, 0) as puntos
  from fechas f
  cross join public.jugadores j
  left join numeros n on n.temporada = f.temporada and n.jugador_id = j.id
  left join figuras m on m.temporada = f.temporada and m.mvp_id = j.id
  where j.activo or n.jugador_id is not null
)
select rank() over (partition by temporada order by puntos desc)::int as puesto, junto.*
from junto;

-- Premio al MVP cada 10 partidos, contando todos desde el primero.
-- Gana quien más veces fue MVP; si empatan define el puntaje promedio y después los goles.
-- Los 5 que lo pelean ahora:
--   select * from premios_mvp where premio = (select max(premio) from premios_mvp) order by puesto limit 5;
create or replace view public.premios_mvp with (security_invoker = true) as
with numerados as (
  select id, mvp_id, ((row_number() over (order by fecha, creado, id) - 1) / 10 + 1)::int as premio
  from public.partidos
), tandas as (
  select premio, count(*)::int as jugados from numerados group by premio
), sumas as (
  select n.premio, x.jugador_id,
         (count(*) filter (where n.mvp_id = x.jugador_id))::int as mvp,
         round(avg(q.puntaje), 2) as puntaje_promedio,
         sum(x.goles)::int as goles
  from numerados n join public.participaciones x on x.partido_id = n.id
  join public.puntajes q on q.partido_id = x.partido_id and q.jugador_id = x.jugador_id
  group by n.premio, x.jugador_id
)
select s.premio, t.jugados as partidos_jugados, 10 - t.jugados as partidos_restantes,
       rank() over (partition by s.premio
                    order by s.mvp desc, coalesce(s.puntaje_promedio, 0) desc, s.goles desc)::int as puesto,
       j.id as jugador_id, j.nombre, s.mvp, s.puntaje_promedio, s.goles,
       (t.jugados = 10 and s.mvp > 0
        and rank() over (partition by s.premio
                         order by s.mvp desc, coalesce(s.puntaje_promedio, 0) desc, s.goles desc) = 1) as ganador
from sumas s
join tandas t on t.premio = s.premio
join public.jugadores j on j.id = s.jugador_id;

-- ---------------------------------------------------------------- clave del equipo

create schema if not exists privado;
revoke all on schema privado from public, anon, authenticated;

create table if not exists privado.clave (
  unica boolean primary key default true check (unica),
  hash  text not null
);
alter table privado.clave enable row level security;

create or replace function privado.fijar_clave(nueva text) returns text
language plpgsql set search_path = '' as $$
begin
  if nueva is null or length(nueva) < 10 or octet_length(nueva) > 72 then
    raise exception 'La clave tiene que tener entre 10 y 72 caracteres';
  end if;
  insert into privado.clave (hash) values (extensions.crypt(nueva, extensions.gen_salt('bf', 10)))
  on conflict (unica) do update set hash = excluded.hash;
  return 'Clave guardada';
end $$;

create or replace function privado.exigir_clave(clave text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from privado.clave c where c.hash = extensions.crypt(clave, c.hash)) then
    raise exception 'Clave incorrecta' using errcode = '28000';
  end if;
end $$;

revoke all on all functions in schema privado from public, anon, authenticated;

-- ---------------------------------------------------------------- acciones de la página

create or replace function public.clave_correcta(clave text) returns boolean
language sql security definer set search_path = '' as $$
  select exists (select 1 from privado.clave c where c.hash = extensions.crypt(clave_correcta.clave, c.hash));
$$;

create or replace function public.guardar_jugador(clave text, jugador jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare v_id text := jugador->>'id';
begin
  perform privado.exigir_clave(clave);
  insert into public.jugadores (id, nombre, numero, posicion, activo, orden)
  values (v_id, trim(jugador->>'nombre'), (jugador->>'numero')::int,
          coalesce(jugador->>'posicion', 'campo'),
          coalesce((jugador->>'activo')::boolean, true),
          coalesce((jugador->>'orden')::int, 99))
  on conflict (id) do update set
    nombre = excluded.nombre, numero = excluded.numero, posicion = excluded.posicion,
    activo = excluded.activo, orden = excluded.orden;
  return v_id;
end $$;

-- Solo borra a quien nunca jugó. Al resto se le da de baja (activo = false) y conserva sus números.
create or replace function public.borrar_jugador(clave text, id text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_clave(clave);
  if exists (select 1 from public.participaciones x where x.jugador_id = borrar_jugador.id)
     or exists (select 1 from public.partidos p where p.mvp_id = borrar_jugador.id) then
    raise exception 'Ese jugador ya tiene partidos: dalo de baja en vez de borrarlo';
  end if;
  delete from public.jugadores j where j.id = borrar_jugador.id;
end $$;

create or replace function public.guardar_foto(clave text, id text, imagen text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_clave(clave);
  insert into public.fotos (jugador_id, imagen) values (guardar_foto.id, guardar_foto.imagen)
  on conflict (jugador_id) do update set imagen = excluded.imagen, actualizada = now();
end $$;

create or replace function public.borrar_foto(clave text, id text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_clave(clave);
  delete from public.fotos f where f.jugador_id = borrar_foto.id;
end $$;

-- Crea o edita un partido entero (datos y jugadores) de una sola vez: o se guarda todo o nada.
-- partido: { id, fecha, modalidad, rival, cancha, valor_cancha, mvp_id, notas,
--            goles_invitados, recibidos_invitados, creado?,
--            participaciones: [{ jugador_id, goles, atajo, recibidos, puntaje }] }
create or replace function public.guardar_partido(clave text, partido jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_id  text := partido->>'id';
  v_mvp text := nullif(partido->>'mvp_id', '');
begin
  perform privado.exigir_clave(clave);
  if coalesce(jsonb_typeof(partido->'participaciones'), '') <> 'array'
     or jsonb_array_length(partido->'participaciones') = 0 then
    raise exception 'Falta marcar quiénes fueron';
  end if;

  insert into public.partidos (id, fecha, modalidad, rival, cancha, valor_cancha, mvp_id, notas,
                               goles_invitados, recibidos_invitados, creado)
  values (v_id, (partido->>'fecha')::date, coalesce(partido->>'modalidad', 'F5'),
          coalesce(partido->>'rival', ''), coalesce(partido->>'cancha', ''),
          nullif(partido->>'valor_cancha', '')::numeric, v_mvp, coalesce(partido->>'notas', ''),
          coalesce((partido->>'goles_invitados')::int, 0),
          coalesce((partido->>'recibidos_invitados')::int, 0),
          coalesce((partido->>'creado')::timestamptz, now()))
  on conflict (id) do update set
    fecha = excluded.fecha, modalidad = excluded.modalidad, rival = excluded.rival,
    cancha = excluded.cancha, valor_cancha = excluded.valor_cancha, mvp_id = excluded.mvp_id,
    notas = excluded.notas, goles_invitados = excluded.goles_invitados,
    recibidos_invitados = excluded.recibidos_invitados;

  delete from public.participaciones x where x.partido_id = v_id;
  insert into public.participaciones (partido_id, jugador_id, goles, atajo, recibidos, puntaje)
  select v_id, e->>'jugador_id', coalesce((e->>'goles')::int, 0), coalesce((e->>'atajo')::boolean, false),
         coalesce((e->>'recibidos')::int, 0), nullif(e->>'puntaje', '')::numeric
  from jsonb_array_elements(partido->'participaciones') e;

  if v_mvp is not null and not exists (
    select 1 from public.participaciones x where x.partido_id = v_id and x.jugador_id = v_mvp) then
    raise exception 'El MVP tiene que haber ido al partido';
  end if;
  return v_id;
end $$;

create or replace function public.borrar_partido(clave text, id text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform privado.exigir_clave(clave);
  delete from public.partidos p where p.id = borrar_partido.id;
end $$;

-- Guarda los votos de una persona para un partido. Si ya había votado, los reemplaza.
-- votante: código al azar que guarda su celular. votos: [{ jugador_id, puntaje }]
create or replace function public.votar(clave text, partido text, votante text, votos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_quien text;
  v_van   int;
  v_max   int;
begin
  perform privado.exigir_clave(clave);
  if votante is null or length(votante) not between 20 and 80 then
    raise exception 'No se pudo identificar este celular. Recargá la página.';
  end if;
  if coalesce(jsonb_typeof(votos), '') <> 'array' or jsonb_array_length(votos) = 0 then
    raise exception 'Falta puntuar al menos a uno';
  end if;
  -- de a uno por partido, para que la cuenta de abajo no falle
  perform 1 from public.partidos p where p.id = votar.partido for update;
  if not found then raise exception 'Ese partido ya no está'; end if;
  if exists (select 1 from jsonb_array_elements(votos) e
             where not exists (select 1 from public.participaciones x
                               where x.partido_id = votar.partido and x.jugador_id = e->>'jugador_id')) then
    raise exception 'Solo se puede votar a los que jugaron';
  end if;

  v_quien := encode(extensions.digest(votar.partido || ':' || votar.votante, 'sha256'), 'hex');
  select count(distinct v.votante) into v_van
  from public.votos v where v.partido_id = votar.partido and v.votante <> v_quien;
  select count(*) into v_max from public.participaciones x where x.partido_id = votar.partido;
  if v_van >= v_max then raise exception 'Ya votaron todos los que jugaron este partido'; end if;

  delete from public.votos v where v.partido_id = votar.partido and v.votante = v_quien;
  insert into public.votos (partido_id, jugador_id, votante, puntaje)
  select votar.partido, e->>'jugador_id', v_quien, (e->>'puntaje')::int
  from jsonb_array_elements(votos) e;
end $$;

-- ---------------------------------------------------------------- permisos

alter table public.jugadores       enable row level security;
alter table public.partidos        enable row level security;
alter table public.participaciones enable row level security;
alter table public.fotos           enable row level security;
alter table public.votos           enable row level security;  -- sin permisos: nadie la lee

drop policy if exists "todos ven" on public.jugadores;
drop policy if exists "todos ven" on public.partidos;
drop policy if exists "todos ven" on public.participaciones;
drop policy if exists "todos ven" on public.fotos;
create policy "todos ven" on public.jugadores       for select to anon, authenticated using (true);
create policy "todos ven" on public.partidos        for select to anon, authenticated using (true);
create policy "todos ven" on public.participaciones for select to anon, authenticated using (true);
create policy "todos ven" on public.fotos           for select to anon, authenticated using (true);

-- Nadie escribe directo en las tablas: solo a través de las funciones, que piden la clave.
revoke all on public.votos from public, anon, authenticated;
revoke all on public.jugadores, public.partidos, public.participaciones, public.fotos, public.puntajes,
              public.resultados, public.tabla_anual, public.premios_mvp from public, anon, authenticated;
grant select on public.jugadores, public.partidos, public.participaciones, public.fotos, public.puntajes,
                public.resultados, public.tabla_anual, public.premios_mvp to anon, authenticated;

revoke all on function public.clave_correcta(text), public.guardar_jugador(text, jsonb),
  public.borrar_jugador(text, text), public.guardar_partido(text, jsonb),
  public.borrar_partido(text, text), public.guardar_foto(text, text, text),
  public.borrar_foto(text, text), public.votar(text, text, text, jsonb), public.resumen_votos() from public;
grant execute on function public.clave_correcta(text), public.guardar_jugador(text, jsonb),
  public.borrar_jugador(text, text), public.guardar_partido(text, jsonb),
  public.borrar_partido(text, text), public.guardar_foto(text, text, text),
  public.borrar_foto(text, text), public.votar(text, text, text, jsonb), public.resumen_votos() to anon, authenticated;

-- ---------------------------------------------------------------- tiempo real

do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['jugadores', 'partidos', 'participaciones', 'fotos'] loop
      if not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

commit;
