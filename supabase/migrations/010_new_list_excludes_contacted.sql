-- "New or renewed" only shows stores nobody has dealt with since they were flagged: once a store is
-- emailed, phoned or issued a certificate after its upload (or after it was added by hand), it moves
-- to "Contacted, no certificate yet" (or "Certificate issued") and leaves the New or renewed list.
do $$
declare d text; n int;
begin
  d := pg_get_functiondef('public.get_customer_list'::regproc);
  d := replace(d,
    $x$(select p.kind from public.plaque_items p where p.icar_id_norm = r.icar_id_norm and p.order_id is null order by p.created_at desc limit 1) as pending_order$x$,
    $x$(select p.kind from public.plaque_items p where p.icar_id_norm = r.icar_id_norm and p.order_id is null order by p.created_at desc limit 1) as pending_order,
      coalesce((select u.uploaded_at from public.list_uploads u where u.id = r.last_upload_id), r.added_at, '-infinity'::timestamptz) as flagged_at$x$);
  n := (length(d) - length(replace(d, $x$change_status in ('new', 'renewed', 'returned', 'level') and not expired$x$, ''))) / length($x$change_status in ('new', 'renewed', 'returned', 'level') and not expired$x$);
  if n <> 2 or position('as flagged_at' in d) = 0 then raise exception 'list patch failed (%)', n; end if;
  d := replace(d, $x$change_status in ('new', 'renewed', 'returned', 'level') and not expired$x$,
    $x$change_status in ('new', 'renewed', 'returned', 'level') and not expired
           and not coalesce(last_contact_at >= flagged_at, false) and not coalesce(last_letter_at >= flagged_at, false)$x$);
  execute d;

  d := pg_get_functiondef('public.get_dashboard_stats'::regproc);
  d := replace(d,
    $x$'new', (select count(*) from public.recognitions where is_active and program = 'gold_class' and change_status in ('new', 'renewed', 'returned', 'level') and not coalesce(expires_on < v_today, false)),$x$,
    $x$'new', (select count(*) from public.recognitions r where r.is_active and r.program = 'gold_class' and r.change_status in ('new', 'renewed', 'returned', 'level') and not coalesce(r.expires_on < v_today, false)
        and not exists (select 1 from public.customer_contacts c where c.program = r.program and c.icar_id_norm = r.icar_id_norm
                         and c.contacted_at >= coalesce((select u.uploaded_at from public.list_uploads u where u.id = r.last_upload_id), r.added_at, '-infinity'::timestamptz))
        and not exists (select 1 from public.letter_requests l where l.program = r.program and l.icar_id_norm = r.icar_id_norm
                         and l.created_at >= coalesce((select u.uploaded_at from public.list_uploads u where u.id = r.last_upload_id), r.added_at, '-infinity'::timestamptz))),$x$);
  if position('c.contacted_at >= coalesce' in d) = 0 then raise exception 'stats patch failed'; end if;
  execute d;
end $$;
