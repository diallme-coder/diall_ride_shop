// First-run accounts, created from environment variables (never hard-coded):
//   SUPERADMIN_EMAIL + SUPERADMIN_PASSWORD   → Super Admin
//   ADMIN_EMAIL + ADMIN_PASSWORD             → Admin            (optional)
//   MANAGER_EMAIL + MANAGER_PASSWORD         → Manager          (optional)
//   SEED_DEMO=true + DEMO_PASSWORD           → demo customer, approved driver and an open restaurant in Manhattan
//     (DEMO_CUSTOMER_PASSWORD / DEMO_DRIVER_PASSWORD / DEMO_MERCHANT_PASSWORD override DEMO_PASSWORD per account)
//
// A password from the environment is applied when the account is created, and again only when that
// environment value changes. A password changed later in the app is therefore kept across restarts.
import { createHash } from 'node:crypto';
import pg from 'pg';
import { hashPassword, verifyPassword } from '../src/lib/password.js';

const env = process.env;
const client = new pg.Client({
  connectionString: env.DATABASE_URL,
  ssl: env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
});

const FINGERPRINT_KEY = 'bootstrap_password_fingerprints';
let fingerprints = {};
const fingerprint = (email, password) => createHash('sha256').update(`${email.toLowerCase()}\n${password}`).digest('hex');

async function ensureUser({ role, fullName, email, phone, password, minLength = 8 }) {
  if (password.length < minLength) throw new Error(`Password for ${email} must be at least ${minLength} characters`);
  const key = email.toLowerCase();
  const fp = fingerprint(email, password);
  const existing = await client.query('SELECT id, password_hash FROM users WHERE lower(email) = lower($1)', [email]);
  if (existing.rows[0]) {
    const { id } = existing.rows[0];
    if (fingerprints[key] !== fp) {
      await client.query('UPDATE users SET password_hash = $2, role_key = $3, status = $4 WHERE id = $1', [id, await hashPassword(password), role, 'active']);
      await client.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [id]);
      fingerprints[key] = fp;
      console.log(`${role}: ${email} — password updated from environment`);
    } else {
      console.log(`${role}: ${email} — unchanged`);
    }
    return { id, created: false };
  }
  const { rows } = await client.query(
    'INSERT INTO users (role_key, full_name, email, phone, password_hash) VALUES ($1, $2, $3, $4, $5) RETURNING id, password_hash',
    [role, fullName, email, phone ?? null, await hashPassword(password)],
  );
  if (!(await verifyPassword(password, rows[0].password_hash))) throw new Error(`Password check failed for ${email}`);
  fingerprints[key] = fp;
  console.log(`${role}: ${email} — created`);
  return { id: rows[0].id, created: true };
}

await client.connect();
try {
  const stored = await client.query('SELECT value FROM platform_settings WHERE key = $1', [FINGERPRINT_KEY]);
  fingerprints = stored.rows[0]?.value ?? {};

  if (env.SUPERADMIN_EMAIL && env.SUPERADMIN_PASSWORD) {
    await ensureUser({ role: 'super_admin', fullName: 'Super Admin', email: env.SUPERADMIN_EMAIL, password: env.SUPERADMIN_PASSWORD, minLength: 12 });
  } else {
    console.log('SUPERADMIN_EMAIL / SUPERADMIN_PASSWORD not set; skipping super admin');
  }
  if (env.ADMIN_EMAIL && env.ADMIN_PASSWORD) {
    await ensureUser({ role: 'admin', fullName: 'Operations Admin', email: env.ADMIN_EMAIL, password: env.ADMIN_PASSWORD, minLength: 12 });
  }
  if (env.MANAGER_EMAIL && env.MANAGER_PASSWORD) {
    await ensureUser({ role: 'manager', fullName: 'Operations Manager', email: env.MANAGER_EMAIL, password: env.MANAGER_PASSWORD, minLength: 12 });
  }

  if (env.SEED_DEMO === 'true') {
    const demo = (specific) => specific || env.DEMO_PASSWORD;
    if (!demo(env.DEMO_CUSTOMER_PASSWORD) || !demo(env.DEMO_DRIVER_PASSWORD) || !demo(env.DEMO_MERCHANT_PASSWORD)) {
      throw new Error('SEED_DEMO needs DEMO_PASSWORD or the three DEMO_*_PASSWORD variables');
    }

    const customer = await ensureUser({ role: 'customer', fullName: 'Demo Customer', email: 'customer@demo.swiftride.app', phone: '+224622000101', password: demo(env.DEMO_CUSTOMER_PASSWORD) });
    await client.query('INSERT INTO reward_accounts (user_id) VALUES ($1) ON CONFLICT DO NOTHING', [customer.id]);

    const driver = await ensureUser({ role: 'driver', fullName: 'Demo Driver', email: 'driver@demo.swiftride.app', phone: '+224622000102', password: demo(env.DEMO_DRIVER_PASSWORD) });
    await client.query('INSERT INTO reward_accounts (user_id) VALUES ($1) ON CONFLICT DO NOTHING', [driver.id]);
    await client.query(
      `INSERT INTO drivers (user_id, zone_id, verification_status, reviewed_at, current_location, last_seen_at)
       VALUES ($1, '00000000-0000-4000-8000-000000000002', 'approved', now(), ST_SetSRID(ST_MakePoint(-13.7090, 9.5170), 4326)::geography, now())
       ON CONFLICT (user_id) DO NOTHING`,
      [driver.id],
    );
    if (driver.created) {
      await client.query(
        `INSERT INTO vehicles (driver_id, vehicle_class, make, model, year, color, plate_number)
         VALUES ($1, 'economy', 'Toyota', 'Corolla', 2018, 'Yellow', 'RC 1234 AB')`,
        [driver.id],
      );
      for (const doc of ['drivers_license', 'vehicle_registration', 'insurance', 'profile_photo']) {
        await client.query(
          `INSERT INTO driver_documents (driver_id, doc_type, file_url, status, reviewed_at)
           VALUES ($1, $2, 'https://example.com/demo-document.pdf', 'approved', now())`,
          [driver.id, doc],
        );
      }
    }

    const owner = await ensureUser({ role: 'merchant', fullName: 'Demo Restaurant Owner', email: 'merchant@demo.swiftride.app', phone: '+224622000103', password: demo(env.DEMO_MERCHANT_PASSWORD) });
    if (owner.created) {
      const { rows } = await client.query(
        `INSERT INTO merchants (owner_user_id, zone_id, name, description, cuisines, phone, address, location, status, is_open, prep_time_min)
         VALUES ($1, '00000000-0000-4000-8000-000000000002', 'Chez Fatou', 'Guinean home cooking: rice and sauce, yassa, grilled fish',
                 '{Guinean,African}', '+224622000103', 'Avenue de la République, Kaloum, Conakry',
                 ST_SetSRID(ST_MakePoint(-13.7122, 9.5092), 4326)::geography, 'approved', true, 20)
         RETURNING id`,
        [owner.id],
      );
      const merchantId = rows[0].id;
      await client.query(`INSERT INTO merchant_members (merchant_id, user_id, member_role) VALUES ($1, $2, 'owner')`, [merchantId, owner.id]);
      const menu = {
        // Prices in Guinean francs (GNF has no minor unit).
        Mains: [['Riz sauce arachide', 'White rice, peanut sauce with beef', 35000], ['Poulet yassa', 'Marinated chicken, onions, lemon', 45000], ['Fouti', 'Parboiled rice with vegetables and okra', 30000]],
        Grills: [['Poisson braisé', 'Whole grilled fish, alloco, chilli sauce', 60000], ['Beef brochettes', 'Four skewers with fries', 40000]],
        Drinks: [['Bissap juice', '50 cl', 10000], ['Ginger juice', '50 cl', 10000]],
      };
      let order = 0;
      for (const [category, items] of Object.entries(menu)) {
        const c = await client.query('INSERT INTO menu_categories (merchant_id, name, sort_order) VALUES ($1, $2, $3) RETURNING id', [merchantId, category, order++]);
        for (const [name, description, price] of items) {
          await client.query(
            'INSERT INTO menu_items (merchant_id, category_id, name, description, price_cents) VALUES ($1, $2, $3, $4, $5)',
            [merchantId, c.rows[0].id, name, description, price],
          );
        }
      }
    }

    await client.query(
      `INSERT INTO promo_codes (code, description, discount_type, discount_value, max_discount_cents, per_user_limit)
       VALUES ('WELCOME20', '20% off your first trip or order (up to 20 000 GNF)', 'percent', 20, 20000, 1)
       ON CONFLICT DO NOTHING`,
    );
    console.log('demo data ready (customer@ / driver@ / merchant@demo.swiftride.app)');
  }

  await client.query(
    `INSERT INTO platform_settings (key, value) VALUES ($1, $2)
     ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()`,
    [FINGERPRINT_KEY, fingerprints],
  );
} finally {
  await client.end();
}
