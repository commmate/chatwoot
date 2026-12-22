import AccountAPI from 'dashboard/api/account';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { frontendURL } from 'dashboard/helper/URLHelper';

// Direct links can open before the account store has loaded or after a switch changed.
export async function requireBookingFeature({ params, meta }) {
  const accountId = Number(params.accountId);
  if (!Number.isSafeInteger(accountId) || accountId <= 0)
    return frontendURL('login');

  const fallback = frontendURL(`accounts/${accountId}/dashboard`);
  try {
    const { data } = await AccountAPI.get(accountId);
    const { features = {} } = data;
    if (Number(data.id) !== accountId || !features[meta.featureFlag])
      return fallback;
    if (
      meta.featureFlag === FEATURE_FLAGS.BOOKING_MESSAGES &&
      !features[FEATURE_FLAGS.AUTOMATIONS]
    )
      return fallback;
    return true;
  } catch {
    return fallback;
  }
}
