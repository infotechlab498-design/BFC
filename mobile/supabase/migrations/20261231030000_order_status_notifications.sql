-- Keep customer, merchant, and Super Admin bells current on every order event.
-- Customer status changes notify the ordering customer. A newly dispatched
-- kitchen order notifies the merchant. A newly created order notifies admins.

CREATE OR REPLACE FUNCTION public._bfc_order_notify_watch()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_owner UUID;
  v_admin RECORD;
  v_title TEXT;
  v_body TEXT;
  v_priority TEXT := 'NORMAL';
  v_category TEXT := 'ORDER_UPDATE';
BEGIN
  IF TG_OP = 'INSERT' THEN
    FOR v_admin IN
      SELECT id FROM public.profiles
      WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'NEW_ORDER', 'NEW_ORDER', 'HIGH',
        'New Order: ' || NEW.order_code,
        'Rs. ' || NEW.total_pkr || ' • ' || COALESCE(NEW.customer_name, 'Customer')
          || ' • ' || REPLACE(NEW.status, '_', ' '),
        NEW.id, NULL, NEW.merchant_id,
        jsonb_build_object(
          'screen', 'SUPER_ADMIN_ORDERS',
          'order_id', NEW.id,
          'order_code', NEW.order_code
        ),
        'NEW_ORDER:' || NEW.id::TEXT
      );
    END LOOP;
    RETURN NEW;
  END IF;

  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;

  v_title := 'Order ' || NEW.order_code || ' update';
  v_body := CASE NEW.status
    WHEN 'AWAITING_PAYMENT' THEN 'Your order is waiting for payment.'
    WHEN 'AWAITING_ADMIN_APPROVAL' THEN 'Your order is waiting for Super Admin approval.'
    WHEN 'PLACED' THEN 'Your order has been approved and sent to the partner kitchen.'
    WHEN 'MERCHANT_ACCEPTED' THEN 'The kitchen accepted your order.'
    WHEN 'PREPARING' THEN 'The kitchen is preparing your order.'
    WHEN 'READY_FOR_PICKUP' THEN 'Your order is ready and waiting for a rider.'
    WHEN 'RIDER_OFFERED' THEN 'A rider is being assigned to your order.'
    WHEN 'RIDER_ASSIGNED' THEN 'A rider has been assigned to your order.'
    WHEN 'PICKED_UP' THEN 'Your rider picked up your order.'
    WHEN 'ON_THE_WAY' THEN 'Your rider is on the way.'
    WHEN 'DELIVERED' THEN 'Your order was delivered. Enjoy your meal.'
    WHEN 'CANCELLED' THEN 'Your order was cancelled.'
    WHEN 'REJECTED' THEN 'The kitchen could not fulfill your order.'
    WHEN 'NO_RIDER_AVAILABLE' THEN 'No rider is available yet. BFC is still arranging delivery.'
    ELSE 'Your order status is now ' || REPLACE(NEW.status, '_', ' ') || '.'
  END;
  IF NEW.status IN ('CANCELLED', 'REJECTED', 'NO_RIDER_AVAILABLE') THEN
    v_priority := 'HIGH';
  END IF;
  IF NEW.status = 'PLACED' THEN
    v_category := 'ORDER_DISPATCHED';
  ELSIF NEW.status = 'MERCHANT_ACCEPTED' THEN
    v_category := 'ORDER_ACCEPTED';
  ELSIF NEW.status = 'REJECTED' THEN
    v_category := 'ORDER_REJECTED';
  END IF;

  PERFORM public._emit_bfc_notification(
    NEW.customer_id, 'CUSTOMER', 'ORDER_UPDATE', v_category, v_priority,
    v_title, v_body, NEW.id, NULL, NEW.merchant_id,
    jsonb_build_object(
      'screen', 'ORDERS',
      'order_id', NEW.id,
      'order_code', NEW.order_code,
      'status', NEW.status
    ),
    'CUST_STATUS:' || NEW.id::TEXT || ':' || NEW.status
  );

  IF NEW.status = 'PLACED' THEN
    SELECT owner_uid INTO v_owner
    FROM public.merchants
    WHERE id = NEW.merchant_id;
    IF v_owner IS NOT NULL THEN
      PERFORM public._emit_bfc_notification(
        v_owner, 'MERCHANT', 'NEW_DISPATCHED_ORDER', 'ORDER_DISPATCHED', 'URGENT',
        'New Approved Order: ' || NEW.order_code,
        COALESCE(NEW.item_count, 0) || ' items • Total Rs. ' || NEW.total_pkr
          || ' • ' || COALESCE(NEW.payment_method, '') || ' • Tap to Accept',
        NEW.id, NULL, NEW.merchant_id,
        jsonb_build_object(
          'screen', 'MERCHANT_DASHBOARD',
          'order_id', NEW.id,
          'order_code', NEW.order_code,
          'merchant_id', NEW.merchant_id
        ),
        'DISPATCH:' || NEW.id::TEXT || ':' || NEW.merchant_id
      );
    END IF;

    FOR v_admin IN
      SELECT id FROM public.profiles
      WHERE role = 'SUPER_ADMIN' AND status = 'ACTIVE'
    LOOP
      PERFORM public._emit_bfc_notification(
        v_admin.id, 'SUPER_ADMIN', 'ORDER_UPDATE', 'ORDER_DISPATCHED', 'HIGH',
        'Order Dispatched: ' || NEW.order_code,
        'Order ' || NEW.order_code || ' was sent to the assigned kitchen.',
        NEW.id, NULL, NEW.merchant_id,
        jsonb_build_object(
          'screen', 'SUPER_ADMIN_ORDERS',
          'order_id', NEW.id,
          'order_code', NEW.order_code
        ),
        'ADMIN_DISPATCH:' || NEW.id::TEXT
      );
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_bfc_order_notify_watch ON public.orders;
CREATE TRIGGER trg_bfc_order_notify_watch
  AFTER INSERT OR UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public._bfc_order_notify_watch();

-- Drop a second customer status ping when the order trigger already wrote one.
CREATE OR REPLACE FUNCTION public._bfc_skip_duplicate_customer_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.role = 'CUSTOMER'
     AND NEW.related_order_id IS NOT NULL
     AND NEW.type IN ('ORDER_UPDATE', 'PAYMENT_VERIFIED')
     AND COALESCE(NEW.event_key, '') NOT LIKE 'CUST_STATUS:%'
     AND EXISTS (
       SELECT 1
       FROM public.notifications n
       WHERE n.recipient_uid = NEW.recipient_uid
         AND n.related_order_id = NEW.related_order_id
         AND n.event_key LIKE 'CUST_STATUS:%'
         AND n.created_at > NOW() - INTERVAL '3 seconds'
     ) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_bfc_skip_duplicate_customer_status ON public.notifications;
CREATE TRIGGER trg_bfc_skip_duplicate_customer_status
  BEFORE INSERT ON public.notifications
  FOR EACH ROW
  EXECUTE FUNCTION public._bfc_skip_duplicate_customer_status();

REVOKE ALL ON FUNCTION public._bfc_order_notify_watch() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._bfc_skip_duplicate_customer_status() FROM PUBLIC, anon, authenticated;
