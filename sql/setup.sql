-- Base de dados completa do site: cole TUDO no SQL Editor do Supabase e clique Run.
-- O utilizador admin é criado no fim do ficheiro.
-- No servidor use a chave SUPABASE_SERVICE_ROLE_KEY (as tabelas têm RLS; a anon key não lê nada).

begin;

-- Trava: não mexer numa base de outro projeto.
do $$
begin
  if to_regclass('public.purchases') is not null and to_regclass('public.videos') is null then
    raise exception 'Esta base já tem uma tabela purchases de outro projeto. Use um projeto Supabase novo.';
  end if;
end $$;

create table if not exists public.videos (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text default '',
  price numeric(10, 2) not null default 0,
  duration text default '',
  video_file_id text,
  public_video_url text,
  poster_at numeric default 1,
  product_link text,
  is_active boolean not null default true,
  is_free boolean not null default false,
  sort_order integer not null default 0,
  views integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.video_sources (
  id uuid primary key default gen_random_uuid(),
  video_id uuid not null references public.videos(id) on delete cascade,
  source_file_id text,
  position integer not null default 0
);

create table if not exists public.users (
  id uuid primary key default gen_random_uuid(),
  email text not null unique,
  name text,
  role text not null default 'admin',
  password_hash text not null
);

create table if not exists public.sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  token text not null unique,
  user_agent text,
  is_active boolean not null default true,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table if not exists public.site_config (
  id uuid primary key default gen_random_uuid(),
  video_list_title text,
  telegram_username text,
  crypto jsonb not null default '[]'::jsonb,
  wasabi_config jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.purchases (
  id uuid primary key default gen_random_uuid(),
  video_id uuid references public.videos(id) on delete set null,
  buyer_email text not null,
  buyer_name text,
  transaction_id text not null unique,
  payment_method text not null,
  amount numeric(10, 2) not null,
  currency text not null default 'usd',
  status text not null default 'completed' check (status in ('pending', 'completed', 'failed', 'refunded')),
  video_title text,
  product_link text,
  metadata jsonb,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
alter table public.purchases drop constraint if exists purchases_payment_method_check;
alter table public.purchases add constraint purchases_payment_method_check
  check (payment_method in ('whop', 'who', 'stripe', 'crypto', 'paypal', 'payjsr', 'walled'));

create index if not exists idx_purchases_email on public.purchases(buyer_email);
create index if not exists idx_purchases_created_at on public.purchases(created_at desc);

create table if not exists public.walled_orders (
  order_id uuid primary key,
  request_key uuid not null unique,
  video_id uuid references public.videos(id) on delete set null,
  bundle boolean not null default false,
  title text not null,
  amount_minor integer not null check (amount_minor > 0),
  currency text not null default 'usd',
  product_id text not null,
  session_id text unique,
  checkout_url text,
  environment text,
  status text not null default 'creating',
  walled_status text,
  transaction_id text,
  last_error text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_walled_orders_status on public.walled_orders(status);
create index if not exists idx_walled_orders_transaction on public.walled_orders(transaction_id);

create table if not exists public.walled_webhook_events (
  event_id text primary key,
  event_type text not null,
  payload jsonb not null,
  received_at timestamptz not null default now(),
  processed_at timestamptz
);

-- Contador de visualizações (o servidor chama rpc('increment', ...)).
create or replace function public.increment(table_name text, row_id uuid, column_name text)
returns void language sql set search_path = '' as $$
  update public.videos set views = views + 1
  where id = row_id and table_name = 'videos' and column_name = 'views';
$$;

-- Só o servidor (service_role) acede.
alter table public.videos enable row level security;
alter table public.video_sources enable row level security;
alter table public.users enable row level security;
alter table public.sessions enable row level security;
alter table public.site_config enable row level security;
alter table public.purchases enable row level security;
alter table public.walled_orders enable row level security;
alter table public.walled_webhook_events enable row level security;

revoke all on public.videos, public.video_sources, public.users, public.sessions, public.site_config,
  public.purchases, public.walled_orders, public.walled_webhook_events from anon, authenticated;
grant all on public.videos, public.video_sources, public.users, public.sessions, public.site_config,
  public.purchases, public.walled_orders, public.walled_webhook_events to service_role;
revoke execute on function public.increment(text, uuid, text) from public, anon, authenticated;
grant execute on function public.increment(text, uuid, text) to service_role;

insert into public.site_config (telegram_username)
select null where not exists (select 1 from public.site_config);

-- ADMIN: senha fraca e visível neste ficheiro; troque no painel depois do primeiro login.
-- Se o email já existir, não altera nada (rodar de novo não repõe a senha).
insert into public.users (email, name, role, password_hash)
values ('adimn@gmail.com', 'Admin', 'admin', encode(sha256(convert_to('entrar', 'UTF8')), 'hex'))
on conflict (email) do nothing;

commit;
