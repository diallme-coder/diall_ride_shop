// End-to-end smoke test against a running SwiftRide API (no secrets needed).
//   API_URL=https://swiftride-api-xxxx.onrender.com node scripts/smoke.js
// Creates throwaway accounts under @smoke.swiftride.test, exercises every service, then cancels what it booked.
// Socket.IO is checked when the optional `socket.io-client` package is installed.
import assert from 'node:assert/strict';
import { formatMoney as gnf } from '../src/domain/money.js';

const BASE = (process.env.API_URL ?? 'http://localhost:4000').replace(/\/$/, '');
const stamp = Date.now();
const results = [];

async function call(method, path, { token, body, expect = 200 } = {}) {
  const res = await fetch(`${BASE}/api/v1${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (res.status !== expect) throw new Error(`${method} ${path} → ${res.status} (expected ${expect}): ${text.slice(0, 300)}`);
  return data;
}

async function step(name, fn) {
  try {
    const note = await fn();
    results.push(['PASS', name, note ?? '']);
  } catch (err) {
    results.push(['FAIL', name, err.message]);
  }
}

// SwiftRide operates in Guinea only.
const kaloum = { lat: 9.5092, lng: -13.7122, address: 'Kaloum, Conakry' };
const kipe = { lat: 9.6000, lng: -13.6300, address: 'Kipé, Ratoma, Conakry' };
const kindia = { lat: 10.0570, lng: -12.8640, address: 'Kindia' };
const freetown = { lat: 8.4840, lng: -13.2340, address: 'Freetown, Sierra Leone' };
const inGuinea = (p) => p.lat > 7.1 && p.lat < 12.7 && p.lng > -15.1 && p.lng < -7.6;
const ctx = {};

await step('health', async () => {
  const r = await fetch(`${BASE}/health`).then((x) => x.json());
  assert.equal(r.status, 'ok');
  return `db ${r.db}`;
});

await step('register customer', async () => {
  const s = await call('POST', '/auth/register', {
    expect: 201,
    body: { fullName: 'Smoke Customer', email: `customer-${stamp}@smoke.swiftride.test`, password: 'smoke-pass-123', role: 'customer' },
  });
  ctx.customer = s;
  assert.ok(s.permissions.includes('jobs.create'));
});

await step('cannot self-register as admin', async () => {
  await call('POST', '/auth/register', { expect: 400, body: { fullName: 'Nope', email: `x-${stamp}@smoke.swiftride.test`, password: 'smoke-pass-123', role: 'admin' } });
});

await step('wrong password is rejected', async () => {
  await call('POST', '/auth/login', { expect: 401, body: { identifier: `customer-${stamp}@smoke.swiftride.test`, password: 'wrong-password' } });
});

await step('GET /me', async () => {
  const me = await call('GET', '/me', { token: ctx.customer.accessToken });
  assert.equal(me.user.role, 'customer');
  return `points ${me.rewards?.points}`;
});

await step('customer is blocked from admin', async () => {
  await call('GET', '/admin/overview', { token: ctx.customer.accessToken, expect: 403 });
});

await step('restaurants near Kaloum', async () => {
  const r = await call('GET', '/merchants?lat=9.5092&lng=-13.7122', { token: ctx.customer.accessToken });
  assert.ok(r.items.length > 0, 'expected the demo restaurant');
  ctx.merchant = r.items[0];
  return `${r.items.length} store(s), first: ${ctx.merchant.name} (${ctx.merchant.distanceM} m)`;
});

await step('menu', async () => {
  const m = await call('GET', `/merchants/${ctx.merchant.id}`, { token: ctx.customer.accessToken });
  ctx.item = m.menu[0].items[0];
  return `${m.menu.length} categories, first item ${ctx.item.name} ${gnf(ctx.item.priceCents)}`;
});

await step('address search (Kipé) stays in Guinea', async () => {
  const r = await call('GET', '/maps/autocomplete?q=Kip%C3%A9%20Conakry&lat=9.5092&lng=-13.7122', { token: ctx.customer.accessToken });
  assert.ok(r.items.length > 0, 'no suggestions');
  const place = await call('GET', `/maps/place/${encodeURIComponent(r.items[0].placeId)}`, { token: ctx.customer.accessToken });
  assert.ok(Number.isFinite(place.lat) && Number.isFinite(place.lng));
  assert.ok(inGuinea(place), `suggestion outside Guinea: ${place.address}`);
  return `${r.items.length} suggestions; first: ${place.address} (${place.lat.toFixed(4)}, ${place.lng.toFixed(4)})`;
});

await step('reverse geocode a pin', async () => {
  const r = await call('GET', '/maps/reverse?lat=9.5092&lng=-13.7122', { token: ctx.customer.accessToken });
  assert.ok(!r.address.startsWith('Pinned location'), `no street address: ${r.address}`);
  return r.address;
});

await step('ride quote', async () => {
  const q = await call('POST', '/quotes', { token: ctx.customer.accessToken, body: { type: 'ride', pickup: kaloum, dropoff: kipe } });
  assert.ok(q.options.length >= 1);
  assert.notEqual(q.route.source, 'estimate', 'expected a real driving route (Google or OSRM)');
  assert.ok(q.route.polyline, 'expected a route line to draw');
  const economy = q.options.find((o) => o.vehicleClass === 'economy');
  assert.ok(economy && economy.totalCents >= 20000 && economy.totalCents <= 150000, `economy fare looks wrong: ${economy?.totalCents}`);
  assert.ok(q.options.some((o) => o.vehicleClass === 'bike'), 'expected a Moto option');
  ctx.rideQuote = q;
  return `${q.route.distanceM} m via ${q.route.source}; ${q.options.map((o) => `${o.vehicleClass} ${gnf(o.totalCents, o.currency ?? q.currency)}`).join(', ')}`;
});

await step('upcountry trip (Conakry → Kindia) is quoted', async () => {
  const q = await call('POST', '/quotes', { token: ctx.customer.accessToken, body: { type: 'ride', pickup: kipe, dropoff: kindia } });
  return `${Math.round(q.route.distanceM / 1000)} km, economy ${gnf(q.options.find((o) => o.vehicleClass === 'economy')?.totalCents ?? 0)}`;
});

await step('outside Guinea is refused', async () => {
  await call('POST', '/quotes', { token: ctx.customer.accessToken, expect: 422, body: { type: 'ride', pickup: kaloum, dropoff: freetown } });
  await call('POST', '/quotes', { token: ctx.customer.accessToken, expect: 422, body: { type: 'ride', pickup: { lat: 40.758, lng: -73.9855, address: 'New York' }, dropoff: kipe } });
});

await step('promo WELCOME20', async () => {
  const r = await call('POST', '/promos/validate', { token: ctx.customer.accessToken, body: { code: 'welcome20', type: 'ride', subtotalCents: 150000 } });
  assert.equal(r.ok, true);
  assert.equal(r.discountCents, 20000, 'expected the 20 000 GNF cap');
  return `discount ${gnf(r.discountCents)}`;
});

await step('book ride (with promo) → searching', async () => {
  const job = await call('POST', '/jobs', {
    token: ctx.customer.accessToken, expect: 201,
    body: { type: 'ride', pickup: kaloum, dropoff: kipe, vehicleClass: 'economy', promoCode: 'WELCOME20' },
  });
  ctx.ride = job;
  assert.equal(job.status, 'searching');
  assert.ok(job.fare.discountCents > 0);
  return `${job.code} ${gnf(job.fare.estimateCents)} − ${gnf(job.fare.discountCents)}`;
});

await step('second ride while one is active is refused', async () => {
  await call('POST', '/jobs', { token: ctx.customer.accessToken, expect: 409, body: { type: 'ride', pickup: kaloum, dropoff: kipe, vehicleClass: 'economy' } });
});

await step('live socket: job:subscribe', async () => {
  let io;
  try {
    ({ io } = await import('socket.io-client'));
  } catch {
    return 'skipped (socket.io-client not installed)';
  }
  const socket = io(BASE, { transports: ['websocket'], auth: { token: ctx.customer.accessToken } });
  try {
    await new Promise((resolve, reject) => {
      socket.on('connect', resolve);
      socket.on('connect_error', reject);
      setTimeout(() => reject(new Error('socket connect timeout')), 10000);
    });
    const ack = await socket.timeout(8000).emitWithAck('job:subscribe', { jobId: ctx.ride.id });
    assert.equal(ack.ok, true, JSON.stringify(ack));
    const updated = new Promise((resolve) => socket.on('job:updated', resolve));
    await call('POST', `/jobs/${ctx.ride.id}/cancel`, { token: ctx.customer.accessToken, body: { reason: 'Smoke test' } });
    const evt = await Promise.race([updated, new Promise((_, rej) => setTimeout(() => rej(new Error('no job:updated event')), 8000))]);
    assert.equal(evt.status, 'cancelled');
    ctx.rideCancelled = true;
    return 'subscribed and received job:updated (cancelled)';
  } finally {
    socket.close();
  }
});

await step('track + cancel ride', async () => {
  const t = await call('GET', `/jobs/${ctx.ride.id}/track`, { token: ctx.customer.accessToken });
  if (!ctx.rideCancelled) await call('POST', `/jobs/${ctx.ride.id}/cancel`, { token: ctx.customer.accessToken, body: { reason: 'Smoke test' } });
  const j = await call('GET', `/jobs/${ctx.ride.id}`, { token: ctx.customer.accessToken });
  assert.equal(j.status, 'cancelled');
  const events = await call('GET', `/jobs/${ctx.ride.id}/events`, { token: ctx.customer.accessToken });
  return `track status was ${t.status}; ${events.items.length} timeline events`;
});

await step('promo use returned after cancel', async () => {
  const r = await call('POST', '/promos/validate', { token: ctx.customer.accessToken, body: { code: 'WELCOME20', type: 'ride', subtotalCents: 30000 } });
  assert.equal(r.ok, true, r.reason);
});

await step('food quote + order → pending_merchant → cancel', async () => {
  const food = { merchantId: ctx.merchant.id, items: [{ menuItemId: ctx.item.id, quantity: 2 }] };
  const q = await call('POST', '/quotes', { token: ctx.customer.accessToken, body: { type: 'food', dropoff: kipe, food } });
  const b = q.options[0].breakdown;
  assert.equal(b.subtotalCents, ctx.item.priceCents * 2);
  const job = await call('POST', '/jobs', { token: ctx.customer.accessToken, expect: 201, body: { type: 'food', dropoff: kipe, food } });
  assert.equal(job.status, 'pending_merchant');
  await call('POST', `/jobs/${job.id}/cancel`, { token: ctx.customer.accessToken, body: { reason: 'Smoke test' } });
  return `subtotal ${gnf(b.subtotalCents)} + delivery ${gnf(b.deliveryFeeCents)} + service ${gnf(b.serviceFeeCents)}`;
});

await step('package → PIN shown to sender → cancel', async () => {
  const job = await call('POST', '/jobs', {
    token: ctx.customer.accessToken, expect: 201,
    body: {
      type: 'package', pickup: kaloum, dropoff: kipe, vehicleClass: 'bike',
      package: { recipientName: 'Smoke Recipient', recipientPhone: '+1 212 555 0199', size: 'small' },
    },
  });
  assert.match(job.package.deliveryPin, /^\d{4}$/);
  await call('POST', `/jobs/${job.id}/cancel`, { token: ctx.customer.accessToken, body: { reason: 'Smoke test' } });
  return `${job.code} PIN issued`;
});

await step('rewards', async () => {
  const r = await call('GET', '/rewards', { token: ctx.customer.accessToken });
  return `${r.tier}, ${r.points} pts`;
});

await step('driver sign-up is gated by verification', async () => {
  const d = await call('POST', '/auth/register', {
    expect: 201,
    body: { fullName: 'Smoke Driver', email: `driver-${stamp}@smoke.swiftride.test`, password: 'smoke-pass-123', role: 'driver' },
  });
  await call('PATCH', '/driver/availability', { token: d.accessToken, expect: 403, body: { online: true, lat: 9.51, lng: -13.71 } });
  await call('PUT', '/driver/vehicle', { token: d.accessToken, body: { vehicleClass: 'economy', make: 'Toyota', model: 'Prius', plateNumber: `RC ${String(stamp).slice(-4)} SM` } });
  const p = await call('POST', '/driver/documents', { token: d.accessToken, expect: 201, body: { docType: 'drivers_license', fileUrl: 'https://example.com/license.pdf' } });
  await call('POST', '/jobs', { token: d.accessToken, expect: 403, body: { type: 'ride', pickup: kaloum, dropoff: kipe, vehicleClass: 'economy' } });
  return `status ${p.verificationStatus}; missing ${p.missingDocuments.join(', ')}`;
});

await step('refresh token rotation + reuse detection', async () => {
  const first = ctx.customer.refreshToken;
  const next = await call('POST', '/auth/refresh', { body: { refreshToken: first } });
  await call('POST', '/auth/refresh', { expect: 401, body: { refreshToken: first } });
  await call('POST', '/auth/refresh', { expect: 401, body: { refreshToken: next.refreshToken } }); // whole family revoked
});

await step('change password', async () => {
  const s = await call('POST', '/auth/login', { body: { identifier: `customer-${stamp}@smoke.swiftride.test`, password: 'smoke-pass-123' } });
  await call('POST', '/me/password', { token: s.accessToken, expect: 422, body: { currentPassword: 'nope', newPassword: 'another-pass-456' } });
  await call('POST', '/me/password', { token: s.accessToken, body: { currentPassword: 'smoke-pass-123', newPassword: 'another-pass-456' } });
  await call('POST', '/auth/login', { body: { identifier: `customer-${stamp}@smoke.swiftride.test`, password: 'another-pass-456' } });
});

for (const [status, name, note] of results) console.log(`${status === 'PASS' ? '✔' : '✘'} ${name}${note ? ` — ${note}` : ''}`);
const failed = results.filter((r) => r[0] === 'FAIL').length;
console.log(`\n${results.length - failed}/${results.length} passed against ${BASE}`);
process.exit(failed ? 1 : 0);
