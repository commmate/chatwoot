export const amount = cents => (cents == null ? '' : (cents / 100).toFixed(2));

export function toCents(value) {
  if (!value) return null;
  if (!/^[0-9]{1,8}([.,][0-9]{1,2})?$/.test(value)) return NaN;
  const [whole, fraction = ''] = value.split(/[.,]/);
  const cents = Number(whole + fraction.padEnd(2, '0'));
  return cents <= 2147483647 ? cents : NaN;
}

export function ratesFor(service) {
  const { pricing_mode, max_guests } = service;
  const extra = pricing_mode === 'extra';
  const tiered = pricing_mode === 'tiered';
  const price_cents = tiered ? null : toCents(service.price);
  const guest_rates = tiered
    ? service.tiers.slice(0, max_guests).map(toCents)
    : [];
  const extra_guest_cents = extra ? toCents(service.extraPrice) : null;
  const included_guests = extra ? service.included_guests : null;
  if (Number.isNaN(price_cents)) return null;
  if (
    tiered &&
    (!max_guests || guest_rates.filter(Number.isInteger).length !== max_guests)
  )
    return null;
  if (
    extra &&
    (price_cents === null ||
      !Number.isInteger(extra_guest_cents) ||
      !Number.isInteger(included_guests) ||
      included_guests < 1 ||
      included_guests > max_guests)
  )
    return null;
  return {
    pricing_mode,
    price_cents,
    guest_rates,
    included_guests,
    extra_guest_cents,
  };
}
