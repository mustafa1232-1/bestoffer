-- Additive, isolated tables. No change to balances, payment or order state.
BEGIN;
CREATE TABLE IF NOT EXISTS customer_budget (
 customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
 month_start DATE NOT NULL CHECK (EXTRACT(DAY FROM month_start)=1),
 monthly_income_iqd NUMERIC(14,2) NOT NULL CHECK (monthly_income_iqd >= 0),
 savings_goal_iqd NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (savings_goal_iqd >= 0),
 allocations JSONB NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(allocations)='object'),
 recommendations_enabled BOOLEAN NOT NULL DEFAULT TRUE,
 recommendations_admin_enabled BOOLEAN NOT NULL DEFAULT TRUE,
 disclosure_version VARCHAR(32) NOT NULL,
 disclosure_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(customer_user_id, month_start)
);
CREATE TABLE IF NOT EXISTS customer_budget_expense (
 id BIGSERIAL PRIMARY KEY,
 customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
 month_start DATE NOT NULL,
 category VARCHAR(32) NOT NULL,
 amount_iqd NUMERIC(14,2) NOT NULL CHECK (amount_iqd > 0),
 description VARCHAR(160) NOT NULL,
 expense_date DATE NOT NULL CHECK (date_trunc('month',expense_date::timestamp)::date = month_start),
 client_key VARCHAR(80) NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 FOREIGN KEY (customer_user_id,month_start) REFERENCES customer_budget(customer_user_id,month_start) ON DELETE CASCADE,
 UNIQUE(customer_user_id,client_key)
);
CREATE INDEX IF NOT EXISTS idx_budget_expenses_month ON customer_budget_expense(customer_user_id,month_start,expense_date DESC);
CREATE TABLE IF NOT EXISTS cooking_recipe (
 id BIGSERIAL PRIMARY KEY,
 author_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
 title VARCHAR(120) NOT NULL,
 description VARCHAR(1000) NOT NULL DEFAULT '',
 servings SMALLINT NOT NULL CHECK (servings BETWEEN 1 AND 50),
 minutes SMALLINT NOT NULL CHECK (minutes BETWEEN 1 AND 1440),
 animation VARCHAR(12) NOT NULL DEFAULT 'steam' CHECK (animation IN ('none','fire','ice','steam')),
 image_url TEXT,
 steps JSONB NOT NULL CHECK (jsonb_typeof(steps)='array' AND jsonb_array_length(steps) BETWEEN 1 AND 30),
 status VARCHAR(12) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','published','rejected','archived')),
 featured_day DATE,
 featured_week DATE CHECK (featured_week IS NULL OR EXTRACT(ISODOW FROM featured_week)=1),
 official BOOLEAN NOT NULL DEFAULT FALSE,
 moderated_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
 moderated_at TIMESTAMPTZ,
 moderation_note VARCHAR(500),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_cooking_recipe_public ON cooking_recipe(status,featured_day,featured_week,created_at DESC);
CREATE TABLE IF NOT EXISTS cooking_recipe_ingredient (
 id BIGSERIAL PRIMARY KEY,
 recipe_id BIGINT NOT NULL REFERENCES cooking_recipe(id) ON DELETE CASCADE,
 sort_order SMALLINT NOT NULL,
 ingredient_text VARCHAR(180) NOT NULL,
 amount_text VARCHAR(100) NOT NULL,
 product_id BIGINT REFERENCES product(id) ON DELETE SET NULL,
 package_quantity INTEGER NOT NULL DEFAULT 1 CHECK (package_quantity BETWEEN 1 AND 100),
 UNIQUE(recipe_id,sort_order)
);
CREATE TABLE IF NOT EXISTS cooking_recipe_review (
 recipe_id BIGINT NOT NULL REFERENCES cooking_recipe(id) ON DELETE CASCADE,
 customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
 rating SMALLINT NOT NULL CHECK (rating BETWEEN 1 AND 5),
 comment VARCHAR(500) NOT NULL DEFAULT '',
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(recipe_id,customer_user_id)
);
CREATE TABLE IF NOT EXISTS cooking_recipe_reaction (
 recipe_id BIGINT NOT NULL REFERENCES cooking_recipe(id) ON DELETE CASCADE,
 customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
 liked BOOLEAN NOT NULL DEFAULT FALSE,
 saved BOOLEAN NOT NULL DEFAULT FALSE,
 PRIMARY KEY(recipe_id,customer_user_id)
);
-- A selection represents the exact server-validated products explicitly
-- chosen for one recipe; never an order, never a stock reservation.
CREATE TABLE IF NOT EXISTS cooking_recipe_selection (
 id UUID PRIMARY KEY,
 recipe_id BIGINT NOT NULL REFERENCES cooking_recipe(id) ON DELETE RESTRICT,
 customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
 lines JSONB NOT NULL CHECK (jsonb_typeof(lines)='array' AND jsonb_array_length(lines) BETWEEN 1 AND 50),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 expires_at TIMESTAMPTZ NOT NULL,
 consumed_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_recipe_selection_customer ON cooking_recipe_selection(customer_user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS idx_recipe_selection_recipe ON cooking_recipe_selection(recipe_id,consumed_at);
CREATE TABLE IF NOT EXISTS cooking_recipe_selection_order (
 selection_id UUID NOT NULL REFERENCES cooking_recipe_selection(id) ON DELETE CASCADE,
 order_id BIGINT NOT NULL REFERENCES customer_order(id) ON DELETE CASCADE,
 PRIMARY KEY(selection_id,order_id)
);
CREATE INDEX IF NOT EXISTS idx_recipe_selection_order ON cooking_recipe_selection_order(order_id);
COMMIT;
