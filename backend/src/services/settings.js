import { one } from '../db.js';

export const SETTING_DEFAULTS = Object.freeze({
  commission: { ride: 0.2, package: 0.2, food_delivery: 0.1 },
  service_fee: { food_rate: 0.05, food_min_cents: 2000 },
  dispatch: { search_radius_m: 5000, offer_timeout_s: 20, max_rounds: 5, batch_size: 3 },
  rewards: { minor_per_point_earned: 1000, minor_per_point_redeemed: 10, min_redeem_points: 100 },
  support: { email: 'support@swiftride.app', phone: '' },
});

const TTL_MS = 30_000;
const cache = new Map();

/** Platform setting merged over defaults, cached briefly. */
export async function getSetting(key) {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < TTL_MS) return hit.value;
  const row = await one('SELECT value FROM platform_settings WHERE key = $1', [key]);
  const value = { ...(SETTING_DEFAULTS[key] ?? {}), ...(row?.value ?? {}) };
  cache.set(key, { value, at: Date.now() });
  return value;
}

export function clearSettingsCache() {
  cache.clear();
}
