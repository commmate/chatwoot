export function validGuests(listing, guests) {
  return (
    Number.isInteger(guests) && guests >= 1 && guests <= listing.max_guests
  );
}

export function nightlyRate(listing, guests) {
  if (!validGuests(listing, guests)) return null;
  if (listing.pricing_mode === 'tiered') return listing.guest_rates[guests - 1];
  if (listing.pricing_mode === 'extra') {
    const extra = Math.max(0, guests - listing.included_guests);
    return listing.price_cents + extra * listing.extra_guest_cents;
  }
  return listing.price_cents;
}

export function startingRate(listing) {
  return listing.pricing_mode === 'tiered'
    ? listing.guest_rates.reduce((a, b) => Math.min(a, b))
    : listing.price_cents;
}
