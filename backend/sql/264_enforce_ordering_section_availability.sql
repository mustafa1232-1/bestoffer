-- Final server-side safety net for operational shutdowns.
-- UI section availability is advisory for old/already-open clients; this
-- trigger guarantees that no shopping order can be inserted while either the
-- whole user app or shopping is administratively closed.
CREATE OR REPLACE FUNCTION enforce_customer_order_section_availability()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM app_section_availability
     WHERE surface_scope = 'user'
       AND section_key IN ('app', 'shopping')
       AND status <> 'open'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = 'P0001',
      MESSAGE = 'ORDERING_TEMPORARILY_CLOSED';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_customer_order_section_availability
  ON customer_order;

CREATE TRIGGER trg_customer_order_section_availability
BEFORE INSERT ON customer_order
FOR EACH ROW
EXECUTE FUNCTION enforce_customer_order_section_availability();
