import { beforeEach, describe, expect, it, vi } from 'vitest';
import AccountAPI from 'dashboard/api/account';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { requireBookingFeature } from './bookingAccess';

vi.mock('dashboard/api/account', () => ({ default: { get: vi.fn() } }));

const { AGENDA, BOOKING_MESSAGES, AUTOMATIONS } = FEATURE_FLAGS;
const open = (featureFlag = AGENDA) =>
  requireBookingFeature({ params: { accountId: '8' }, meta: { featureFlag } });
const account = (features, id = 8) =>
  AccountAPI.get.mockResolvedValue({ data: { id, features } });

describe('booking direct links', () => {
  beforeEach(() => vi.resetAllMocks());

  it('checks the target account again when access changes', async () => {
    account({ [AGENDA]: true });
    expect(await open()).toBe(true);
    account({});
    expect(await open()).toBe('/app/accounts/8/dashboard');
    account({ [AGENDA]: true }, 9);
    expect(await open()).toBe('/app/accounts/8/dashboard');
  });

  it('requires the messaging switch and automation for the separate library', async () => {
    account({ [BOOKING_MESSAGES]: true });
    expect(await open(BOOKING_MESSAGES)).toBe('/app/accounts/8/dashboard');
    account({ [BOOKING_MESSAGES]: true, [AUTOMATIONS]: true });
    expect(await open(BOOKING_MESSAGES)).toBe(true);
  });

  it('fails closed when the account is unavailable', async () => {
    AccountAPI.get.mockRejectedValue(new Error('offline'));
    expect(await open()).toBe('/app/accounts/8/dashboard');
  });
});
