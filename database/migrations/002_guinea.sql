-- =====================================================================
-- SwiftRide operates only in Guinea.
--   * New York launch zone switched off (its past jobs are kept).
--   * Two zones: "Grand Conakry" (peninsula + metro, incl. Dubréka and the
--     Îles de Loos) and "Guinée" (national border, simplified to ~1 km from
--     the world-countries dataset, ODbL). Conakry is listed separately because
--     the public coastline is too coarse to contain the Kaloum peninsula.
--   * Money is in Guinean francs (GNF, no minor unit): every *_cents column
--     holds whole francs for GNF zones.
--   * Fees and rewards re-based on GNF; demo data moved to Kaloum.
-- Fares (GNF), from 2026 Conakry references: private taxi 15–30k for a short
-- trip, moto-taxi 3–10k, airport→centre 120–200k, fuel 12,000/L.
-- =====================================================================
BEGIN;

UPDATE service_zones SET is_active = false WHERE id = '00000000-0000-4000-8000-000000000001';

INSERT INTO service_zones (id, name, city, currency, timezone, area) VALUES
  ('00000000-0000-4000-8000-000000000002', 'Grand Conakry', 'Conakry', 'GNF', 'Africa/Conakry',
   ST_GeogFromText('SRID=4326;MULTIPOLYGON(((-13.86 9.40, -13.38 9.40, -13.38 9.86, -13.86 9.86, -13.86 9.40)))')),
  ('00000000-0000-4000-8000-000000000003', 'Guinée', 'Guinée', 'GNF', 'Africa/Conakry',
   ST_GeogFromText('SRID=4326;MULTIPOLYGON(((-13.6028 9.7344, -13.5964 9.7683, -13.6514 9.8428, -13.6608 9.8328, -13.6464 9.7811, -13.6739 9.7456, -13.7128 9.7386, -13.7506 9.7628, -13.7369 9.8342, -13.6878 9.9019, -13.6886 9.9522, -13.7025 9.9075, -13.7408 9.865, -13.7869 9.8419, -13.8297 9.8522, -14.0656 10.0322, -14.1347 10.0469, -14.2208 10.1017, -14.4575 10.2936, -14.5483 10.4122, -14.5358 10.5067, -14.5919 10.4731, -14.6644 10.4767, -14.6669 10.5281, -14.6136 10.6928, -14.5117 10.835, -14.5214 10.8506, -14.5758 10.8069, -14.6378 10.6842, -14.7025 10.6389, -14.7161 10.6989, -14.7078 10.7567, -14.7472 10.8336, -14.8086 10.8208, -14.8194 10.9114, -14.8142 10.9397, -14.7342 10.9586, -14.6878 11.0225, -14.6931 11.0353, -14.7497 10.9781, -14.8764 10.9697, -14.9206 10.9003, -14.9581 10.7714, -15.0236 10.7811, -15.0694 10.8331, -15.0811 10.8781, -14.9619 11.0164, -14.8681 11.1767, -14.8083 11.3478, -14.6869 11.5097, -14.5153 11.5122, -14.3092 11.6289, -14.2764 11.6789, -14.1472 11.6664, -14.1047 11.6397, -13.995 11.6408, -13.7786 11.6853, -13.7092 11.7153, -13.7086 12.0128, -13.7931 12.0444, -13.9264 12.1486, -13.971 12.1548, -13.9631 12.2025, -13.8594 12.2786, -13.8042 12.2922, -13.7928 12.2831, -13.8114 12.2547, -13.7317 12.2581, -13.6669 12.3231, -13.6442 12.4714, -13.7167 12.5744, -13.7131 12.6772, -13.0611 12.6397, -13.0417 12.59, -13.0694 12.53, -13.0378 12.4731, -12.9636 12.4706, -12.9431 12.5319, -12.9011 12.5469, -12.7869 12.465, -12.6331 12.4375, -12.5828 12.3636, -12.4969 12.3967, -12.3994 12.3714, -12.3454 12.3017, -12.1703 12.3539, -12.1281 12.3828, -12.0339 12.4006, -11.8953 12.4092, -11.8417 12.3864, -11.7364 12.3806, -11.6381 12.4264, -11.4861 12.4367, -11.4272 12.4264, -11.3731 12.4078, -11.4436 12.2531, -11.4881 12.2203, -11.4936 12.1706, -11.4494 12.1302, -11.3769 12.1081, -11.3156 12.0228, -11.2481 11.9947, -11.1781 12.0158, -11.0414 12.2106, -10.9289 12.2244, -10.8147 12.1128, -10.7319 11.9203, -10.6527 11.8926, -10.4589 12.1158, -10.3331 12.1853, -10.3239 12.225, -10.0958 12.1781, -9.9119 12.0933, -9.8652 12.0548, -9.7611 12.0281, -9.7019 12.0292, -9.6664 12.0756, -9.6672 12.1278, -9.6283 12.1656, -9.3133 12.2733, -9.2936 12.3617, -9.4006 12.4558, -9.3117 12.5047, -9.1556 12.4861, -8.9817 12.3944, -8.9436 12.3489, -8.9806 12.2711, -8.9795 12.2233, -8.9592 12.1917, -8.9319 12.1914, -8.7969 12.0063, -8.7797 11.9258, -8.8317 11.6617, -8.745 11.6336, -8.7031 11.6589, -8.64 11.4986, -8.5806 11.4692, -8.5339 11.4939, -8.5139 11.4303, -8.4597 11.4206, -8.3596 11.3714, -8.3672 11.2878, -8.4825 11.2847, -8.61 11.1272, -8.6744 11.0175, -8.6806 10.9664, -8.6656 10.9536, -8.5836 10.9728, -8.5111 11.0056, -8.4581 11.0508, -8.3508 11.0572, -8.2897 11.0078, -8.2875 10.8494, -8.3214 10.7608, -8.2689 10.5, -8.2153 10.4217, -8.1411 10.4239, -7.9806 10.335, -7.9403 10.2433, -8.0092 10.0994, -8.1097 10.0467, -8.1606 9.9442, -8.1569 9.9203, -8.1044 9.8672, -8.1019 9.8211, -8.1475 9.6206, -8.1436 9.5339, -8.1319 9.4969, -8.0514 9.3975, -7.9536 9.3919, -7.8753 9.3564, -7.9178 9.1944, -7.7328 9.0881, -7.7365 9.0725, -7.8106 9.0692, -7.91 9.0092, -7.9578 8.8133, -7.9497 8.7867, -7.9142 8.7672, -7.8753 8.7772, -7.7903 8.7542, -7.6775 8.625, -7.6756 8.4403, -7.6465 8.3784, -7.7483 8.3764, -7.7811 8.4508, -7.8192 8.4875, -7.9489 8.5017, -8.1981 8.4967, -8.2433 8.4427, -8.2289 8.2403, -8.1747 8.1978, -8.11 8.1744, -8.0681 8.1628, -8.0206 8.1797, -7.9468 8.0185, -8.0534 8.0328, -8.0569 7.9708, -8.12 7.8622, -8.0804 7.8054, -8.1825 7.6264, -8.1881 7.5694, -8.2167 7.5431, -8.2856 7.5825, -8.4031 7.6192, -8.4697 7.5613, -8.5558 7.6186, -8.5517 7.6917, -8.6606 7.695, -8.7106 7.6408, -8.7239 7.5658, -8.7092 7.5128, -8.7939 7.4053, -8.8436 7.2708, -8.9725 7.2517, -9.1069 7.1989, -9.0997 7.2372, -9.2411 7.3822, -9.325 7.4286, -9.4225 7.425, -9.4852 7.362, -9.4647 7.4311, -9.4172 7.4797, -9.3842 7.56, -9.3669 7.6111, -9.3772 7.6772, -9.3539 7.7424, -9.4372 7.9011, -9.4361 7.95, -9.4064 8.0211, -9.4628 8.1656, -9.4837 8.3469, -9.6625 8.4892, -9.7878 8.5122, -9.8458 8.4947, -9.8962 8.5028, -9.9656 8.475, -10.1697 8.5128, -10.2183 8.4775, -10.3264 8.5089, -10.39 8.4922, -10.4372 8.4019, -10.5353 8.3175, -10.6958 8.2986, -10.6939 8.3619, -10.6189 8.5461, -10.5764 8.5994, -10.5325 8.6208, -10.5028 8.7108, -10.5831 8.8244, -10.5917 8.8581, -10.6008 8.9567, -10.5715 9.0595, -10.7372 9.0833, -10.7236 9.1594, -10.6697 9.2281, -10.6567 9.3058, -10.8386 9.4797, -10.98 9.7275, -11.1131 9.8589, -11.1814 9.9858, -11.2144 9.9975, -11.8947 9.9961, -11.8978 9.9278, -12.1317 9.875, -12.2186 9.9097, -12.2353 9.9389, -12.4561 9.8883, -12.4929 9.8639, -12.5864 9.6581, -12.5841 9.6319, -12.6167 9.6061, -12.6806 9.4172, -12.8156 9.2878, -12.945 9.2825, -13.0014 9.1128, -13.1008 9.0442, -13.1872 9.0869, -13.3033 9.0361, -13.3272 9.0678, -13.2697 9.1397, -13.2728 9.2022, -13.3136 9.2056, -13.4119 9.2828, -13.5206 9.4572, -13.4931 9.5601, -13.54 9.4992, -13.6722 9.5633, -13.6028 9.7344)))'))
ON CONFLICT (id) DO NOTHING;

INSERT INTO pricing_rules (zone_id, job_type, vehicle_class, base_fare_cents, per_km_cents,
                           per_minute_cents, minimum_fare_cents, booking_fee_cents, surge_cap)
SELECT z.id, v.job_type::job_type, v.vehicle_class::vehicle_class, v.base, v.km, v.min, v.minimum, v.fee, v.cap
  FROM (VALUES ('00000000-0000-4000-8000-000000000002'::uuid), ('00000000-0000-4000-8000-000000000003'::uuid)) AS z(id)
 CROSS JOIN (VALUES
    ('ride',    'bike',     3000, 1500, 100,  5000,    0, 2.0),
    ('ride',    'economy', 10000, 4000, 300, 20000, 2000, 2.5),
    ('ride',    'comfort', 15000, 5500, 400, 30000, 2000, 2.5),
    ('ride',    'xl',      20000, 7000, 500, 40000, 2000, 2.5),
    ('package', 'bike',     5000, 1500, 100, 10000, 1000, 2.0),
    ('package', 'economy', 10000, 3500, 200, 20000, 1000, 2.0),
    ('package', 'van',     40000, 8000, 500, 80000, 2000, 2.0),
    ('food',    'bike',     5000, 1000,   0,  8000,    0, 2.0),
    ('food',    'economy',  8000, 1500,   0, 12000,    0, 2.0)
  ) AS v(job_type, vehicle_class, base, km, min, minimum, fee, cap)
ON CONFLICT (zone_id, job_type, vehicle_class) DO NOTHING;

INSERT INTO platform_settings (key, value) VALUES
  ('service_fee', '{"food_rate": 0.05, "food_min_cents": 2000}'),
  ('rewards',     '{"minor_per_point_earned": 1000, "minor_per_point_redeemed": 10, "min_redeem_points": 100}'),
  ('support',     '{"email": "support@swiftride.app", "phone": "+224 600 00 00 00"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

-- Demo data (no-op on a fresh database; scripts/bootstrap.js creates it in Conakry).
UPDATE users SET phone = '+224622000101' WHERE email = 'customer@demo.swiftride.app';
UPDATE users SET phone = '+224622000102' WHERE email = 'driver@demo.swiftride.app';
UPDATE users SET phone = '+224622000103' WHERE email = 'merchant@demo.swiftride.app';

UPDATE drivers d
   SET current_location = ST_SetSRID(ST_MakePoint(-13.7090, 9.5170), 4326)::geography,
       zone_id = '00000000-0000-4000-8000-000000000002', is_online = false
  FROM users u
 WHERE u.id = d.user_id AND u.email = 'driver@demo.swiftride.app';

UPDATE merchants m
   SET name = 'Chez Fatou', description = 'Guinean home cooking: rice and sauce, yassa, grilled fish',
       cuisines = '{Guinean,African}', phone = '+224622000103',
       address = 'Avenue de la République, Kaloum, Conakry',
       location = ST_SetSRID(ST_MakePoint(-13.7122, 9.5092), 4326)::geography,
       zone_id = '00000000-0000-4000-8000-000000000002', prep_time_min = 20
  FROM users u
 WHERE u.id = m.owner_user_id AND u.email = 'merchant@demo.swiftride.app';

UPDATE vehicles v SET model = 'Corolla', year = 2018, color = 'Yellow', plate_number = 'RC 1234 AB'
  FROM users u WHERE u.id = v.driver_id AND u.email = 'driver@demo.swiftride.app' AND v.plate_number = 'DEMO123';

-- Replace the demo menu with Guinean dishes, priced in GNF (past orders keep their own copies).
DELETE FROM menu_items i USING merchants m, users u
 WHERE i.merchant_id = m.id AND u.id = m.owner_user_id AND u.email = 'merchant@demo.swiftride.app';
DELETE FROM menu_categories c USING merchants m, users u
 WHERE c.merchant_id = m.id AND u.id = m.owner_user_id AND u.email = 'merchant@demo.swiftride.app';

WITH demo AS (
  SELECT m.id FROM merchants m JOIN users u ON u.id = m.owner_user_id WHERE u.email = 'merchant@demo.swiftride.app'
), cats AS (
  INSERT INTO menu_categories (merchant_id, name, sort_order)
  SELECT demo.id, c.name, c.ord FROM demo, (VALUES ('Mains', 0), ('Grills', 1), ('Drinks', 2)) AS c(name, ord)
  RETURNING id, merchant_id, name
)
INSERT INTO menu_items (merchant_id, category_id, name, description, price_cents, sort_order)
SELECT cats.merchant_id, cats.id, i.name, i.descr, i.price, i.ord
  FROM cats JOIN (VALUES
    ('Mains', 'Riz sauce arachide', 'White rice, peanut sauce with beef', 35000, 0),
    ('Mains', 'Poulet yassa', 'Marinated chicken, onions, lemon', 45000, 1),
    ('Mains', 'Fouti', 'Parboiled rice with vegetables and okra', 30000, 2),
    ('Grills', 'Poisson braisé', 'Whole grilled fish, alloco, chilli sauce', 60000, 0),
    ('Grills', 'Beef brochettes', 'Four skewers with fries', 40000, 1),
    ('Drinks', 'Bissap juice', '50 cl', 10000, 0),
    ('Drinks', 'Ginger juice', '50 cl', 10000, 1)
  ) AS i(cat, name, descr, price, ord) ON i.cat = cats.name;

UPDATE promo_codes SET max_discount_cents = 20000, min_order_cents = 0,
       description = '20% off your first trip or order (up to 20 000 GNF)'
 WHERE upper(code) = 'WELCOME20';

COMMIT;
