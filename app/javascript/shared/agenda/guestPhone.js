import parsePhoneNumber, {
  getCountries,
  getCountryCallingCode,
} from 'libphonenumber-js';
import { getActiveCountryCode } from 'shared/components/PhoneInput/helper';

const names = new Intl.DisplayNames(
  document.documentElement.lang || undefined,
  { type: 'region' }
);
export const regions = getCountries()
  .map(code => ({
    code,
    name: names.of(code),
    dial: '+' + getCountryCallingCode(code),
  }))
  .sort((a, b) => a.name.localeCompare(b.name));

export function defaultRegion(calendar) {
  const device = getActiveCountryCode();
  if (regions.some(region => region.code === device)) return device;
  return calendar?.currency === 'USD' ? 'US' : 'BR';
}

export function parseGuestPhone(input, region) {
  if (!/^\+?[\d\s().-]+$/.test(input)) return null;
  const phone = parsePhoneNumber(input, {
    defaultCountry: region,
    extract: false,
  });
  return phone?.isValid() ? phone : null;
}
