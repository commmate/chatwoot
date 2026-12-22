import { formatCurrencyAmount } from 'dashboard/constants/billing';
import { nightlyRate } from './stayPricing';

export const money = (cents, currency) =>
  formatCurrencyAmount(cents / 100, currency);

export function displayDuration(totalMinutes, locale) {
  const lang = locale.replace('_', '-');
  const unitLabel = (value, unit) =>
    new Intl.NumberFormat(lang, {
      style: 'unit',
      unit,
      unitDisplay: 'long',
    }).format(value);
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  if (!hours) return unitLabel(minutes, 'minute');
  if (!minutes) return unitLabel(hours, 'hour');
  return new Intl.ListFormat(lang).format([
    unitLabel(hours, 'hour'),
    unitLabel(minutes, 'minute'),
  ]);
}

export function plusDays(day, offset) {
  const date = new Date(day);
  date.setUTCDate(date.getUTCDate() + offset);
  return date.toISOString().slice(0, 10);
}

export function agendaDates(locale) {
  const lang = () => locale.value?.replace('_', '-');
  const displayDay = (day, format = { dateStyle: 'medium' }) =>
    new Date(day).toLocaleDateString(lang(), { ...format, timeZone: 'UTC' });

  const displayTime = (instant, timeZone, withDate = false) =>
    new Date(instant).toLocaleString(lang(), {
      timeZone,
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
      ...(withDate && { weekday: 'short', day: 'numeric', month: 'short' }),
    });

  const displayStay = ({ arrival, departure }) => ({
    arrival: displayDay(arrival),
    departure: displayDay(departure),
  });
  return { displayDay, displayTime, displayStay };
}

export function summarize(
  items,
  currency,
  stay = null,
  guests = '',
  applied = null
) {
  const sum = key => items.reduce((total, item) => total + (item[key] ?? 0), 0);
  const listing = items[0]?.stay ? items[0] : null;
  const rate = listing ? nightlyRate(listing, guests) : null;
  const subtotal = listing
    ? (rate ?? 0) * (stay?.nights || 0)
    : sum('price_cents');
  const coupon = subtotal && applied?.coupon ? applied.coupon : null;
  const discount = coupon
    ? Math.floor((subtotal * applied.percentage + 50) / 100)
    : 0;
  return {
    items,
    currency,
    duration: listing ? null : sum('duration'),
    ...stay,
    ...(listing && {
      guest_count: guests,
      nightly_cents: rate,
      rate_version: listing.rate_version,
    }),
    coupon,
    percentage: coupon ? applied.percentage : null,
    subtotal_cents: subtotal,
    discount_cents: discount,
    total_cents: subtotal - discount,
  };
}

export function errorMessage(error, t) {
  if (error.response?.data?.error === 'occupied') return t('AGENDA.OCCUPIED');
  if (error.response?.data?.error === 'invalid_slug')
    return t('AGENDA.INVALID_SLUG');
  if (error.response?.data?.error === 'invalid_coupon')
    return t('AGENDA.INVALID_COUPON');
  const messages = {
    403: t('AGENDA.CAPTCHA'),
    404: t('AGENDA.UNAVAILABLE'),
    409: t('AGENDA.CONFLICT'),
    422: t('AGENDA.INVALID'),
    429: t('AGENDA.LIMITED'),
    503: t('AGENDA.CAPTCHA_UNAVAILABLE'),
  };
  return messages[error.response?.status] || t('AGENDA.ERROR');
}

export const kindLabels = t => ({
  event: t('AGENDA.EVENT'),
  meeting: t('AGENDA.MEETING'),
  appointment: t('AGENDA.APPOINTMENT'),
});
