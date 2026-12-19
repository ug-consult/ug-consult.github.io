-- Тумблеры «Проекты сайта» в меню «Для владельца»: «Кабинеты студентов» и «Кабинеты коллег».
-- Выполните целиком в Supabase: SQL Editor → New query → вставить → Run. Повторный запуск безопасен.
-- Данные не удаляет и не меняет.
--
-- Что делает. Когда тумблер выключен (site_flags: k = 'stud_on', v = false), функции для студентов
-- перестают отдавать данные — даже если кто-то обратится к базе в обход сайта:
--   кабинет студента, скидка и реферальная программа, приглашения, отметка «студент зашёл».
-- Вместо данных функции отвечают {"stop": true}, и страница студента показывает «Проект на стопе».
-- Включили тумблер снова — всё работает как раньше.
--
-- «Кабинеты коллег» выключен (site_flags: k = 'col_on', v = false): коллеги не видят и не меняют
-- свои данные (студенты, папки, настройки, приглашения), а студенты коллег видят «Проект на стопе».
-- Ваши собственные данные и ваши студенты работают как обычно.
--
-- Как устроено. Прежние функции переименовываются в *_core и закрываются для гостей,
-- а под старыми именами появляются «обёртки», которые сначала проверяют тумблер.

-- 1. Включены ли кабинеты студентов (нет записи — включены)
create or replace function public.stud_on() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select v <> 'false'::jsonb from public.site_flags where k = 'stud_on'), true)
$$;
revoke execute on function public.stud_on() from anon, authenticated, public;

-- 1б. Включены ли кабинеты коллег (нет записи — включены). Нужна правилам таблиц, поэтому — вошедшим
create or replace function public.col_on() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select v <> 'false'::jsonb from public.site_flags where k = 'col_on'), true)
$$;
revoke execute on function public.col_on() from anon, public;
grant execute on function public.col_on() to authenticated;

-- 1в. Можно ли открыть кабинет по этому коду: кабинеты студентов включены и это ваш студент
--     или кабинеты коллег тоже включены
create or replace function public.stud_ok(p_code text) returns boolean
language sql stable security definer set search_path = public, auth as $$
  select public.stud_on() and (public.col_on() or exists (
    select 1 from public.students s join auth.users u on u.id = s.user_id
    where s.scode = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))
      and lower(u.email) = 'petrova.y104@yandex.ru'))
$$;
revoke execute on function public.stud_ok(text) from anon, authenticated, public;

-- 2. Прежние функции → *_core (только один раз)
do $$ begin
  if to_regprocedure('public.student_card_core(text)') is null then
    alter function public.student_card(text) rename to student_card_core; end if;
  if to_regprocedure('public.student_ref_core(text)') is null then
    alter function public.student_ref(text) rename to student_ref_core; end if;
  if to_regprocedure('public.ref_invite_core(text,text)') is null then
    alter function public.ref_invite(text, text) rename to ref_invite_core; end if;
  if to_regprocedure('public.ref_answer_core(text,bigint,boolean)') is null then
    alter function public.ref_answer(text, bigint, boolean) rename to ref_answer_core; end if;
  if to_regprocedure('public.student_seen_core(text)') is null then
    alter function public.student_seen(text) rename to student_seen_core; end if;
end $$;

revoke execute on function public.student_card_core(text) from anon, authenticated, public;
revoke execute on function public.student_ref_core(text) from anon, authenticated, public;
revoke execute on function public.ref_invite_core(text, text) from anon, authenticated, public;
revoke execute on function public.ref_answer_core(text, bigint, boolean) from anon, authenticated, public;
revoke execute on function public.student_seen_core(text) from anon, authenticated, public;

-- 3. Обёртки под прежними именами — их и вызывает страница студента
create or replace function public.student_card(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when public.stud_ok(p_code) then public.student_card_core(p_code) else jsonb_build_object('stop', true) end
$$;

create or replace function public.student_ref(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when public.stud_ok(p_code) then public.student_ref_core(p_code) else jsonb_build_object('stop', true) end
$$;

create or replace function public.ref_invite(p_code text, p_friend text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.stud_ok(p_code) then return jsonb_build_object('stop', true); end if;
  return public.ref_invite_core(p_code, p_friend);
end $$;

create or replace function public.ref_answer(p_code text, p_id bigint, p_ok boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.stud_ok(p_code) then return jsonb_build_object('stop', true); end if;
  return public.ref_answer_core(p_code, p_id, p_ok);
end $$;

create or replace function public.student_seen(p_code text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.stud_ok(p_code) then perform public.student_seen_core(p_code); end if;
end $$;

grant execute on function public.student_card(text) to anon, authenticated;
grant execute on function public.student_ref(text) to anon, authenticated;
grant execute on function public.ref_invite(text, text) to anon, authenticated;
grant execute on function public.ref_answer(text, bigint, boolean) to anon, authenticated;
grant execute on function public.student_seen(text) to anon, authenticated;

-- 4. Кабинеты коллег: выключены — коллеги не читают и не меняют свои данные (владелец — всегда)
create or replace function public.has_access() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (public.col_on() and exists (
    select 1 from public.access a where a.user_id = auth.uid() and a.until >= current_date))
$$;

do $$
declare t text;
begin
  foreach t in array array['students','folders','settings'] loop
    execute format('drop policy if exists "own read" on public.%I', t);
    execute format('create policy "own read" on public.%I for select to authenticated using (auth.uid() = user_id and (public.is_owner() or public.col_on()))', t);
  end loop;
end $$;

drop policy if exists refs_owner_read on public.refs;
create policy refs_owner_read on public.refs for select to authenticated using (owner = auth.uid() and (public.is_owner() or public.col_on()));
drop policy if exists refs_owner_upd on public.refs;
create policy refs_owner_upd on public.refs for update to authenticated using (owner = auth.uid() and (public.is_owner() or public.col_on())) with check (owner = auth.uid());
drop policy if exists refs_owner_del on public.refs;
create policy refs_owner_del on public.refs for delete to authenticated using (owner = auth.uid() and (public.is_owner() or public.col_on()));

notify pgrst, 'reload schema';

-- 5. Проверка: должно вернуть одну строку «включены = true» (пока тумблеры не выключали)
--    и пустой столбец «открыто гостю» — служебные *_core снаружи недоступны
select public.stud_on() as "кабинеты студентов включены", public.col_on() as "кабинеты коллег включены",
  (select string_agg(p.proname, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like '%\_core' and has_function_privilege('anon', p.oid, 'execute')) as "открыто гостю";
