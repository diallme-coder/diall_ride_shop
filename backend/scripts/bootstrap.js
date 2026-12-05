// First-run accounts, created from environment variables (never hard-coded):
//   SUPERADMIN_EMAIL + SUPERADMIN_PASSWORD  → the first Super Admin (skipped if the email exists)
//   SEED_DEMO=true + DEMO_PASSWORD          → demo customer, approved driver and an open restaurant in Manhattan
import pg from 'pg';
import { hashPassword } from '../src/lib/password.js';

const env = process.env;
const client = new pg.Client({
  connectionString: env.DATABASE_URL,
  ssl: env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
});

async function ensureUser({ role, fullName, email, phone, password }) {
  const existing = await client.query('SELECT id FROM users WHERE lower(email) = lower($1)', [email]);
  if (existing.rows[0]) return { id: existing.rows[0].id, created: false };
  const { rows } = await client.query(
    'INSERT INTO users (role_key, full_name, email, phone, password_hash) VALUES ($1, $2, $3, $4, $5) RETURNING id',
    [role, fullName, email, phone ?? null, await hashPassword(password)],
  );
  return { id: rows[0].id, created: true };
}

await client.connect();
try {
  if (env.SUPERADMIN_EMAIL && env.SUPERADMIN_PASSWORD) {
    if (env.SUPERADMIN_PASSWORD.length < 12) throw new Error('SUPERADMIN_PASSWORD must be at least 12 characters');
    const sa = await ensureUser({ role: 'super_admin', fullName: 'Super Admin', email: env.SUPERADMIN_EMAIL, password: env.SUPERADMIN_PASSWORD });
    console.log(sa.created ? `created super admin ${env.SUPERADMIN_EMAIL}` : 'super admin already exists');
  } else {
    console.log('SUPERADMIN_EMAIL / SUPERADMIN_PASSWORD not set; skipping super admin');
  }

  if (env.SEED_DEMO === 'true') {
    if (!env.DEMO_PASSWORD || env.DEMO_PASSWORD.length < 8) throw new Error('SEED_DEMO needs DEMO_PASSWORD (8+ characters)');
    const password = env.DEMO_PASSWORD;

    const customer = await ensureUser({ role: 'customer', fullName: 'Demo Customer', email: 'customer@demo.swiftride.app', phone: '+12125550101', password });
    await client.query('INSERT INTO reward_accounts (user_id) VALUES ($1) ON CONFLICT DO NOTHING', [customer.id]);

    const driver = await ensureUser({ role: 'driver', fullName: 'Demo Driver', email: 'driver@demo.swiftride.app', phone: '+12125550102', password });
    await client.query(
      `INSERT INTO drivers (user_id, verification_status, reviewed_at, current_location, last_seen_at)
       VALUES ($1, 'approved', now(), ST_SetSRID(ST_MakePoint(-73.9855, 40.7580), 4326)::geography, now())
       ON CONFLICT (user_id) DO NOTHING`,
      [driver.id],
    );
    if (driver.created) {
      await client.query(
        `INSERT INTO vehicles (driver_id, vehicle_class, make, model, year, color, plate_number)
         VALUES ($1, 'economy', 'Toyota', 'Camry', 2022, 'Black', 'DEMO123')`,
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

    const owner = await ensureUser({ role: 'merchant', fullName: 'Demo Restaurant Owner', email: 'merchant@demo.swiftride.app', phone: '+12125550103', password });
    if (owner.created) {
      const { rows } = await client.query(
        `INSERT INTO merchants (owner_user_id, zone_id, name, description, cuisines, phone, address, location, status, is_open, prep_time_min)
         VALUES ($1, '00000000-0000-4000-8000-000000000001', 'Midtown Kitchen', 'Burgers, bowls and fresh salads',
                 '{American,Healthy}', '+12125550103', '250 W 43rd St, New York, NY',
                 ST_SetSRID(ST_MakePoint(-73.9880, 40.7570), 4326)::geography, 'approved', true, 15)
         RETURNING id`,
        [owner.id],
      );
      const merchantId = rows[0].id;
      await client.query(`INSERT INTO merchant_members (merchant_id, user_id, member_role) VALUES ($1, $2, 'owner')`, [merchantId, owner.id]);
      const menu = {
        Burgers: [['Classic Smash Burger', 'Double patty, cheddar, house sauce', 1295], ['Veggie Burger', 'Black bean patty, avocado', 1195]],
        Bowls: [['Chicken Rice Bowl', 'Grilled chicken, jasmine rice, greens', 1395], ['Salmon Poke Bowl', 'Salmon, edamame, sesame', 1595]],
        Sides: [['Fries', 'Sea salt', 495], ['Lemonade', 'Fresh squeezed', 395]],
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
       VALUES ('WELCOME20', '20% off your first trip or order (up to $10)', 'percent', 20, 1000, 1)
       ON CONFLICT DO NOTHING`,
    );
    console.log('demo data ready (customer@ / driver@ / merchant@demo.swiftride.app)');
  }
} finally {
  await client.end();
}
