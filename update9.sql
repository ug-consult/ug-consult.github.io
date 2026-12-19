-- Закрывает лишний доступ к служебным функциям базы.
-- Выполните целиком в Supabase: SQL Editor → New query → вставить → Run. Повторный запуск безопасен.
-- Ничего не удаляет и не меняет в данных: только убирает права, которые сайту не нужны.
--
-- Почему это нужно. Supabase сам разрешает всем (в том числе гостям без входа) вызывать
-- новые функции в схеме public. Строка «revoke ... from public» этого права не снимает.
-- Функции ниже вызываются только изнутри других функций базы, поэтому снаружи их можно закрыть.

-- Помощники реферальной программы: по ним гость мог проверить чужой код и узнать «Имя Ф.» студента
revoke execute on function public.ref_on(uuid) from anon, authenticated, public;
revoke execute on function public.ref_short(uuid, text) from anon, authenticated, public;
revoke execute on function public.ref_paid(uuid, text) from anon, authenticated, public;
revoke execute on function public.ref_code(uuid, text) from anon, authenticated, public;

-- Проверки доступа нужны только вошедшим (правила таблиц и меню владельца), гостям — нет
revoke execute on function public.is_owner() from anon, public;
revoke execute on function public.has_access() from anon, public;

-- Управление коллегами — только вошедшим (внутри функций всё равно проверяется, что это владелец)
revoke execute on function public.colleagues() from anon, public;
revoke execute on function public.extend_access(uuid, int) from anon, public;
revoke execute on function public.set_access(uuid, date) from anon, public;

-- Проверка: должно вернуть пустой список (ни одной из функций выше гостю не доступно)
select p.proname as "функция открыта гостю"
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('ref_on','ref_short','ref_paid','ref_code','is_owner','has_access','colleagues','extend_access','set_access')
  and has_function_privilege('anon', p.oid, 'execute');
