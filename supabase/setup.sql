-- =====================================================================
-- Full Cleaner · Gestión interna — estructura de la base de datos
-- Se ejecuta una sola vez en un proyecto nuevo de Supabase.
-- Solo usuarios con sesión iniciada (creados por el administrador)
-- pueden leer o modificar datos.
-- =====================================================================

-- ---------- Ajustes generales (listas de prendas, categorías, etc.) ----------
create table if not exists public.config (
  id          text primary key,
  data        jsonb not null default '{}'::jsonb,
  actualizado timestamptz default now()
);

-- ---------- Trabajadores ----------
create table if not exists public.trabajadores (
  id            text primary key,
  nombre        text not null,
  rut           text,
  division      text check (division in ('bsf', 'kovacs')),
  grupo         text,
  lugar         text,
  cargo         text,
  fecha_ingreso date,
  tallas        jsonb not null default '{}'::jsonb,
  telefono      text,
  notas         text,
  activo        boolean not null default true,
  fecha_baja    date,
  motivo_baja   text,
  origen        text,
  creado        timestamptz not null default now(),
  actualizado   timestamptz,
  creado_por    uuid default auth.uid()
);

-- ---------- Entregas de ropa y EPP (con firma digital) ----------
create table if not exists public.entregas (
  id                text primary key,
  trabajador_id     text references public.trabajadores(id) on delete set null,
  trabajador_nombre text,
  division          text,
  grupo             text,
  fecha             date not null,
  items             jsonb not null default '[]'::jsonb,
  firma             jsonb,
  papel             boolean not null default false,
  nota              text,
  origen            text,
  creado            timestamptz not null default now(),
  creado_por        uuid default auth.uid(),
  creado_por_email  text default (auth.jwt() ->> 'email'),
  firmado_el        timestamptz,
  pedir_firma       boolean not null default false,
  firmado_por_email text
);
alter table public.entregas add column if not exists firmado_el timestamptz;
alter table public.trabajadores add column if not exists lugar text;
alter table public.entregas add column if not exists pedir_firma boolean not null default false;
alter table public.entregas add column if not exists firmado_por_email text;
create index if not exists entregas_trabajador_idx on public.entregas (trabajador_id, fecha desc);

-- ---------- Gastos (facturas) ----------
create table if not exists public.gastos (
  id            text primary key,
  fecha         date,
  proveedor     text,
  rut_proveedor text,
  numero        text,
  categoria     text,
  division      text check (division in ('bsf', 'kovacs', 'general')),
  neto          bigint not null default 0,
  iva           bigint not null default 0,
  total         bigint not null default 0,
  detalle       text,
  revisado      boolean not null default false,
  foto_path     text,
  forma_pago    text,
  origen        text,
  creado        timestamptz not null default now(),
  actualizado   timestamptz,
  creado_por    uuid default auth.uid()
);
create index if not exists gastos_fecha_idx on public.gastos (fecha desc);

-- ---------- Seguridad: solo usuarios con sesión iniciada ----------
alter table public.config       enable row level security;
alter table public.trabajadores enable row level security;
alter table public.entregas     enable row level security;
alter table public.gastos       enable row level security;

do $$
declare t text;
begin
  foreach t in array array['config', 'trabajadores', 'entregas', 'gastos'] loop
    execute format('drop policy if exists "usuarios_leen" on public.%I', t);
    execute format('drop policy if exists "usuarios_crean" on public.%I', t);
    execute format('drop policy if exists "usuarios_editan" on public.%I', t);
    execute format('drop policy if exists "usuarios_borran" on public.%I', t);
    execute format('create policy "usuarios_leen" on public.%I for select to authenticated using (true)', t);
    execute format('create policy "usuarios_crean" on public.%I for insert to authenticated with check (true)', t);
    execute format('create policy "usuarios_editan" on public.%I for update to authenticated using (true) with check (true)', t);
    execute format('create policy "usuarios_borran" on public.%I for delete to authenticated using (true)', t);
  end loop;
end $$;

-- Nadie sin sesión puede tocar las tablas.
revoke all on public.config, public.trabajadores, public.entregas, public.gastos from anon;
grant select, insert, update, delete on public.config, public.trabajadores, public.entregas, public.gastos to authenticated;

-- ---------- Cambios en vivo (para que todos vean lo mismo al instante) ----------
do $$
begin
  begin alter publication supabase_realtime add table public.trabajadores; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.entregas;     exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.gastos;       exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.config;       exception when duplicate_object then null; end;
end $$;

-- ---------- Fotos de facturas (almacenamiento privado) ----------
insert into storage.buckets (id, name, public)
values ('facturas', 'facturas', false)
on conflict (id) do nothing;

drop policy if exists "facturas_leer"   on storage.objects;
drop policy if exists "facturas_subir"  on storage.objects;
drop policy if exists "facturas_editar" on storage.objects;
drop policy if exists "facturas_borrar" on storage.objects;
create policy "facturas_leer"   on storage.objects for select to authenticated using (bucket_id = 'facturas');
create policy "facturas_subir"  on storage.objects for insert to authenticated with check (bucket_id = 'facturas');
create policy "facturas_editar" on storage.objects for update to authenticated using (bucket_id = 'facturas');
create policy "facturas_borrar" on storage.objects for delete to authenticated using (bucket_id = 'facturas');
-- Equipos entregados en sucursales (hidrolavadoras, aspiradoras)
create table if not exists public.equipos (
  id               text primary key,
  fecha            date not null,
  division         text not null default 'kovacs',
  sucursal         text not null,
  tipo             text not null check (tipo in ('Hidrolavadora', 'Aspiradora')),
  marca            text,
  modelo           text,
  motivo           text,
  recibido_por     text,
  nota             text,
  origen           text,
  creado           timestamptz not null default now(),
  actualizado      timestamptz,
  creado_por       uuid default auth.uid(),
  creado_por_email text default (auth.jwt() ->> 'email')
);
create index if not exists equipos_sucursal_idx on public.equipos (sucursal, fecha desc);
alter table public.equipos enable row level security;
drop policy if exists "usuarios_leen" on public.equipos;
drop policy if exists "usuarios_crean" on public.equipos;
drop policy if exists "usuarios_editan" on public.equipos;
drop policy if exists "usuarios_borran" on public.equipos;
create policy "usuarios_leen" on public.equipos for select to authenticated using (true);
create policy "usuarios_crean" on public.equipos for insert to authenticated with check (true);
create policy "usuarios_editan" on public.equipos for update to authenticated using (true) with check (true);
create policy "usuarios_borran" on public.equipos for delete to authenticated using (true);
revoke all on public.equipos from anon;
grant select, insert, update, delete on public.equipos to authenticated;
do $$ begin
  begin alter publication supabase_realtime add table public.equipos; exception when duplicate_object then null; end;
end $$;
-- Stock de bodega: productos (con sus tallas) y movimientos (ingresos, entregas, ajustes)
create table if not exists public.stock_productos (
  id          text primary key,
  nombre      text not null,
  prenda      text,
  color       text,
  tallas      jsonb not null default '[]'::jsonb,
  activo      boolean not null default true,
  creado      timestamptz not null default now(),
  actualizado timestamptz
);
create table if not exists public.stock_movimientos (
  id               text primary key,
  fecha            date not null,
  producto_id      text not null references public.stock_productos(id) on delete cascade,
  talla            text not null,
  cantidad         integer not null,
  tipo             text not null check (tipo in ('ingreso', 'entrega', 'ajuste')),
  entrega_id       text,
  trabajador_id    text,
  nota             text,
  origen           text,
  creado           timestamptz not null default now(),
  creado_por_email text default (auth.jwt() ->> 'email')
);
create index if not exists stock_mov_producto_idx on public.stock_movimientos (producto_id, talla);
create index if not exists stock_mov_entrega_idx on public.stock_movimientos (entrega_id);
do $$
declare t text;
begin
  foreach t in array array['stock_productos', 'stock_movimientos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "usuarios_leen" on public.%I', t);
    execute format('drop policy if exists "usuarios_crean" on public.%I', t);
    execute format('drop policy if exists "usuarios_editan" on public.%I', t);
    execute format('drop policy if exists "usuarios_borran" on public.%I', t);
    execute format('create policy "usuarios_leen" on public.%I for select to authenticated using (true)', t);
    execute format('create policy "usuarios_crean" on public.%I for insert to authenticated with check (true)', t);
    execute format('create policy "usuarios_editan" on public.%I for update to authenticated using (true) with check (true)', t);
    execute format('create policy "usuarios_borran" on public.%I for delete to authenticated using (true)', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when duplicate_object then null; end;
  end loop;
end $$;

-- ================= Asistencia (Jardineros y Kovacs) =================
-- Una fila por persona y día. id = 'a-' || fecha || '-' || trabajador_id
-- codigo: T trabajó, F falta, L libre, V vacaciones, LM licencia médica, P permiso (Jardineros)
create table if not exists public.asistencia (
  id               text primary key,
  fecha            date not null,
  trabajador_id    text not null,
  codigo           text not null check (codigo in ('T', 'F', 'L', 'V', 'LM', 'P')),
  horas_extra      numeric(4,1) not null default 0,
  nota             text,
  division         text,
  grupo            text,
  lugar            text,
  creado           timestamptz not null default now(),
  actualizado      timestamptz,
  creado_por_email text default (auth.jwt() ->> 'email')
);
create unique index if not exists asistencia_dia_persona on public.asistencia (fecha, trabajador_id);
alter table public.asistencia enable row level security;
drop policy if exists "usuarios_leen" on public.asistencia;
drop policy if exists "usuarios_crean" on public.asistencia;
drop policy if exists "usuarios_editan" on public.asistencia;
drop policy if exists "usuarios_borran" on public.asistencia;
create policy "usuarios_leen" on public.asistencia for select to authenticated using (true);
create policy "usuarios_crean" on public.asistencia for insert to authenticated with check (true);
create policy "usuarios_editan" on public.asistencia for update to authenticated using (true) with check (true);
create policy "usuarios_borran" on public.asistencia for delete to authenticated using (true);
revoke all on public.asistencia from anon;
grant select, insert, update, delete on public.asistencia to authenticated;
do $$ begin
  begin alter publication supabase_realtime add table public.asistencia; exception when duplicate_object then null; end;
end $$;

-- ================= Asistencia: apoyos y cambios de sucursal =================
alter table public.trabajadores add column if not exists sucursal_desde date;
alter table public.asistencia add column if not exists apoyo boolean not null default false;
alter table public.asistencia add column if not exists reemplaza_id text;

-- 2026-12-10: Equipos también para Full Lavado (carwash, mismos dueños): division 'fulllavado' y tipo Pulidora
alter table public.equipos drop constraint if exists equipos_tipo_check;
alter table public.equipos add constraint equipos_tipo_check check (tipo in ('Hidrolavadora', 'Aspiradora', 'Pulidora'));

-- ================= Quincenas =================
-- Una fila por persona y mes. id = 'qn-' || mes || '-' || trabajador_id. monto en pesos (sin decimales).
-- division/grupo/lugar/trabajador_nombre quedan como estaban al anotarla.
create table if not exists public.quincenas (
  id                text primary key,
  mes               text not null check (mes ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
  trabajador_id     text not null,
  trabajador_nombre text,
  monto             integer not null check (monto >= 0),
  division          text,
  grupo             text,
  lugar             text,
  creado            timestamptz not null default now(),
  actualizado       timestamptz,
  creado_por_email  text default (auth.jwt() ->> 'email')
);
create unique index if not exists quincenas_mes_persona on public.quincenas (mes, trabajador_id);
alter table public.quincenas enable row level security;
drop policy if exists "usuarios_leen" on public.quincenas;
drop policy if exists "usuarios_crean" on public.quincenas;
drop policy if exists "usuarios_editan" on public.quincenas;
drop policy if exists "usuarios_borran" on public.quincenas;
create policy "usuarios_leen" on public.quincenas for select to authenticated using (true);
create policy "usuarios_crean" on public.quincenas for insert to authenticated with check (true);
create policy "usuarios_editan" on public.quincenas for update to authenticated using (true) with check (true);
create policy "usuarios_borran" on public.quincenas for delete to authenticated using (true);
revoke all on public.quincenas from anon;
grant select, insert, update, delete on public.quincenas to authenticated;
do $$ begin
  begin alter publication supabase_realtime add table public.quincenas; exception when duplicate_object then null; end;
end $$;

-- 2026-12-14: personal de "Nuevos clientes" (division 'clientes'; el cliente va en grupo y la lista en config.clientesNuevos)
alter table public.trabajadores drop constraint if exists trabajadores_division_check;
alter table public.trabajadores add constraint trabajadores_division_check check (division in ('bsf', 'kovacs', 'clientes'));
