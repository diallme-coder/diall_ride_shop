export const userDto = (u) => ({
  id: u.id,
  role: u.role_key,
  fullName: u.full_name,
  email: u.email,
  phone: u.phone,
  avatarUrl: u.avatar_url,
  themePref: u.theme_pref,
  status: u.status,
  createdAt: u.created_at,
});

export const merchantDto = (m) => ({
  id: m.id,
  name: m.name,
  description: m.description,
  cuisines: m.cuisines,
  phone: m.phone,
  address: m.address,
  lat: m.lat,
  lng: m.lng,
  logoUrl: m.logo_url,
  coverUrl: m.cover_url,
  status: m.status,
  isOpen: m.is_open,
  prepTimeMin: m.prep_time_min,
  commissionRate: m.commission_rate,
  rating: m.rating_avg,
  ratingCount: m.rating_count,
  distanceM: m.distance_m,
});

export const menuItemDto = (i) => ({
  id: i.id,
  categoryId: i.category_id,
  name: i.name,
  description: i.description,
  priceCents: i.price_cents,
  imageUrl: i.image_url,
  isAvailable: i.is_available,
  sortOrder: i.sort_order,
});
