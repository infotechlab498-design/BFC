-- ============================================================================
-- BFC (BFCpak.com) — Seed Data (8 Categories, 33 Products, 4 Offers,
-- 5 Pakistan Delivery Areas, Overlapping Satellite Town Merchants & Riders)
-- Run AFTER 001_bfc_schema.sql in Supabase SQL Editor.
-- ============================================================================

-- 1. App Settings
INSERT INTO public.app_settings (key, value, is_public) VALUES
  ('general', '{"default_free_delivery_threshold_pkr":1500,"support_email":"support@bfcpak.com","maintenance_mode":false}'::jsonb, TRUE),
  ('selection_rules', '{"version":"v1.0","enable_contribution_routing":true,"max_accepted_distance_km":12.0,"min_contribution_threshold_pkr":null,"tie_breaker_order":["PROXIMITY_KM","RELIABILITY_SCORE","PRIORITY_WEIGHT","LOWEST_ACTIVE_ORDERS"]}'::jsonb, FALSE),
  ('rider_dispatch', '{"offer_ttl_seconds":45,"max_waves":3}'::jsonb, FALSE)
ON CONFLICT (key) DO NOTHING;

-- 2. Categories (8)
INSERT INTO public.product_categories (id, name, subtitle, image_key, sort_order, item_count) VALUES
  ('PIZZA', 'Pizza', '14 flavors • Half/Full', 'PIZZA_TIKKA', 1, 14),
  ('BURGERS', 'Burgers', 'Crispy & cheesy', 'BURGER_ZINGER', 2, 3),
  ('ROLLS', 'Rolls', 'Paratha, Calzone & Melt', 'CALZONE', 3, 3),
  ('SHAWARMA', 'Shawarma', 'Toasted pita wraps', 'SHAWARMA', 4, 1),
  ('CHICKEN', 'Chicken', 'Wings & nuggets', 'WINGS', 5, 2),
  ('FRIES', 'Fries', 'Classic, large & loaded', 'LOADED_FRIES', 6, 3),
  ('DRINKS', 'Drinks', 'Chilled beverages', 'DRINK_PEPSI', 7, 6),
  ('DEALS', 'Deals', 'Combo savings', 'DEAL_COMBO', 8, 1)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name, subtitle = EXCLUDED.subtitle, image_key = EXCLUDED.image_key, item_count = EXCLUDED.item_count;

-- 3. Global Retail Products (33 items — ZERO supply costs!)
INSERT INTO public.products (
  id, category_id, name, description, image_key,
  base_retail_price_pkr, original_retail_price_pkr, half_retail_price_pkr, full_retail_price_pkr,
  rating, prep_minutes_label, is_popular, is_best_seller, is_recommended, badge_label, spice_level, sort_order
) VALUES
  -- 14 Pizzas
  ('p_m24_special','PIZZA','M24 Special Pizza','Signature house blend of smoky chicken tikka, spicy beef seekh kabab, mushrooms, olives, green capsicum, and double mozzarella on a golden pan crust.','PIZZA_M24',999,1250,999,1799,4.9,'25-30 min',TRUE,TRUE,FALSE,'House Special',1,1),
  ('p_chicken_tikka','PIZZA','Chicken Tikka Pizza','Tender char-grilled chicken tikka marinated in authentic Pakistani spices, purple onions, olives, and melted mozzarella over tangy tomato sauce.','PIZZA_TIKKA',550,1100,550,999,4.9,'20-25 min',TRUE,TRUE,TRUE,'50% Off',1,2),
  ('p_chicken_fajita','PIZZA','Chicken Fajita Pizza','Smoky fajita chicken strips tossed with roasted red and green bell peppers, caramelized onions, oregano, and golden mozzarella.','PIZZA_FAJITA',890,NULL,890,1590,4.7,'20-25 min',FALSE,FALSE,TRUE,NULL,1,3),
  ('p_hot_spicy','PIZZA','Hot & Spicy Pizza','Fiery spiced chicken chunks, bright green jalapeños, crushed red chili flakes, and cheddar-mozzarella baked to bubbling perfection.','PIZZA_SPICY',890,1050,890,1590,4.7,'20-25 min',TRUE,FALSE,FALSE,'Spicy',2,4),
  ('p_malai_boti','PIZZA','Malai Boti Pizza','Creamy cardamom-spiced malai boti chicken over white garlic sauce with sweet golden corn, onions, and silky mozzarella.','PIZZA_MALAI',950,NULL,950,1690,4.9,'25-30 min',FALSE,TRUE,TRUE,'Top Rated',0,5),
  ('p_supreme_euro','PIZZA','Supreme Euro Pizza','Loaded European-style crust with smoked chicken, black olives, button mushrooms, capsicum, sweet corn, and herb cheese.','PIZZA_SUPREME',980,NULL,980,1750,4.6,'25-30 min',FALSE,FALSE,FALSE,NULL,0,6),
  ('p_cheese_lover','PIZZA','Cheese Lover Pizza','Indulgent triple-cheese blend of mozzarella, cheddar, and parmesan finished with fresh basil and roasted garlic butter crust.','PIZZA_CHEESE',799,NULL,799,1449,4.8,'18-22 min',FALSE,FALSE,TRUE,NULL,0,7),
  ('p_veggie_lover','PIZZA','Veggie Lover Pizza','Garden-fresh green and red bell peppers, cherry tomatoes, mushrooms, sweet corn, purple onions, black olives, and basil.','PIZZA_VEGGIE',760,NULL,760,1390,4.6,'18-22 min',FALSE,FALSE,FALSE,NULL,0,8),
  ('p_kabab_special','PIZZA','Kabab Special Pizza','Loaded with smoky grilled seekh kabab slices, chicken tikka cubes, green chilies, red onions, olives, and rich mozzarella.','PIZZA_KABAB',1020,1220,1020,1840,4.8,'25-30 min',FALSE,TRUE,FALSE,'Local Favorite',2,9),
  ('p_pepperoni','PIZZA','Chicken Pepperoni Pizza','Edge-to-edge crispy halal chicken pepperoni slices glistening over bubbly mozzarella and rich slow-simmered tomato sauce.','PIZZA_PEPPERONI',990,NULL,990,1780,4.8,'20-25 min',FALSE,FALSE,TRUE,NULL,1,10),
  ('p_hawaiian','PIZZA','Hawaiian Pizza','Sweet caramelized golden pineapple chunks paired with smoky grilled chicken cubes and melted mozzarella.','PIZZA_HAWAIIAN',920,NULL,920,1650,4.5,'20-25 min',FALSE,FALSE,FALSE,NULL,0,11),
  ('p_crown_crust','PIZZA','Crown Crust Pizza','Iconic star-shaped pockets baked with creamy chicken & cheese around the crown, finished with smoky garlic mayo swirl.','PIZZA_CROWN_CRUST',1150,1350,1150,1990,4.9,'28-32 min',TRUE,TRUE,FALSE,'Bestseller',1,12),
  ('p_royal_crust','PIZZA','Royal Crust Pizza','Braided sesame crust stuffed with creamy cheese and kabab, loaded inside with spiced chicken, mushrooms, and olives.','PIZZA_ROYAL_CRUST',1199,NULL,1199,2090,4.9,'28-34 min',FALSE,FALSE,TRUE,'Premium',1,13),
  ('p_stuffed_crust','PIZZA','Stuffed Crust Pizza','Thick golden garlic-butter crust generously stuffed with warm, stretchy mozzarella cheese for the ultimate pull.','PIZZA_STUFFED_CRUST',1099,NULL,1099,1899,4.8,'25-30 min',TRUE,FALSE,FALSE,NULL,0,14),
  -- Burgers
  ('p_zinger_burger','BURGERS','Zinger Burger','Extra-crispy golden fried chicken thigh fillet with iceberg lettuce and signature garlic mayo in a toasted sesame brioche bun.','BURGER_ZINGER',420,520,NULL,NULL,4.8,'12-15 min',TRUE,TRUE,FALSE,'Bestseller',1,15),
  ('p_zinger_cheese','BURGERS','Zinger Cheese Burger','Crispy zinger fillet layered with double melted cheddar cheese slices, crunchy slaw, and smoky burger sauce.','BURGER_ZINGER_CHEESE',490,NULL,NULL,NULL,4.8,'12-15 min',FALSE,FALSE,TRUE,NULL,1,16),
  ('p_patty_burger','BURGERS','Patty Burger','Classic golden crispy chicken patty with melted white cheese, ripe tomato slices, crisp lettuce, and creamy mayo.','BURGER_PATTY',320,NULL,NULL,NULL,4.5,'10-12 min',FALSE,FALSE,FALSE,NULL,0,17),
  -- Rolls & Baked
  ('p_calzone','ROLLS','Calzone','Oven-baked golden folded pizza pocket stuffed generously with smoky chicken tikka, olives, and gooey mozzarella with marinara dip.','CALZONE',650,NULL,NULL,NULL,4.7,'18-22 min',FALSE,FALSE,TRUE,NULL,1,18),
  ('p_chicken_rolls','ROLLS','Chicken Rolls','Flaky crispy parathas rolled with char-grilled malai boti chicken, fresh mint chutney, and pickled red onion rings.','ROLL',360,NULL,NULL,NULL,4.7,'10-14 min',TRUE,FALSE,FALSE,NULL,0,19),
  ('p_pizza_sandwich','ROLLS','Pizza Sandwich','Toasted golden garlic sourdough stuffed with spiced chicken tikka, marinara, olives, capsicum, and melting mozzarella.','PIZZA_SANDWICH',540,NULL,NULL,NULL,4.8,'14-18 min',FALSE,FALSE,TRUE,NULL,1,20),
  -- Shawarma
  ('p_shawarma','SHAWARMA','Shawarma','Warm toasted pita wrapped around spit-roasted chicken, pickled pink turnips, crisp lettuce, and authentic tahini garlic sauce.','SHAWARMA',320,380,NULL,NULL,4.7,'10-12 min',TRUE,FALSE,FALSE,NULL,1,21),
  -- Chicken
  ('p_fried_wings','CHICKEN','Fried Chicken Wings','Juicy marinated wings double-coated for crunch, lightly glazed with spicy red pepper sauce and sesame seeds.','WINGS',499,NULL,499,899,4.8,'12-15 min',TRUE,TRUE,FALSE,NULL,2,22),
  ('p_chicken_nuggets','CHICKEN','Chicken Nuggets','Golden crunchy bite-sized chicken nuggets served hot with chili garlic ketchup and creamy honey mustard dips.','NUGGETS',450,NULL,450,799,4.6,'10-12 min',FALSE,FALSE,FALSE,NULL,0,23),
  -- Fries
  ('p_fries_medium','FRIES','Medium Fries','Crisp golden classic salted french fries served hot with tangy tomato ketchup.','FRIES_MEDIUM',199,NULL,NULL,NULL,4.6,'8-10 min',FALSE,FALSE,FALSE,NULL,0,24),
  ('p_fries_large','FRIES','Large Fries','Generous sharing platter of extra-crispy masala seasoned fries with garlic mayo and spicy ketchup dips.','FRIES_LARGE',299,NULL,NULL,NULL,4.7,'10-12 min',FALSE,FALSE,FALSE,NULL,1,25),
  ('p_loaded_fries','FRIES','Loaded Fries','Crinkle-cut golden fries smothered in melted cheddar sauce, smoky chicken tikka chunks, jalapeños, and garlic mayo.','LOADED_FRIES',399,499,NULL,NULL,4.9,'10-15 min',TRUE,TRUE,FALSE,'Fan Favorite',1,26),
  -- Drinks & Beverages (6 unique items)
  ('p_drink_pepsi','DRINKS','Pepsi','Ice-cold fizzy Pepsi served chilled over crystal clear ice cubes. Available in regular bottle or sharing 1.5L.','DRINK_PEPSI',140,NULL,140,250,4.9,'5 min',FALSE,FALSE,FALSE,NULL,0,27),
  ('p_drink_7up','DRINKS','7UP','Crisp, sparkling lemon-lime refreshment served ice cold with a fresh lime twist.','DRINK_7UP',140,NULL,140,250,4.8,'5 min',FALSE,FALSE,FALSE,NULL,0,28),
  ('p_drink_water','DRINKS','Mineral Water','Pure chilled still mineral water sealed fresh — available in small 500ml or large 1.5L bottle.','DRINK_WATER',90,NULL,90,150,4.9,'2 min',FALSE,FALSE,FALSE,NULL,0,29),
  ('p_drink_mirinda','DRINKS','Mirinda Orange','Vibrant fizzy citrus orange soda chilled to perfection to pair with spicy pizzas and zingers.','DRINK_MIRINDA',140,NULL,140,250,4.7,'5 min',FALSE,FALSE,FALSE,NULL,0,30),
  ('p_drink_mint_margarita','DRINKS','Mint Margarita','Signature Pakistani blended lime, crushed ice, and garden-fresh mint mocktail refresher.','DRINK_MINT_MARGARITA',240,NULL,NULL,NULL,4.9,'6 min',FALSE,FALSE,FALSE,NULL,0,31),
  ('p_drinks','DRINKS','Party Drink Trio','Chilled assortment of fizzy cola, mint margarita, and citrus soda — perfect for group meals.','DRINK',499,NULL,NULL,NULL,4.8,'5 min',FALSE,FALSE,FALSE,NULL,0,32),
  -- Deals
  ('p_family_feast','DEALS','BFC Family Feast Deal','1 Full Chicken Tikka Pizza, 2 Zinger Burgers, 1 Loaded Fries, Fried Chicken Wings, and chilled Drinks for 4-5 people.','DEAL_COMBO',2199,2799,NULL,NULL,4.9,'25-35 min',FALSE,TRUE,FALSE,'Save Rs. 600',1,33)
ON CONFLICT (id) DO NOTHING;

-- 4. Special Offers (4)
INSERT INTO public.special_offers (
  id, title, highlight_badge, subtitle, description, image_key, banner_image_key,
  original_price_pkr, discounted_price_pkr, expiry_label, promo_code, included_items, linked_product_id, sort_order
) VALUES
  ('offer_pizza_50','50% OFF Chicken Tikka Pizza','50% OFF','Limited-time lunch & dinner special','Enjoy our bestselling char-grilled Chicken Tikka Pizza (Half) at half the regular retail price. Prepared fresh by your nearest eligible BFC partner kitchen.','PIZZA_TIKKA','HERO_BANNER',1100,550,'Ends today • 11:59 PM','BFC50',ARRAY['1× Chicken Tikka Pizza (Half)','2× Garlic Mayo Dips'],'p_chicken_tikka',1),
  ('offer_bogo_zinger','Buy 1 Get 1 Free Zinger Burgers','BUY 1 GET 1','Double crunch for the price of one','Order two extra-crispy Zinger Burgers with fresh iceberg lettuce and signature sauce for the price of a single burger. Ideal for sharing!','BURGER_ZINGER','BOGO_BANNER',840,420,'Ends in 04h 22m','ZINGER2X',ARRAY['2× Crispy Zinger Burgers','1× Chili Garlic Sachet Pack'],'p_zinger_burger',2),
  ('offer_late_night','Midnight Loaded Combo','SAVE Rs. 330','Shawarma + Loaded Fries + Wings','Beat late-night cravings with our curated trio box delivered hot straight to your doorstep via our fastest eligible partner kitchen.','DEAL_COMBO','MIDNIGHT_BANNER',1219,889,'Available 9 PM – 2 AM','NIGHTBFC',ARRAY['1× Loaded Fries','1× Chicken Shawarma','6× Fried Wings (Half)'],NULL,3),
  ('offer_family_200','Rs. 200 OFF Family Pizza Deal','Rs. 200 OFF','Best value for 3-4 pizza lovers','Get an instant Rs. 200 saving on the full M24 Special Pizza loaded with smoky chicken tikka, spicy seekh kabab, mushrooms, and olives.','PIZZA_M24','HERO_BANNER',1799,1599,'Valid all week','FAM200',ARRAY['1× M24 Special Pizza (Full)','1× Complimentary Dip Box'],'p_m24_special',4)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.special_offer_funding (offer_id, bfc_funding_percent, merchant_funding_percent) VALUES
  ('offer_pizza_50', 60, 40),
  ('offer_bogo_zinger', 50, 50),
  ('offer_late_night', 70, 30),
  ('offer_family_200', 100, 0)
ON CONFLICT (offer_id) DO NOTHING;

-- 5. Delivery Areas (5 Pakistan Areas)
INSERT INTO public.delivery_areas (id, city, name, display_label, center_lat, center_lng, radius_km, delivery_fee_pkr, free_delivery_threshold_pkr, sort_order) VALUES
  ('rwp_satellite_town','Rawalpindi','Satellite Town','Satellite Town, Rawalpindi',33.6261,73.0714,7.0,100,1500,1),
  ('isb_f10_markaz','Islamabad','F-10 Markaz','F-10 Markaz, Islamabad',33.6911,73.0145,8.0,100,1500,2),
  ('lhr_gulberg_3','Lahore','Gulberg III','Gulberg III, Lahore',31.5096,74.3490,8.0,120,1800,3),
  ('khi_dha_5','Karachi','DHA Phase 5','DHA Phase 5, Karachi',24.8047,67.0566,8.0,120,1800,4),
  ('rwp_bahria_7','Rawalpindi','Bahria Town Phase 7','Bahria Town Phase 7, Rawalpindi',33.5240,73.0956,8.0,100,1500,5)
ON CONFLICT (id) DO NOTHING;

-- 6. Merchants (Overlapping Satellite Town merchants to prove Expected Contribution routing!)
INSERT INTO public.merchants (id, name, public_display_label, address, lat, lng, max_delivery_radius_km, avg_prep_minutes) VALUES
  ('m_sat_a','Kitchen Alpha (Commercial Market)','BFC Partner Kitchen #02','Commercial Market, Rawalpindi',33.6401,73.0630,9.0,28),
  ('m_sat_b','Kitchen Beta (Satellite Town Block D)','BFC Partner Kitchen #04','Block D, Satellite Town, Rawalpindi',33.6268,73.0725,7.0,22),
  ('m_isb_f10','F-10 Pizza House','BFC Partner Kitchen #07','F-10 Markaz, Islamabad',33.6915,73.0152,8.0,24),
  ('m_lhr_gulberg','Gulberg Kitchen Hub','BFC Partner Kitchen #11','Main Blvd, Gulberg III, Lahore',31.5101,74.3495,9.0,25),
  ('m_khi_dha5','DHA Kitchen Express','BFC Partner Kitchen #15','Badar Commercial, DHA 5, Karachi',24.8051,67.0570,9.0,26)
ON CONFLICT (id) DO NOTHING;

-- Private merchant cost configs (customers NEVER see these!)
INSERT INTO public.merchant_private_configs (merchant_id, contact_phone, base_delivery_expense_pkr, extra_per_km_expense_pkr, variable_ops_cost_pkr, reliability_score, priority_weight) VALUES
  ('m_sat_a','0300-0001001',110,22,10,88.0,1),
  ('m_sat_b','0300-0001002',45,10,10,95.0,2),
  ('m_isb_f10','0300-0001003',60,15,10,93.0,1),
  ('m_lhr_gulberg','0300-0001004',70,15,10,92.0,1),
  ('m_khi_dha5','0300-0001005',75,16,10,91.0,1)
ON CONFLICT (merchant_id) DO NOTHING;

-- Coverage mapping (Satellite Town has BOTH m_sat_a & m_sat_b competing!)
INSERT INTO public.delivery_area_merchants (area_id, merchant_id) VALUES
  ('rwp_satellite_town','m_sat_a'),
  ('rwp_satellite_town','m_sat_b'),
  ('isb_f10_markaz','m_isb_f10'),
  ('lhr_gulberg_3','m_lhr_gulberg'),
  ('khi_dha_5','m_khi_dha5'),
  ('rwp_bahria_7','m_sat_b')
ON CONFLICT DO NOTHING;

-- 7. Approved merchant supply prices for all 33 products across every merchant
INSERT INTO public.merchant_products (
  merchant_id, product_id, is_available, approved_supply_standard_pkr, approved_supply_half_pkr, approved_supply_full_pkr, approval_status, approved_at
)
SELECT
  m.id,
  p.id,
  TRUE,
  ROUND(p.base_retail_price_pkr * CASE m.id WHEN 'm_sat_a' THEN 0.62 WHEN 'm_sat_b' THEN 0.65 ELSE 0.66 END)::INT,
  CASE WHEN p.half_retail_price_pkr IS NOT NULL THEN ROUND(p.half_retail_price_pkr * CASE m.id WHEN 'm_sat_a' THEN 0.62 WHEN 'm_sat_b' THEN 0.65 ELSE 0.66 END)::INT ELSE NULL END,
  CASE WHEN p.full_retail_price_pkr IS NOT NULL THEN ROUND(p.full_retail_price_pkr * CASE m.id WHEN 'm_sat_a' THEN 0.62 WHEN 'm_sat_b' THEN 0.65 ELSE 0.66 END)::INT ELSE NULL END,
  'APPROVED',
  NOW()
FROM public.merchants m
CROSS JOIN public.products p
ON CONFLICT (merchant_id, product_id) DO NOTHING;

-- 8. Sample Merchant-Scoped Riders (link uid after creating rider auth users in Supabase Auth)
INSERT INTO public.riders (id, merchant_id, rider_code, full_name, phone, vehicle_type, is_online, is_available) VALUES
  ('r_sat_b_1','m_sat_b','RDR-102','Ali Raza','0301-1112202','BIKE',TRUE,TRUE),
  ('r_sat_b_2','m_sat_b','RDR-118','Hamza Tariq','0301-1112218','BIKE',TRUE,TRUE),
  ('r_sat_a_1','m_sat_a','RDR-204','Usman Malik','0302-2223304','BIKE',TRUE,TRUE),
  ('r_isb_1','m_isb_f10','RDR-301','Bilal Ahmed','0303-3334401','BIKE',TRUE,TRUE)
ON CONFLICT (id) DO NOTHING;
