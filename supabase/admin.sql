-- VOCÊ PRECISA — tornar uma conta administradora.
--
-- 1. No Supabase: Authentication → Users → Add user → Create new user
--    (o seu e-mail e uma senha forte; marque "Auto Confirm User").
-- 2. Troque o e-mail abaixo, se for outro, e execute este ficheiro no SQL Editor.
--
-- A conta de administração vê todos os pedidos no site (pedido.html?id=N).
-- Para bloquear uma conta:  update public.profiles set status = 'blocked' where email = '...';

insert into public.profiles (id, account_type, name, email)
select id, 'admin', 'Pedro Henrique Guida', email
from auth.users
where email = 'pedrohenriqueguida@hotmail.com'
on conflict (id) do update set account_type = 'admin', status = 'active';

select id, account_type, name, email, status
from public.profiles
where email = 'pedrohenriqueguida@hotmail.com';
