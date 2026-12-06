// Amounts are stored as integers in the currency's minor unit. GNF has no minor unit,
// so a GNF amount is whole francs; USD amounts are cents.
const EXPONENT = { GNF: 0, XOF: 0, JPY: 0 };

export function minorExponent(currency) {
  return EXPONENT[String(currency ?? '').toUpperCase()] ?? 2;
}

/** "25 000 GNF", "$10.00". Thousands are grouped with a space, as in Guinea. */
export function formatMoney(amount, currency = 'GNF') {
  const code = String(currency).toUpperCase();
  const exp = minorExponent(code);
  const value = amount / 10 ** exp;
  if (code === 'USD') return `$${value.toFixed(2)}`;
  const [int, frac] = Math.abs(value).toFixed(exp).split('.');
  const grouped = int.replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
  return `${value < 0 ? '-' : ''}${grouped}${frac ? `,${frac}` : ''} ${code}`;
}
