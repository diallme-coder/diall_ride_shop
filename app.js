const products = [
  { id: 'avocados', name: 'Fresh avocados', description: 'Ripe & ready · 2 pack', category: 'Fresh', price: 4.50, emoji: '🥑', color: '#e7edda' },
  { id: 'coffee', name: 'Morning coffee', description: 'A better kind of brew · 250g', category: 'Pantry', price: 12.00, emoji: '☕', color: '#eee1d4' },
  { id: 'oranges', name: 'Sweet oranges', description: 'A little sunshine · 4 pack', category: 'Fresh', price: 5.00, emoji: '🍊', color: '#f8ead6' },
  { id: 'tote', name: 'Everyday tote', description: 'For all your good finds', category: 'Lifestyle', price: 18.00, emoji: '👜', color: '#e8e7dc' },
  { id: 'bread', name: 'Sourdough loaf', description: 'Golden & delicious · 1 loaf', category: 'Pantry', price: 7.50, emoji: '🍞', color: '#f3e7d8' },
  { id: 'flowers', name: 'Happy blooms', description: 'A little pick-me-up · 1 bunch', category: 'Lifestyle', price: 14.00, emoji: '💐', color: '#f4e3e3' },
  { id: 'strawberries', name: 'Strawberries', description: 'Sweet little things · 1 box', category: 'Fresh', price: 6.00, emoji: '🍓', color: '#f6e1dc' },
  { id: 'honey', name: 'Golden honey', description: 'Naturally sweet · 1 jar', category: 'Pantry', price: 9.00, emoji: '🍯', color: '#f2ead3' }
];

const money = value => `$${value.toFixed(2)}`;
const grid = document.querySelector('#product-grid');
const search = document.querySelector('#product-search');
const emptyProducts = document.querySelector('#empty-products');
const cartPanel = document.querySelector('#cart-panel');
const backdrop = document.querySelector('#cart-backdrop');
const cartItems = document.querySelector('#cart-items');
const checkout = document.querySelector('#checkout');
const checkoutMessage = document.querySelector('#checkout-message');
let category = 'All';
let cart = {};
let cartTrigger;

try {
  const saved = JSON.parse(localStorage.getItem('diall-cart') || '{}');
  if (saved && typeof saved === 'object' && !Array.isArray(saved)) {
    for (const product of products) {
      if (Number.isSafeInteger(saved[product.id]) && saved[product.id] > 0) {
        cart[product.id] = Math.min(saved[product.id], 99);
      }
    }
  }
} catch {
  cart = {};
}

function saveCart() {
  try {
    localStorage.setItem('diall-cart', JSON.stringify(cart));
  } catch {
    // The cart remains usable for this visit when storage is unavailable.
  }
}

function renderProducts() {
  const term = search.value.trim().toLowerCase();
  const visible = products.filter(product =>
    (category === 'All' || product.category === category) &&
    `${product.name} ${product.description} ${product.category}`.toLowerCase().includes(term)
  );
  grid.replaceChildren();
  emptyProducts.hidden = visible.length > 0;
  for (const product of visible) {
    const card = document.createElement('article');
    card.className = 'product-card';
    card.innerHTML = `<div class="product-image" style="background:${product.color}"><span class="product-emoji" aria-hidden="true">${product.emoji}</span></div>
      <div class="product-info"><span class="product-category">${product.category}</span><h3>${product.name}</h3><p>${product.description}</p>
      <div class="product-bottom"><strong>${money(product.price)}</strong><button class="add-button" type="button" aria-label="Add ${product.name} to cart">+</button></div></div>`;
    card.querySelector('button').addEventListener('click', () => updateCart(product.id, 1));
    grid.append(card);
  }
}

function updateCart(id, change) {
  const quantity = Math.min(99, (cart[id] || 0) + change);
  if (quantity > 0) cart[id] = quantity;
  else delete cart[id];
  checkoutMessage.textContent = '';
  saveCart();
  renderCart();
}

function renderCart() {
  const count = Object.values(cart).reduce((sum, quantity) => sum + quantity, 0);
  document.querySelectorAll('[data-cart-count]').forEach(element => { element.textContent = count; });
  cartItems.replaceChildren();
  let total = 0;
  for (const product of products) {
    const quantity = cart[product.id];
    if (!quantity) continue;
    total += product.price * quantity;
    const item = document.createElement('div');
    item.className = 'cart-item';
    item.innerHTML = `<span class="cart-item-icon" style="background:${product.color}" aria-hidden="true">${product.emoji}</span>
      <div class="cart-item-details"><strong>${product.name}</strong><small>${money(product.price)} each</small></div>
      <div class="quantity"><button type="button" aria-label="Remove one ${product.name}">−</button><span>${quantity}</span><button type="button" aria-label="Add one ${product.name}">+</button></div>`;
    const buttons = item.querySelectorAll('button');
    buttons[0].addEventListener('click', () => updateCart(product.id, -1));
    buttons[1].addEventListener('click', () => updateCart(product.id, 1));
    cartItems.append(item);
  }
  if (!count) {
    const message = document.createElement('p');
    message.className = 'cart-empty';
    message.textContent = 'Your cart is looking a little empty. Find something good in the shop.';
    cartItems.append(message);
  }
  document.querySelector('#cart-total').textContent = money(total);
  checkout.disabled = !count;
}

function openCart(event) {
  cartTrigger = event.currentTarget;
  backdrop.hidden = false;
  cartPanel.classList.add('open');
  cartPanel.setAttribute('aria-hidden', 'false');
  document.querySelector('#close-cart').focus();
}

function closeCart() {
  backdrop.hidden = true;
  cartPanel.classList.remove('open');
  cartPanel.setAttribute('aria-hidden', 'true');
  if (cartTrigger) cartTrigger.focus();
}

document.querySelectorAll('[data-open-cart]').forEach(button => button.addEventListener('click', openCart));
document.querySelector('#close-cart').addEventListener('click', closeCart);
backdrop.addEventListener('click', closeCart);
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && cartPanel.classList.contains('open')) closeCart();
});
checkout.addEventListener('click', () => {
  cart = {};
  saveCart();
  renderCart();
  checkoutMessage.textContent = 'Your demo order is complete! No payment was taken.';
});
document.querySelectorAll('.filter').forEach(button => {
  button.addEventListener('click', () => {
    category = button.dataset.category;
    document.querySelectorAll('.filter').forEach(filter => filter.classList.toggle('active', filter === button));
    renderProducts();
  });
});
search.addEventListener('input', renderProducts);

const rideForm = document.querySelector('#ride-form');
const rideResult = document.querySelector('#ride-result');
rideForm.addEventListener('submit', event => {
  event.preventDefault();
  const pickup = document.querySelector('#pickup').value.trim();
  const destination = document.querySelector('#destination').value.trim();
  if (!pickup || !destination) {
    rideResult.textContent = 'Please enter both a pickup location and destination.';
    return;
  }
  rideResult.replaceChildren();
  const details = document.createElement('p');
  details.textContent = `Demo ride from ${pickup} to ${destination}. Sample fare: $12–$16.`;
  const book = document.createElement('button');
  book.type = 'button';
  book.textContent = 'Confirm demo ride →';
  book.addEventListener('click', () => {
    details.textContent = `Demo ride confirmed from ${pickup} to ${destination}. No driver has been dispatched.`;
    book.remove();
  });
  rideResult.append(details, book);
});

renderProducts();
renderCart();
