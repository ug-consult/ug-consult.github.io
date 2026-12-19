-- Уведомление «Студент зашёл в свой кабинет».
-- Выполните целиком в Supabase: SQL Editor → New query → вставить → Run. Повторный запуск безопасен.
-- Нужен update5.sql (кабинет студента), он должен быть запущен раньше.

-- Когда студент последний раз открывал свой кабинет
alter table public.students add column if not exists seen_at timestamptz;

-- Кабинет студента сообщает о входе по коду. Отметка ставится не чаще раза в 10 минут.
-- Функция ничего не возвращает и ничего не показывает: только ставит время входа.
create or replace function public.student_seen(p_code text) returns void
language sql volatile security definer set search_path = public as $$
  update public.students s set seen_at = now()
  where length(upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))) >= 8
    and s.scode = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))
    and (s.seen_at is null or s.seen_at < now() - interval '10 minutes')
$$;
revoke all on function public.student_seen(text) from public;
grant execute on function public.student_seen(text) to anon, authenticated;
