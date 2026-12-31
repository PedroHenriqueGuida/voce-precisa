-- =============================================================================
-- VOCÊ PRECISA — banco de dados no Supabase (versão 1)
--
-- Como aplicar: Supabase → SQL Editor → New query → colar este ficheiro → Run.
-- Pode ser executado de novo sem perder dados (tabelas só são criadas se não
-- existirem; funções e políticas são substituídas).
--
-- Modelo de segurança
-- -------------------
-- * A chave pública do site é visível no navegador (é normal no Supabase).
-- * Por isso TODAS as tabelas têm Row Level Security ligado e NENHUMA política
--   de acesso direto: ninguém lê nem escreve nas tabelas pela API.
-- * Tudo passa por funções (RPC) que verificam quem está a pedir e aplicam as
--   regras do negócio — as mesmas da versão em Python:
--     - o prestador só vê pedidos abertos da sua categoria e dos seus concelhos;
--     - o telefone do cliente só é mostrado ao prestador cuja proposta foi
--       aceite, e só enquanto as autorizações estiverem ativas;
--     - cada acontecimento fica registado em request_events.
-- * As fotografias ficam num "bucket" privado; só as vê quem pode ver o pedido.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Tabelas
-- -----------------------------------------------------------------------------

create table if not exists public.profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    account_type text not null check (account_type in ('cliente', 'prestador', 'admin')),
    name text not null,
    email text not null,
    phone text,
    locality text,
    company text,
    category text,
    description text,
    status text not null default 'active' check (status in ('active', 'blocked')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.provider_areas (
    user_id uuid not null references public.profiles (id) on delete cascade,
    municipality text not null,
    primary key (user_id, municipality)
);

create table if not exists public.service_requests (
    id bigint generated always as identity primary key,
    client_id uuid not null references public.profiles (id),
    category text not null,
    description text not null,
    municipality text not null,
    area_detail text,
    status text not null default 'aberta'
        check (status in ('aberta', 'fechada', 'concluida', 'cancelada')),
    accepted_proposal_id bigint,
    final_amount_cents integer,
    completed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index if not exists idx_requests_client on public.service_requests (client_id);
create index if not exists idx_requests_match on public.service_requests (status, category, municipality);

create table if not exists public.request_photos (
    id bigint generated always as identity primary key,
    request_id bigint not null references public.service_requests (id) on delete cascade,
    object_path text not null unique,
    created_at timestamptz not null default now()
);

create table if not exists public.request_recipients (
    request_id bigint not null references public.service_requests (id) on delete cascade,
    provider_id uuid not null references public.profiles (id) on delete cascade,
    forwarded_at timestamptz not null default now(),
    viewed_at timestamptz,
    primary key (request_id, provider_id)
);

create table if not exists public.proposals (
    id bigint generated always as identity primary key,
    request_id bigint not null references public.service_requests (id) on delete cascade,
    provider_id uuid not null references public.profiles (id),
    amount_cents integer not null check (amount_cents > 0),
    description text not null,
    status text not null default 'apresentada'
        check (status in ('apresentada', 'recusada', 'nova_solicitada', 'aceita', 'nao_selecionada', 'cancelada')),
    client_note text,
    created_at timestamptz not null default now(),
    decided_at timestamptz
);
create index if not exists idx_proposals_request on public.proposals (request_id);
create index if not exists idx_proposals_provider on public.proposals (provider_id);

create table if not exists public.request_events (
    id bigint generated always as identity primary key,
    request_id bigint not null references public.service_requests (id) on delete cascade,
    proposal_id bigint,
    actor_id uuid references public.profiles (id),
    event_type text not null,
    details jsonb,
    created_at timestamptz not null default now()
);
create index if not exists idx_events_request on public.request_events (request_id);

create table if not exists public.consents (
    id bigint generated always as identity primary key,
    user_id uuid not null references public.profiles (id),
    purpose text not null,
    request_id bigint,
    provider_id uuid references public.profiles (id),
    text text not null,
    version text not null,
    accepted_at timestamptz not null default now(),
    revoked_at timestamptz,
    ip text,
    user_agent text
);
create index if not exists idx_consents_user on public.consents (user_id);
create index if not exists idx_consents_request on public.consents (request_id);

-- Row Level Security ligado em todas as tabelas, sem políticas: acesso direto fechado.
alter table public.profiles enable row level security;
alter table public.provider_areas enable row level security;
alter table public.service_requests enable row level security;
alter table public.request_photos enable row level security;
alter table public.request_recipients enable row level security;
alter table public.proposals enable row level security;
alter table public.request_events enable row level security;
alter table public.consents enable row level security;

revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

-- -----------------------------------------------------------------------------
-- Listas fechadas e textos de autorização
-- -----------------------------------------------------------------------------

create or replace function public._categories() returns text[]
language sql immutable as $$
    select array['Canalização', 'Eletricidade', 'Limpeza', 'Pintura', 'Jardinagem',
                 'Construção e remodelação', 'Transportes e mudanças', 'Outro']
$$;

create or replace function public._municipalities() returns text[]
language sql immutable as $$
    select array['Alcochete', 'Almada', 'Amadora', 'Barreiro', 'Cascais', 'Lisboa',
                 'Loures', 'Mafra', 'Moita', 'Montijo', 'Odivelas', 'Oeiras',
                 'Palmela', 'Seixal', 'Sesimbra', 'Setúbal', 'Sintra', 'Vila Franca de Xira']
$$;

create or replace function public._consent_version() returns text
language sql immutable as $$ select '1.0' $$;

create or replace function public._consent_text(p_key text) returns text
language sql immutable as $$
    select case p_key
        when 'cliente' then 'Autorizo que o meu telefone seja disponibilizado ao prestador selecionado para atender ao meu pedido.'
        when 'prestador' then 'Autorizo que o meu telefone seja disponibilizado ao cliente relacionado ao serviço que me for atribuído.'
        when 'pedido' then 'Autorizo que o meu telefone seja disponibilizado, para esta solicitação, apenas ao prestador cuja proposta eu aceitar.'
        when 'aceitacao' then 'Ao aceitar esta proposta, autorizo que o meu telefone seja disponibilizado a este prestador para combinarmos o serviço.'
    end
$$;

create or replace function public.catalog() returns json
language sql stable security definer set search_path = public, pg_temp as $$
    select json_build_object('categories', public._categories(), 'municipalities', public._municipalities())
$$;

create or replace function public.consent_texts() returns json
language sql stable security definer set search_path = public, pg_temp as $$
    select json_build_object('version', public._consent_version(), 'texts', json_build_object(
        'cliente', public._consent_text('cliente'), 'prestador', public._consent_text('prestador'),
        'pedido', public._consent_text('pedido'), 'aceitacao', public._consent_text('aceitacao')))
$$;

-- -----------------------------------------------------------------------------
-- Funções auxiliares (internas)
-- -----------------------------------------------------------------------------

-- Cabeçalho do pedido HTTP (o Supabase disponibiliza-os em request.headers).
create or replace function public._header(p_name text) returns text
language plpgsql stable as $$
begin
    return nullif(current_setting('request.headers', true), '')::json ->> p_name;
exception when others then
    return null;
end $$;

create or replace function public._client_ip() returns text
language sql stable as $$
    select left(coalesce(public._header('cf-connecting-ip'),
                         split_part(public._header('x-forwarded-for'), ',', 1)), 64)
$$;

-- Utilizador com sessão iniciada e conta ativa.
create or replace function public._me() returns public.profiles
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
    v_uid uuid := auth.uid();
    v_me public.profiles;
begin
    if v_uid is null then
        raise exception 'Sessão não iniciada.';
    end if;
    select * into v_me from public.profiles where id = v_uid;
    if not found then
        raise exception 'Conta não encontrada. Termine o cadastro ou entre de novo.';
    end if;
    if v_me.status <> 'active' then
        raise exception 'Esta conta está bloqueada.';
    end if;
    return v_me;
end $$;

-- Valor em euros ("120", "120,5", "120.50") -> cêntimos.
create or replace function public._parse_amount(p_value text) returns integer
language plpgsql immutable as $$
declare
    v_text text := replace(replace(coalesce(p_value, ''), ' ', ''), '€', '');
    v_euros text;
    v_cents text;
    v_total bigint;
begin
    if v_text !~ '^\d{1,6}([.,]\d{1,2})?$' then
        raise exception 'Indique um valor válido em euros (por exemplo 120 ou 120,50).';
    end if;
    v_text := replace(v_text, ',', '.');
    v_euros := split_part(v_text, '.', 1);
    v_cents := left(split_part(v_text, '.', 2) || '00', 2);
    v_total := v_euros::bigint * 100 + v_cents::bigint;
    if v_total <= 0 then
        raise exception 'O valor tem de ser maior que zero.';
    end if;
    if v_total > 10000000 then
        raise exception 'O valor é demasiado alto.';
    end if;
    return v_total;
end $$;

create or replace function public._provider_matches(p_provider uuid, p_category text, p_municipality text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
    select exists (
        select 1 from public.profiles p
        join public.provider_areas a on a.user_id = p.id
        where p.id = p_provider and p.account_type = 'prestador' and p.status = 'active'
          and p.category = p_category and a.municipality = p_municipality)
$$;

create or replace function public._latest_proposal(p_request bigint, p_provider uuid) returns public.proposals
language sql stable security definer set search_path = public, pg_temp as $$
    select * from public.proposals where request_id = p_request and provider_id = p_provider
    order by id desc limit 1
$$;

-- Papel de um utilizador perante um pedido: owner, provider, admin ou null.
create or replace function public._role_for(p_me public.profiles, p_req public.service_requests) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
    if p_me.account_type = 'admin' then return 'admin'; end if;
    if p_req.client_id = p_me.id then return 'owner'; end if;
    if p_me.account_type = 'prestador' then
        if exists (select 1 from public.proposals where request_id = p_req.id and provider_id = p_me.id) then
            return 'provider';
        end if;
        if p_req.status = 'aberta' and public._provider_matches(p_me.id, p_req.category, p_req.municipality) then
            return 'provider';
        end if;
    end if;
    return null;
end $$;

create or replace function public._load_request(p_me public.profiles, p_id bigint) returns public.service_requests
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_req public.service_requests;
begin
    select * into v_req from public.service_requests where id = p_id;
    -- A mesma mensagem quando não existe e quando não tem acesso: não revela se existe.
    if not found or public._role_for(p_me, v_req) is null then
        raise exception 'Solicitação não encontrada.';
    end if;
    return v_req;
end $$;

create or replace function public._add_event(p_request bigint, p_type text, p_actor uuid,
                                             p_proposal bigint default null, p_details jsonb default null) returns void
language sql security definer set search_path = public, pg_temp as $$
    insert into public.request_events (request_id, proposal_id, actor_id, event_type, details)
    values (p_request, p_proposal, p_actor, p_type, p_details)
$$;

create or replace function public._has_consent(p_user uuid, p_purpose text, p_request bigint, p_provider uuid default null) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
    select exists (select 1 from public.consents
        where user_id = p_user and purpose = p_purpose and request_id = p_request and revoked_at is null
          and (p_provider is null or provider_id = p_provider))
$$;

create or replace function public._client_phone_allowed(p_req public.service_requests, p_provider uuid) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_accepted public.proposals;
begin
    if p_req.status not in ('fechada', 'concluida') or p_req.accepted_proposal_id is null then
        return false;
    end if;
    select * into v_accepted from public.proposals where id = p_req.accepted_proposal_id;
    if not found or v_accepted.provider_id <> p_provider then
        return false;
    end if;
    return public._has_consent(p_req.client_id, 'phone_sharing_request', p_req.id)
       and public._has_consent(p_req.client_id, 'phone_sharing_provider', p_req.id, p_provider);
end $$;

create or replace function public._commission(p_cents integer) returns integer
language sql immutable as $$ select case when p_cents is null then null else round(p_cents * 15 / 100.0)::integer end $$;

create or replace function public._cover(p_request bigint) returns text
language sql stable security definer set search_path = public, pg_temp as $$
    select object_path from public.request_photos where request_id = p_request order by id limit 1
$$;

-- -----------------------------------------------------------------------------
-- Cadastro: o perfil é criado automaticamente quando a conta é criada no Auth.
-- Os dados vêm em "data" no signUp do site (raw_user_meta_data).
-- Contas criadas no painel do Supabase sem esses dados (ex.: administração)
-- não recebem perfil automático.
-- -----------------------------------------------------------------------------

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
    v_type text := btrim(coalesce(m ->> 'account_type', ''));
    v_name text := btrim(coalesce(m ->> 'name', ''));
    v_phone text := btrim(coalesce(m ->> 'phone', ''));
    v_locality text := btrim(coalesce(m ->> 'locality', ''));
    v_company text := nullif(btrim(coalesce(m ->> 'company', '')), '');
    v_category text := nullif(btrim(coalesce(m ->> 'category', '')), '');
    v_description text := nullif(btrim(coalesce(m ->> 'description', '')), '');
    v_area text;
    v_areas text[] := '{}';
begin
    if v_type = '' then
        return new;  -- conta criada à mão no painel: o perfil é criado depois
    end if;
    if v_type not in ('cliente', 'prestador') then raise exception 'Tipo de cadastro inválido.'; end if;
    if length(v_name) < 2 or length(v_name) > 120 then raise exception 'Introduza o seu nome.'; end if;
    if length(v_phone) < 6 or length(v_phone) > 40 then raise exception 'Introduza um telefone válido.'; end if;
    if v_locality = '' or length(v_locality) > 120 then raise exception 'Introduza a sua localidade.'; end if;
    if coalesce(m ->> 'consent', 'false') <> 'true' then
        raise exception 'A autorização é obrigatória para este cadastro.';
    end if;

    if v_type = 'prestador' then
        if v_category is null then raise exception 'Selecione a categoria do serviço.'; end if;
        if not (v_category = any (public._categories())) then raise exception 'Categoria inválida.'; end if;
        -- coalesce: sem o campo, jsonb_typeof devolve NULL e a condição seria ignorada.
        if coalesce(jsonb_typeof(m -> 'areas'), '') <> 'array' or jsonb_array_length(m -> 'areas') = 0 then
            raise exception 'Selecione pelo menos um concelho onde trabalha.';
        end if;
        for v_area in select jsonb_array_elements_text(m -> 'areas') loop
            if not (v_area = any (public._municipalities())) then raise exception 'Concelho inválido.'; end if;
            if not (v_area = any (v_areas)) then v_areas := v_areas || v_area; end if;
        end loop;
    else
        v_company := null; v_category := null; v_description := null;
    end if;
    if length(coalesce(v_company, '')) > 150 or length(coalesce(v_description, '')) > 1500 then
        raise exception 'Algum dos campos é demasiado longo.';
    end if;

    insert into public.profiles (id, account_type, name, email, phone, locality, company, category, description)
    values (new.id, v_type, v_name, lower(new.email), v_phone, v_locality, v_company, v_category, v_description);

    insert into public.provider_areas (user_id, municipality) select new.id, unnest(v_areas);

    insert into public.consents (user_id, purpose, text, version, ip, user_agent)
    values (new.id, 'phone_sharing_registration', public._consent_text(v_type), public._consent_version(),
            public._client_ip(), left(public._header('user-agent'), 300));
    return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
    for each row execute function public.handle_new_user();

-- -----------------------------------------------------------------------------
-- Conta
-- -----------------------------------------------------------------------------

create or replace function public.me() returns json
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_me public.profiles := public._me();
begin
    return json_build_object(
        'id', v_me.id, 'account_type', v_me.account_type, 'name', v_me.name, 'email', v_me.email,
        'phone', v_me.phone, 'locality', v_me.locality, 'company', v_me.company,
        'category', v_me.category, 'description', v_me.description, 'created_at', v_me.created_at,
        'areas', case when v_me.account_type = 'prestador' then
            coalesce((select json_agg(municipality order by municipality) from public.provider_areas where user_id = v_me.id), '[]'::json)
        end);
end $$;

create or replace function public.set_my_areas(p_areas text[]) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_area text;
    v_clean text[] := '{}';
begin
    if v_me.account_type <> 'prestador' then raise exception 'Não tem permissão para esta ação.'; end if;
    if p_areas is null or cardinality(p_areas) = 0 then raise exception 'Selecione pelo menos um concelho onde trabalha.'; end if;
    foreach v_area in array p_areas loop
        if not (v_area = any (public._municipalities())) then raise exception 'Concelho inválido.'; end if;
        if not (v_area = any (v_clean)) then v_clean := v_clean || v_area; end if;
    end loop;
    delete from public.provider_areas where user_id = v_me.id;
    insert into public.provider_areas (user_id, municipality) select v_me.id, unnest(v_clean);
    return json_build_object('areas', v_clean);
end $$;

-- -----------------------------------------------------------------------------
-- Cliente: criar e acompanhar pedidos
-- -----------------------------------------------------------------------------

create or replace function public.create_request(p_category text, p_description text, p_municipality text,
                                                 p_area_detail text default null, p_consent boolean default false,
                                                 p_photos text[] default '{}') returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_category text := btrim(coalesce(p_category, ''));
    v_description text := btrim(coalesce(p_description, ''));
    v_municipality text := btrim(coalesce(p_municipality, ''));
    v_area text := nullif(btrim(coalesce(p_area_detail, '')), '');
    v_photo text;
    v_id bigint;
    v_providers uuid[];
begin
    if v_me.account_type <> 'cliente' then raise exception 'Não tem permissão para esta ação.'; end if;
    if (select count(*) from public.service_requests
        where client_id = v_me.id and created_at > now() - interval '1 hour') >= 15 then
        raise exception 'Demasiados pedidos seguidos. Aguarde um pouco e tente novamente.';
    end if;
    if not (v_category = any (public._categories())) then raise exception 'Selecione o tipo de serviço.'; end if;
    if length(v_description) < 10 then raise exception 'Descreva o que precisa (pelo menos 10 caracteres).'; end if;
    if length(v_description) > 2000 then raise exception 'A descrição é demasiado longa (máximo 2000 caracteres).'; end if;
    if not (v_municipality = any (public._municipalities())) then
        raise exception 'Selecione o concelho onde será feito o serviço.';
    end if;
    if length(coalesce(v_area, '')) > 120 then raise exception 'A zona ou freguesia é demasiado longa.'; end if;
    if p_consent is not true then
        raise exception 'A autorização de partilha do telefone é obrigatória para criar a solicitação.';
    end if;
    if cardinality(coalesce(p_photos, '{}')) > 3 then raise exception 'Pode enviar no máximo 3 fotografias.'; end if;

    -- Cada fotografia tem de ter sido enviada por este cliente, para a sua pasta,
    -- e ainda não pode estar ligada a outro pedido.
    foreach v_photo in array coalesce(p_photos, '{}') loop
        if v_photo !~ ('^' || v_me.id::text || '/[A-Za-z0-9._-]{1,100}$')
           or not exists (select 1 from storage.objects where bucket_id = 'request-photos' and name = v_photo)
           or exists (select 1 from public.request_photos where object_path = v_photo) then
            raise exception 'Fotografia inválida. Envie as fotografias de novo.';
        end if;
    end loop;

    insert into public.service_requests (client_id, category, description, municipality, area_detail)
    values (v_me.id, v_category, v_description, v_municipality, v_area)
    returning id into v_id;

    insert into public.request_photos (request_id, object_path)
    select v_id, unnest(coalesce(p_photos, '{}'));

    insert into public.consents (user_id, purpose, request_id, text, version, ip, user_agent)
    values (v_me.id, 'phone_sharing_request', v_id, public._consent_text('pedido'), public._consent_version(),
            public._client_ip(), left(public._header('user-agent'), 300));

    perform public._add_event(v_id, 'solicitacao_criada', v_me.id);

    select coalesce(array_agg(p.id), '{}') into v_providers
    from public.profiles p join public.provider_areas a on a.user_id = p.id
    where p.account_type = 'prestador' and p.status = 'active' and p.category = v_category
      and a.municipality = v_municipality and p.id <> v_me.id;

    insert into public.request_recipients (request_id, provider_id) select v_id, unnest(v_providers);
    perform public._add_event(v_id, 'solicitacao_encaminhada', null, null,
                              jsonb_build_object('prestadores', cardinality(v_providers)));

    return json_build_object('id', v_id, 'forwarded_to', cardinality(v_providers));
end $$;

create or replace function public.list_my_requests() returns json
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_me public.profiles := public._me();
begin
    if v_me.account_type <> 'cliente' then raise exception 'Não tem permissão para esta ação.'; end if;
    return coalesce((
        select json_agg(json_build_object(
            'id', r.id, 'category', r.category, 'description', r.description, 'municipality', r.municipality,
            'area_detail', r.area_detail, 'status', r.status, 'created_at', r.created_at, 'updated_at', r.updated_at,
            'cover_photo', public._cover(r.id),
            'pending_proposals', (select count(*) from public.proposals p where p.request_id = r.id and p.status = 'apresentada'),
            'total_proposals', (select count(*) from public.proposals p where p.request_id = r.id)
        ) order by r.id desc)
        from public.service_requests r where r.client_id = v_me.id), '[]'::json);
end $$;

create or replace function public.cancel_request(p_request_id bigint) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_req public.service_requests := public._load_request(v_me, p_request_id);
begin
    if v_req.client_id <> v_me.id then raise exception 'Não tem permissão para esta ação.'; end if;
    if v_req.status <> 'aberta' then raise exception 'Só é possível cancelar uma solicitação que ainda está aberta.'; end if;
    update public.service_requests set status = 'cancelada', updated_at = now() where id = v_req.id;
    update public.proposals set status = 'cancelada', decided_at = now()
        where request_id = v_req.id and status in ('apresentada', 'nova_solicitada');
    update public.consents set revoked_at = now() where request_id = v_req.id and revoked_at is null;
    perform public._add_event(v_req.id, 'solicitacao_cancelada', v_me.id);
    return json_build_object('success', true);
end $$;

-- -----------------------------------------------------------------------------
-- Cliente: decidir propostas
-- -----------------------------------------------------------------------------

create or replace function public._proposal_for_owner(p_me public.profiles, p_proposal_id bigint) returns public.proposals
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
    v_p public.proposals;
    v_req public.service_requests;
begin
    select * into v_p from public.proposals where id = p_proposal_id;
    if not found then raise exception 'Proposta não encontrada.'; end if;
    select * into v_req from public.service_requests where id = v_p.request_id;
    if not found or v_req.client_id <> p_me.id then raise exception 'Proposta não encontrada.'; end if;
    if v_req.status <> 'aberta' then raise exception 'Esta solicitação já não está aberta.'; end if;
    if v_p.status <> 'apresentada' then raise exception 'Esta proposta já teve resposta.'; end if;
    return v_p;
end $$;

create or replace function public.accept_proposal(p_proposal_id bigint, p_consent boolean default false) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_p public.proposals;
    v_req public.service_requests;
begin
    if v_me.account_type <> 'cliente' then raise exception 'Não tem permissão para esta ação.'; end if;
    if p_consent is not true then
        raise exception 'Para aceitar, confirme a autorização de partilha do telefone com este prestador.';
    end if;
    v_p := public._proposal_for_owner(v_me, p_proposal_id);
    select * into v_req from public.service_requests where id = v_p.request_id;
    if not public._has_consent(v_me.id, 'phone_sharing_request', v_req.id) then
        raise exception 'A autorização desta solicitação foi revogada.';
    end if;

    update public.proposals set status = 'aceita', decided_at = now() where id = v_p.id;
    -- As outras pendentes deixam de estar selecionadas; uma proposta que o
    -- prestador já substituiu por outra mais recente mantém o seu estado.
    update public.proposals o set status = 'nao_selecionada', decided_at = now()
        where o.request_id = v_req.id and o.id <> v_p.id and o.status in ('apresentada', 'nova_solicitada')
          and not exists (select 1 from public.proposals newer
                          where newer.request_id = o.request_id and newer.provider_id = o.provider_id and newer.id > o.id);
    update public.service_requests set status = 'fechada', accepted_proposal_id = v_p.id, updated_at = now()
        where id = v_req.id;

    insert into public.consents (user_id, purpose, request_id, provider_id, text, version, ip, user_agent)
    values (v_me.id, 'phone_sharing_provider', v_req.id, v_p.provider_id, public._consent_text('aceitacao'),
            public._consent_version(), public._client_ip(), left(public._header('user-agent'), 300));

    perform public._add_event(v_req.id, 'proposta_aceita', v_me.id, v_p.id);
    perform public._add_event(v_req.id, 'negocio_fechado', v_me.id, v_p.id);
    perform public._add_event(v_req.id, 'contacto_partilhado', v_me.id, v_p.id);
    return json_build_object('success', true, 'request_id', v_req.id);
end $$;

create or replace function public.reject_proposal(p_proposal_id bigint) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_p public.proposals;
    v_req public.service_requests;
begin
    if v_me.account_type <> 'cliente' then raise exception 'Não tem permissão para esta ação.'; end if;
    v_p := public._proposal_for_owner(v_me, p_proposal_id);
    select * into v_req from public.service_requests where id = v_p.request_id;
    update public.proposals set status = 'recusada', decided_at = now() where id = v_p.id;
    perform public._add_event(v_req.id, 'proposta_recusada', v_me.id, v_p.id);
    return json_build_object('success', true, 'request_id', v_req.id);
end $$;

create or replace function public.ask_new_proposal(p_proposal_id bigint, p_note text default null) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_p public.proposals;
    v_req public.service_requests;
    v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
    if v_me.account_type <> 'cliente' then raise exception 'Não tem permissão para esta ação.'; end if;
    if length(coalesce(v_note, '')) > 500 then raise exception 'A mensagem é demasiado longa (máximo 500 caracteres).'; end if;
    v_p := public._proposal_for_owner(v_me, p_proposal_id);
    select * into v_req from public.service_requests where id = v_p.request_id;
    update public.proposals set status = 'nova_solicitada', decided_at = now(), client_note = coalesce(v_note, client_note)
        where id = v_p.id;
    perform public._add_event(v_req.id, 'nova_proposta_solicitada', v_me.id, v_p.id,
                              case when v_note is not null then jsonb_build_object('mensagem', v_note) end);
    return json_build_object('success', true, 'request_id', v_req.id);
end $$;

-- -----------------------------------------------------------------------------
-- Prestador: cartões, propostas e serviço realizado
-- -----------------------------------------------------------------------------

create or replace function public.provider_board() returns json
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_me public.profiles := public._me();
begin
    if v_me.account_type <> 'prestador' then raise exception 'Não tem permissão para esta ação.'; end if;
    return json_build_object(
        'category', v_me.category,
        'areas', coalesce((select json_agg(municipality order by municipality) from public.provider_areas where user_id = v_me.id), '[]'::json),
        'opportunities', coalesce((
            select json_agg(json_build_object(
                'id', r.id, 'category', r.category, 'description', r.description, 'municipality', r.municipality,
                'area_detail', r.area_detail, 'status', r.status, 'created_at', r.created_at,
                'cover_photo', public._cover(r.id), 'my_status', (public._latest_proposal(r.id, v_me.id)).status
            ) order by r.id desc)
            from public.service_requests r
            join public.provider_areas a on a.user_id = v_me.id and a.municipality = r.municipality
            where r.status = 'aberta' and r.category = v_me.category and r.client_id <> v_me.id
              and coalesce((public._latest_proposal(r.id, v_me.id)).status, 'nova_solicitada') = 'nova_solicitada'
        ), '[]'::json),
        'my_work', coalesce((
            select json_agg(json_build_object(
                'id', r.id, 'category', r.category, 'description', r.description, 'municipality', r.municipality,
                'area_detail', r.area_detail, 'status', r.status, 'created_at', r.created_at,
                'cover_photo', public._cover(r.id),
                'my_status', (public._latest_proposal(r.id, v_me.id)).status,
                'my_amount_cents', (public._latest_proposal(r.id, v_me.id)).amount_cents
            ) order by r.updated_at desc, r.id desc)
            from public.service_requests r
            where exists (select 1 from public.proposals p where p.request_id = r.id and p.provider_id = v_me.id)
        ), '[]'::json));
end $$;

create or replace function public.submit_proposal(p_request_id bigint, p_amount text, p_description text) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_req public.service_requests;
    v_latest public.proposals;
    v_cents integer;
    v_description text := btrim(coalesce(p_description, ''));
    v_id bigint;
begin
    if v_me.account_type <> 'prestador' then raise exception 'Não tem permissão para esta ação.'; end if;
    v_cents := public._parse_amount(p_amount);
    if length(v_description) < 10 then raise exception 'Explique o que inclui a proposta (pelo menos 10 caracteres).'; end if;
    if length(v_description) > 1500 then raise exception 'A descrição da proposta é demasiado longa (máximo 1500 caracteres).'; end if;
    if (select count(*) from public.proposals where provider_id = v_me.id and created_at > now() - interval '1 hour') >= 40 then
        raise exception 'Demasiados pedidos seguidos. Aguarde um pouco e tente novamente.';
    end if;

    v_req := public._load_request(v_me, p_request_id);
    if v_req.status <> 'aberta' then raise exception 'Esta solicitação já não está a receber propostas.'; end if;
    if not public._provider_matches(v_me.id, v_req.category, v_req.municipality) then
        raise exception 'Esta solicitação não corresponde à sua categoria ou aos seus concelhos.';
    end if;
    v_latest := public._latest_proposal(v_req.id, v_me.id);
    if v_latest.id is not null then
        if v_latest.status = 'apresentada' then raise exception 'Já tem uma proposta à espera de resposta do cliente.'; end if;
        if v_latest.status <> 'nova_solicitada' then raise exception 'Não é possível apresentar outra proposta para esta solicitação.'; end if;
    end if;

    insert into public.proposals (request_id, provider_id, amount_cents, description)
    values (v_req.id, v_me.id, v_cents, v_description) returning id into v_id;
    insert into public.request_recipients (request_id, provider_id, viewed_at) values (v_req.id, v_me.id, now())
        on conflict (request_id, provider_id) do update set viewed_at = coalesce(request_recipients.viewed_at, now());
    perform public._add_event(v_req.id, 'proposta_apresentada', v_me.id, v_id, jsonb_build_object('valor_cents', v_cents));
    return json_build_object('id', v_id);
end $$;

create or replace function public.complete_request(p_request_id bigint, p_final_amount text) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_req public.service_requests;
    v_accepted public.proposals;
    v_cents integer;
begin
    if v_me.account_type <> 'prestador' then raise exception 'Não tem permissão para esta ação.'; end if;
    v_cents := public._parse_amount(p_final_amount);
    v_req := public._load_request(v_me, p_request_id);
    select * into v_accepted from public.proposals where id = v_req.accepted_proposal_id;
    if not found or v_accepted.provider_id <> v_me.id then
        raise exception 'Só o prestador com a proposta aceite pode registar o serviço.';
    end if;
    if v_req.status <> 'fechada' then raise exception 'O serviço já foi registado ou a solicitação não está fechada.'; end if;
    update public.service_requests
        set status = 'concluida', final_amount_cents = v_cents, completed_at = now(), updated_at = now()
        where id = v_req.id;
    perform public._add_event(v_req.id, 'servico_realizado', v_me.id, v_accepted.id,
        jsonb_build_object('valor_final_cents', v_cents, 'comissao_estimada_cents', public._commission(v_cents)));
    return json_build_object('success', true);
end $$;

-- -----------------------------------------------------------------------------
-- Ver um pedido (o conteúdo depende de quem pede)
-- -----------------------------------------------------------------------------

create or replace function public.get_request(p_request_id bigint) returns json
language plpgsql security definer set search_path = public, pg_temp as $$
declare
    v_me public.profiles := public._me();
    v_req public.service_requests := public._load_request(v_me, p_request_id);
    v_role text := public._role_for(v_me, v_req);
    v_accepted public.proposals;
    v_client public.profiles;
    v_proposals json;
    v_events json;
    v_mine bigint[];
    v_latest public.proposals;
    v_selected boolean := false;
    v_inserted integer;
    v_view jsonb;
begin
    select * into v_accepted from public.proposals where id = v_req.accepted_proposal_id;
    select * into v_client from public.profiles where id = v_req.client_id;

    if v_role = 'provider' then
        -- Regista que o prestador abriu o cartão (e o encaminhamento, se for a primeira vez).
        insert into public.request_recipients (request_id, provider_id, viewed_at) values (v_req.id, v_me.id, now())
            on conflict (request_id, provider_id) do nothing;
        get diagnostics v_inserted = row_count;
        if v_inserted = 0 then
            update public.request_recipients set viewed_at = now()
                where request_id = v_req.id and provider_id = v_me.id and viewed_at is null;
        elsif v_req.status = 'aberta' then
            perform public._add_event(v_req.id, 'solicitacao_encaminhada', null, null, jsonb_build_object('prestadores', 1));
        end if;
    end if;

    v_proposals := coalesce((
        select json_agg(json_build_object(
            'id', p.id, 'provider_id', p.provider_id, 'provider_name', u.name, 'provider_company', u.company,
            'amount_cents', p.amount_cents, 'description', p.description, 'status', p.status,
            'client_note', p.client_note, 'created_at', p.created_at, 'decided_at', p.decided_at,
            'provider_phone', case when v_role in ('owner', 'admin') and v_accepted.id = p.id then u.phone end
        ) order by p.id)
        from public.proposals p join public.profiles u on u.id = p.provider_id
        where p.request_id = v_req.id and (v_role in ('owner', 'admin') or p.provider_id = v_me.id)), '[]'::json);

    select coalesce(array_agg(id), '{}') into v_mine from public.proposals where request_id = v_req.id and provider_id = v_me.id;

    v_events := coalesce((
        select json_agg(json_build_object('type', e.event_type, 'created_at', e.created_at, 'details', e.details) order by e.id)
        from public.request_events e
        where e.request_id = v_req.id
          and (v_role in ('owner', 'admin')
               or (e.event_type <> 'solicitacao_encaminhada' and (e.proposal_id is null or e.proposal_id = any (v_mine))))), '[]'::json);

    v_view := jsonb_build_object(
        'role', v_role,
        'request', jsonb_build_object(
            'id', v_req.id, 'category', v_req.category, 'description', v_req.description,
            'municipality', v_req.municipality, 'area_detail', v_req.area_detail, 'status', v_req.status,
            'created_at', v_req.created_at, 'final_amount_cents', v_req.final_amount_cents,
            'completed_at', v_req.completed_at, 'commission_rate_percent', 15,
            'commission_estimate_cents', public._commission(v_req.final_amount_cents)),
        'photos', coalesce((select jsonb_agg(object_path order by id) from public.request_photos where request_id = v_req.id), '[]'::jsonb),
        'proposals', v_proposals::jsonb,
        'events', v_events::jsonb);

    if v_role in ('owner', 'admin') then
        v_view := v_view || jsonb_build_object('recipients',
            (select count(*) from public.request_recipients where request_id = v_req.id));
    end if;

    if v_role = 'admin' then
        v_view := v_view || jsonb_build_object('client', jsonb_build_object(
            'name', v_client.name, 'email', v_client.email, 'phone', v_client.phone));
    elsif v_role = 'provider' then
        v_latest := public._latest_proposal(v_req.id, v_me.id);
        v_selected := v_accepted.id is not null and v_accepted.provider_id = v_me.id;
        v_view := v_view || jsonb_build_object(
            'can_propose', v_req.status = 'aberta' and (v_latest.id is null or v_latest.status = 'nova_solicitada'),
            'is_selected', v_selected,
            'client', case when v_selected and public._client_phone_allowed(v_req, v_me.id)
                then jsonb_build_object('name', v_client.name, 'phone', v_client.phone)
                -- Antes da aceitação, o prestador só vê o primeiro nome do cliente.
                else jsonb_build_object('name', split_part(v_client.name, ' ', 1), 'phone', null) end);
    else
        v_view := v_view || jsonb_build_object('client', null);
    end if;
    return v_view::json;
end $$;

-- -----------------------------------------------------------------------------
-- Fotografias (Supabase Storage): bucket privado "request-photos"
-- Cada cliente envia para a sua pasta: <id do utilizador>/<nome>.
-- -----------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('request-photos', 'request-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.can_view_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
    v_uid uuid := auth.uid();
    v_me public.profiles;
    v_req public.service_requests;
begin
    if v_uid is null then return false; end if;
    -- Quem enviou a fotografia vê-a sempre.
    if split_part(p_name, '/', 1) = v_uid::text then return true; end if;
    select * into v_me from public.profiles where id = v_uid and status = 'active';
    if not found then return false; end if;
    select r.* into v_req from public.request_photos ph join public.service_requests r on r.id = ph.request_id
        where ph.object_path = p_name;
    if not found then return false; end if;
    return public._role_for(v_me, v_req) is not null;
end $$;

create or replace function public.can_upload_photo(p_name text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
    select auth.uid() is not null
       and split_part(p_name, '/', 1) = auth.uid()::text
       and exists (select 1 from public.profiles where id = auth.uid() and account_type = 'cliente' and status = 'active')
       and (select count(*) from storage.objects
            where bucket_id = 'request-photos' and split_part(name, '/', 1) = auth.uid()::text
              and created_at > now() - interval '1 hour') < 45
$$;

drop policy if exists "vp_photos_insert" on storage.objects;
create policy "vp_photos_insert" on storage.objects for insert to authenticated
    with check (bucket_id = 'request-photos' and public.can_upload_photo(name));

drop policy if exists "vp_photos_select" on storage.objects;
create policy "vp_photos_select" on storage.objects for select to authenticated
    using (bucket_id = 'request-photos' and public.can_view_photo(name));

-- O cliente pode apagar fotografias suas que ainda não estão num pedido
-- (por exemplo, se o envio do pedido falhou).
drop policy if exists "vp_photos_delete" on storage.objects;
create policy "vp_photos_delete" on storage.objects for delete to authenticated
    using (bucket_id = 'request-photos' and split_part(name, '/', 1) = auth.uid()::text
           and not exists (select 1 from public.request_photos where object_path = name));

-- -----------------------------------------------------------------------------
-- Permissões das funções: o Supabase deixa tudo executável por omissão.
-- Fechamos tudo e abrimos só as funções públicas do site.
-- -----------------------------------------------------------------------------

revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function public.catalog() to anon, authenticated;
grant execute on function public.consent_texts() to anon, authenticated;

grant execute on function public.me() to authenticated;
grant execute on function public.set_my_areas(text[]) to authenticated;
grant execute on function public.create_request(text, text, text, text, boolean, text[]) to authenticated;
grant execute on function public.list_my_requests() to authenticated;
grant execute on function public.cancel_request(bigint) to authenticated;
grant execute on function public.accept_proposal(bigint, boolean) to authenticated;
grant execute on function public.reject_proposal(bigint) to authenticated;
grant execute on function public.ask_new_proposal(bigint, text) to authenticated;
grant execute on function public.provider_board() to authenticated;
grant execute on function public.submit_proposal(bigint, text, text) to authenticated;
grant execute on function public.complete_request(bigint, text) to authenticated;
grant execute on function public.get_request(bigint) to authenticated;
grant execute on function public.can_view_photo(text) to authenticated;
grant execute on function public.can_upload_photo(text) to authenticated;
