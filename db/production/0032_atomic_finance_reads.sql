-- A single statement snapshot for the authenticated buyer's order and access
-- records. SECURITY INVOKER preserves existing table grants and restrictive
-- session RLS. No service-role reads, no supplied actor, no financial writes.
CREATE FUNCTION public.my_purchase_snapshot() RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH scope AS MATERIALIZED (
  SELECT p.user_id AS actor FROM public.student_profiles p
  WHERE p.user_id=(SELECT auth.uid()) AND p.suspended=false
 ), page AS MATERIALIZED (
  SELECT o.id,o.buyer_id,o.content_id,o.amount_kobo,o.currency,o.environment,o.status,o.created_at
  FROM public.orders o JOIN scope s ON o.buyer_id=s.actor
  ORDER BY o.created_at DESC,o.id DESC LIMIT 101
 ), records AS (
  SELECT o.created_at,o.id,jsonb_build_object(
   'id',o.id,'buyer_id',o.buyer_id,'content_id',o.content_id,'amount_kobo',o.amount_kobo,
   'currency',o.currency,'environment',o.environment,'status',o.status,'created_at',o.created_at,
   'entitlement',CASE WHEN e.order_id IS NULL THEN NULL ELSE jsonb_build_object(
    'buyer_id',e.buyer_id,'content_id',e.content_id,'order_id',e.order_id,'state',e.state,'expires_at',e.expires_at) END
  ) AS item
  FROM page o LEFT JOIN public.entitlements e ON e.order_id=o.id AND e.buyer_id=o.buyer_id AND e.content_id=o.content_id
 )
 SELECT jsonb_build_object('buyerId',s.actor,'asOf',statement_timestamp(),
  'orders',(SELECT coalesce(jsonb_agg(r.item ORDER BY r.created_at DESC,r.id DESC),'[]'::jsonb) FROM records r))
 FROM scope s
$$;
REVOKE ALL ON FUNCTION public.my_purchase_snapshot() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.my_purchase_snapshot() TO authenticated;

-- Preserve the existing video/short catalog boundary. Price and current
-- access are observed together. Paid text quotes come from the separate
-- authorization-filtered text projection; text shadows are not exposed here.
CREATE FUNCTION public.my_checkout_quote_snapshot(_content_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH scope AS MATERIALIZED (
  SELECT p.user_id AS actor FROM public.student_profiles p
  WHERE p.user_id=(SELECT auth.uid()) AND p.suspended=false
 ), eligible AS MATERIALIZED (
  SELECT c.id FROM public.content_items c
  JOIN public.courses co ON co.id=c.course_id AND co.active
  JOIN public.institutions i ON i.id=c.institution_id AND i.active
  WHERE c.id=_content_id AND c.status='published' AND c.content_format IN ('video','short')
  AND EXISTS(SELECT 1 FROM scope) AND public.creator_can_view_published(c.creator_id)
 ), prices AS MATERIALIZED (
  SELECT l.content_id,l.price_kobo,l.currency,l.state FROM public.listings l
  JOIN eligible c ON c.id=l.content_id WHERE l.state='active' ORDER BY l.id LIMIT 2
 )
 SELECT jsonb_build_object('buyerId',s.actor,'asOf',statement_timestamp(),'contentId',_content_id,
  'accessAvailable',coalesce(EXISTS(SELECT 1 FROM eligible) AND public.can_view_published_content(_content_id),false),
  'listings',(SELECT coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) FROM prices p))
 FROM scope s
$$;
REVOKE ALL ON FUNCTION public.my_checkout_quote_snapshot(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.my_checkout_quote_snapshot(uuid) TO authenticated;
