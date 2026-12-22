import { config, mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/agenda.json';
import api from 'dashboard/api/agenda';
import AgendaSettings from './AgendaSettings.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/agenda', () => ({ default: { save: vi.fn() } }));

const originalPlugins = config.global.plugins;
const calendar = {
  member_id: 1,
  providers: [{ id: 1, name: 'Bia' }],
  currency: 'BRL',
  time_zone: 'America/Sao_Paulo',
  services: [],
};

describe('Agenda service pricing', () => {
  let wrapper;

  beforeEach(() => {
    config.global.plugins = [
      createI18n({ legacy: false, locale: 'en', messages: { en } }),
    ];
    wrapper = mount(AgendaSettings, {
      props: { section: 'SERVICES', heading: 'Services', calendar },
      global: { stubs: { Button: true, RouterLink: RouterLinkStub } },
    });
  });

  afterEach(() => {
    wrapper.unmount();
    config.global.plugins = originalPlugins;
    vi.clearAllMocks();
  });

  it('offers calendar imports only for stay services', async () => {
    await wrapper.setProps({
      calendar: {
        ...calendar,
        services: [
          {
            id: 7,
            name: 'Studio',
            stay: true,
            max_guests: 2,
            check_in: '15:00',
            check_out: '11:00',
            price_cents: 21000,
          },
          {
            id: 8,
            name: 'Call',
            duration: 30,
            provider_ids: [],
            price_cents: null,
          },
        ],
      },
    });
    const links = wrapper.findAllComponents(RouterLinkStub);
    expect(links).toHaveLength(1);
    expect(links[0].props('to')).toEqual({ query: { property: 7 } });
  });

  it('saves only business hours from Agenda settings', async () => {
    await wrapper.setProps({
      section: 'HOURS',
      heading: 'Business opening hours',
    });
    expect(wrapper.find('select').exists()).toBe(false);
    await wrapper.get('input[type=checkbox]').setValue(false);
    await wrapper.get('button-stub').trigger('click');
    await wrapper.get('form').trigger('submit');
    expect(api.save).toHaveBeenCalledWith(
      'business_hours',
      {
        unrestricted: false,
        shifts: [{ weekday: 1, opens_at: '09:00', closes_at: '17:00' }],
      },
      'put'
    );
  });

  it('saves a stay as local check-in and checkout with exact nightly cents', async () => {
    await wrapper.get('button-stub').trigger('click');
    await wrapper.get('input[maxlength="80"]').setValue('Seaview');
    await wrapper.get('select').setValue('true');
    const hours = wrapper.findAll('input[type="time"]');
    await hours[0].setValue('16:30');
    await hours[1].setValue('10:00');
    await wrapper.get('input[inputmode="decimal"]').setValue('380,50');
    const capacity = wrapper.get('input[type=number]');
    await capacity.setValue('2.5');
    await wrapper.get('form').trigger('submit');
    expect(api.save).not.toHaveBeenCalled();
    await capacity.setValue('4');
    await wrapper.get('input[type=checkbox]').setValue(false);
    await wrapper.get('form').trigger('submit');
    await flushPromises();
    expect(api.save).toHaveBeenCalledWith(
      'services',
      {
        name: 'Seaview',
        active: false,
        stay: true,
        max_guests: 4,
        check_in: '16:30',
        check_out: '10:00',
        price_cents: 38050,
        pricing_mode: 'flat',
        included_guests: null,
        extra_guest_cents: null,
        guest_rates: [],
      },
      'post'
    );
  });

  it('requires capacity before publication and defaults only the included allowance to one', async () => {
    await wrapper.get('button-stub').trigger('click');
    await wrapper.get('input[maxlength="80"]').setValue('Cottage');
    await wrapper.get('select').setValue('true');
    await wrapper.get('form').trigger('submit');
    expect(api.save).not.toHaveBeenCalled();
    await wrapper.get('input[type=number]').setValue(4);
    await wrapper.findAll('select')[1].setValue('extra');
    const included = wrapper.findAll('input[type=number]')[1];
    expect(included.element.value).toBe('1');
    await included.setValue('2');
    const rates = wrapper.findAll('input[inputmode=decimal]');
    await rates[0].setValue('380,50');
    await rates[1].setValue('65');
    expect(wrapper.text()).toContain('510,50');
    await wrapper.get('form').trigger('submit');
    expect(api.save).toHaveBeenCalledWith(
      'services',
      expect.objectContaining({
        included_guests: 2,
        extra_guest_cents: 6500,
        price_cents: 38050,
        pricing_mode: 'extra',
      }),
      'post'
    );
  });

  it('requires a whole-party rate per size including an explicit zero', async () => {
    await wrapper.get('button-stub').trigger('click');
    await wrapper.get('input[maxlength="80"]').setValue('Chalet');
    await wrapper.get('select').setValue('true');
    await wrapper.get('input[type=number]').setValue(2);
    await wrapper.findAll('select')[1].setValue('tiered');
    const rates = wrapper.findAll('input[inputmode=decimal]');
    await rates[1].setValue('395,05');
    await wrapper.get('form').trigger('submit');
    expect(api.save).not.toHaveBeenCalled();
    await rates[0].setValue('0');
    await wrapper.get('form').trigger('submit');
    expect(api.save).toHaveBeenCalledWith(
      'services',
      expect.objectContaining({
        guest_rates: [0, 39505],
        price_cents: null,
        pricing_mode: 'tiered',
      }),
      'post'
    );
  });

  it.each([
    ['27,90', 2790],
    ['0.29', 29],
    ['0', 0],
    ['', null],
  ])(
    'saves %s as integer cents without sending assignments',
    async (value, cents) => {
      await wrapper.get('button-stub').trigger('click');
      await wrapper.get('input[maxlength="80"]').setValue('Gel polish');
      await wrapper.get('input[inputmode="decimal"]').setValue(value);

      await wrapper.get('form').trigger('submit');
      await flushPromises();
      expect(api.save).toHaveBeenCalledWith(
        'services',
        {
          name: 'Gel polish',
          active: true,
          duration: 30,
          price_cents: cents,
        },
        'post'
      );
      expect(wrapper.emitted('saved')).toHaveLength(1);
    }
  );
});
