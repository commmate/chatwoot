import { mount, config, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import axios from 'axios';
import en from 'dashboard/i18n/locale/en/agenda.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/agenda.json';
import BookingPage from './BookingPage.vue';

vi.mock('axios', () => ({ default: { get: vi.fn(), post: vi.fn() } }));
const originalPlugins = config.global.plugins;
const calendar = {
  name: 'Studio',
  time_zone: 'America/Sao_Paulo',
  today: '2027-01-04',
  currency: 'BRL',
  services: [
    { id: 1, name: 'Manicure', price_cents: 3550, duration: 30 },
    { id: 2, name: 'Pedicure', price_cents: 4500, duration: 45 },
  ],
};

describe('Agenda booking page', () => {
  let wrapper;
  beforeEach(() => {
    config.global.plugins = [
      createI18n({ legacy: false, locale: 'en', messages: { en } }),
    ];
    axios.get.mockImplementation(async (url, { params }) => {
      const match = { name: 'Bia', key: 'bia' };
      if (url.endsWith('/providers'))
        return { data: params.starts_at ? match : [match] };
      return { data: { '2027-01-04': ['2027-01-04T12:00:00Z'] } };
    });
    vi.spyOn(window, 'scrollTo').mockImplementation(() => {});
    window.history.replaceState({}, '', '/book/test');
    wrapper = mount(BookingPage, { props: { calendar } });
  });
  afterEach(() => {
    wrapper.unmount();
    config.global.plugins = originalPlugins;
    localStorage.clear();
    vi.restoreAllMocks();
  });

  it('pins the only eligible provider before loading times, without asking the guest', async () => {
    await wrapper.get('input[type=checkbox]').setValue(true);
    await flushPromises();
    expect(wrapper.find('select').exists()).toBe(false);
    expect(wrapper.text()).not.toContain(en.AGENDA.ANY_PROVIDER);
    expect(wrapper.get('aside').text()).toContain('Bia');
    const calls = axios.get.mock.calls.filter(([url]) =>
      url.endsWith('/slots')
    );
    expect(calls).toHaveLength(1);
    expect(calls[0][1].params.provider_key).toBe('bia');
  });

  it('keeps Anyone available for two providers and pins a single match after adding a service', async () => {
    const bia = { key: 'bia', name: 'Bia' };
    axios.get.mockImplementation(async (url, { params }) => {
      if (url.endsWith('/slots')) return { data: {} };
      return {
        data:
          params.service_ids.length === 1
            ? [bia, { key: 'lu', name: 'Lu' }]
            : [bia],
      };
    });
    const services = wrapper.findAll('input[type=checkbox]');
    await services[0].setValue(true);
    await flushPromises();
    expect(wrapper.get('select').element.value).toBe('any');
    await wrapper.get('select').setValue('lu');
    await services[1].setValue(true);
    await flushPromises();
    expect(wrapper.find('select').exists()).toBe(false);
    expect(wrapper.get('aside').text()).toContain('Bia');
    expect(axios.get.mock.lastCall[1].params.provider_key).toBe('bia');
  });

  it.each([
    ['en', en, ['1 hour', '2 hours', '2 hours and 30 minutes', '1 minute']],
    ['pt-BR', ptBR, ['1 hora', '2 horas', '2 horas e 30 minutos', '1 minuto']],
  ])(
    'formats partial and whole hours for guests in %s',
    async (locale, messages, labels) => {
      wrapper.unmount();
      config.global.plugins = [
        createI18n({ legacy: false, locale, messages: { [locale]: messages } }),
      ];
      const services = [60, 120, 150, 1].map((duration, id) => ({
        id: id + 1,
        name: 'Service',
        price_cents: 1500,
        duration,
      }));
      wrapper = mount(BookingPage, {
        props: { calendar: { ...calendar, services } },
      });
      labels.forEach(label => expect(wrapper.text()).toContain(label));
      await wrapper.findAll('input[type=checkbox]')[2].setValue(true);
      await flushPromises();
      expect(wrapper.get('aside').text()).toContain(labels[2]);
    }
  );

  describe('published catalog', () => {
    const stay = {
      id: 7,
      name: 'Cabin',
      max_guests: 4,
      stay: true,
      check_in: '15:00',
      check_out: '11:00',
      price_cents: null,
    };
    const hidden = { ...stay, id: 8, name: 'Private villa', active: false };
    const show = async services => {
      await wrapper.setProps({ calendar: { ...calendar, services } });
      await flushPromises();
    };
    const types = () =>
      wrapper.findAll('fieldset > div > button[aria-pressed]');
    beforeEach(() => {
      axios.get.mockResolvedValue({ data: [] });
    });

    it('opens the only listed stay directly and drops the old selection when changing catalogs', async () => {
      await show([stay, hidden, { ...calendar.services[0], active: false }]);
      expect(wrapper.text()).toContain('Choose your arrival date');
      expect(wrapper.text()).toContain('Your stay');
      expect(wrapper.text()).not.toContain('Private villa');
      expect(types()).toHaveLength(0);
      await show([...calendar.services, hidden]);
      expect(types()).toHaveLength(0);
      expect(wrapper.text()).toContain('Choose services');
      expect(wrapper.text()).not.toContain('Your stay');
      expect(wrapper.find('input[type=radio]').exists()).toBe(false);
    });

    it.each([
      ['en', en, 'Up to 1 guest', 'Up to 4 guests'],
      ['pt-BR', ptBR, 'Até 1 hóspede', 'Até 4 hóspedes'],
    ])(
      'shows the capacity of each stay and the selected listing in %s',
      async (locale, messages, one, many) => {
        wrapper.unmount();
        config.global.plugins = [
          createI18n({
            legacy: false,
            locale,
            messages: { [locale]: messages },
          }),
        ];
        const services = [
          { ...stay, max_guests: 1 },
          { ...stay, id: 9, name: 'House', max_guests: 4 },
          { ...stay, id: 10, name: 'Unconfigured', max_guests: null },
          { ...hidden, max_guests: 35 },
        ];
        wrapper = mount(BookingPage, {
          props: { calendar: { ...calendar, services } },
        });
        await flushPromises();
        const properties = wrapper.findAll('input[type=radio]');
        expect(properties).toHaveLength(2);
        expect(properties[0].element.parentElement.textContent).toContain(one);
        expect(properties[1].element.parentElement.textContent).toContain(many);
        expect(wrapper.text()).not.toContain('Unconfigured');
        await properties[1].setValue();
        expect(wrapper.get('aside').text()).toContain(many);
        await wrapper.get('[name=guest_count]').setValue('3');
        await properties[0].setValue();
        expect(wrapper.get('[name=guest_count]').element.value).toBe('');
        expect(wrapper.get('aside').text()).toContain(one);
        expect(wrapper.get('aside').text()).not.toContain(many);
        await wrapper.get('[name=guest_count]').setValue('1');
        await properties[1].setValue();
        expect(wrapper.get('[name=guest_count]').element.value).toBe('1');
      }
    );

    it('keeps the property choice when two stays are offered without appointments', async () => {
      await show([stay, { ...hidden, active: true }]);
      expect(types()).toHaveLength(0);
      expect(wrapper.findAll('input[type=radio]')).toHaveLength(2);
      expect(wrapper.text()).toContain('Your stay');
      expect(wrapper.text()).not.toContain('Your appointment');
    });

    it.each(['1', '8', '999', '7e0', 'invalid', '7'])(
      'accepts only a listed stay for ?stay=%s even with no open dates',
      async value => {
        window.history.replaceState({}, '', '/book/test?stay=' + value);
        await show([stay, hidden, ...calendar.services]);
        expect(types()).toHaveLength(2);
        expect(wrapper.text().includes('Your stay')).toBe(value === '7');
        expect(wrapper.text().includes('Choose your arrival date')).toBe(
          value === '7'
        );
      }
    );

    it('shows only an empty state if all services are hidden', async () => {
      await show([hidden, { ...stay, max_guests: null }]);
      expect(wrapper.get('[role=status]').text()).toContain(
        'No services are available'
      );
      expect(wrapper.find('button,form,input,select,aside').exists()).toBe(
        false
      );
    });
  });

  it('shows the settled three-night total and updates the discounted rate when changing party size and dates', async () => {
    const unit = {
      id: 3,
      name: 'Seaview',
      max_guests: 4,
      stay: true,
      check_in: '15:00',
      check_out: '11:00',
      price_cents: 38050,
      pricing_mode: 'extra',
      included_guests: 2,
      extra_guest_cents: 6500,
      rate_version: 'rate-v1',
    };
    await wrapper.setProps({
      calendar: { ...calendar, services: [...calendar.services, unit] },
    });
    const tab = wrapper
      .findAll('button')
      .find(button => button.text() === 'Stay');
    await tab.trigger('click');
    axios.get.mockImplementation(async (_, { params }) => ({
      data: params.arrival ? ['2027-01-08'] : ['2027-01-05'],
    }));
    await wrapper.get('input[type=radio]').setValue();
    await flushPromises();
    const day = n =>
      wrapper.findAll('button').find(button => button.text() === n);
    await day('5').trigger('click');
    await flushPromises();
    expect(day('7').attributes('disabled')).toBeDefined();
    await day('8').trigger('click');
    const count = wrapper.get('[name=guest_count]');
    const review = wrapper
      .findAll('button')
      .find(b => b.text() === 'Review request');
    const rejectCount = async value => {
      await count.setValue(value);
      expect(review.attributes('disabled')).toBeDefined();
      expect(wrapper.find('#coupon').exists()).toBe(false);
    };
    await rejectCount('');
    await rejectCount('0');
    await rejectCount('2.5');
    await rejectCount('5');
    await count.setValue('2');
    await wrapper.get('#coupon').setValue('BRISA10');
    axios.post.mockResolvedValueOnce({
      data: {
        items: [unit],
        currency: 'BRL',
        nights: 3,
        coupon: 'BRISA10',
        percentage: 10,
        subtotal_cents: 114150,
        discount_cents: 11415,
        total_cents: 102735,
      },
    });
    await wrapper.get('aside form').trigger('submit');
    await flushPromises();
    const summary = wrapper.get('aside').text();
    expect(summary).toContain('Your stay');
    expect(summary).toContain('3 nights');
    expect(summary).toContain('Up to 4 guests');
    expect(summary).toContain('1.027,35');
    expect(summary).toContain('114,15');
    expect(axios.post).toHaveBeenCalledWith(
      expect.stringContaining('/quote'),
      expect.objectContaining({ guest_count: 2, rate_version: 'rate-v1' })
    );
    await count.setValue('4');
    expect(wrapper.get('aside').text()).toContain('1.378,35');
    expect(wrapper.get('aside').text()).toContain('510,50');
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Change dates')
      .trigger('click');
    expect(wrapper.get('aside').text()).not.toContain('1.027,35');
  });

  it('shows BRL prices, a running total, the local slot, and the confirmed discount', async () => {
    const choices = wrapper.findAll('input[type=checkbox]');
    expect(wrapper.text()).toMatch(/R\$\s*35,50/);
    await choices[0].setValue(true);
    expect(wrapper.get('aside').text()).toContain('30 min');
    await choices[1].setValue(true);
    await flushPromises();
    expect(wrapper.get('aside').text()).toMatch(
      /1 hour and 15 minutes\s*R\$\s*80,50/
    );
    const quote = {
      items: calendar.services,
      currency: 'BRL',
      duration: 75,
      subtotal_cents: 8050,
      coupon: 'SAVE',
      percentage: 10,
      discount_cents: 805,
      total_cents: 7245,
    };
    axios.post.mockResolvedValue({ data: quote });
    await wrapper.get('#coupon').setValue('SAVE');
    await wrapper.get('aside form').trigger('submit');
    await flushPromises();
    expect(wrapper.text()).toContain('Discount (10%)');
    expect(wrapper.text()).toContain('72,45');
    await wrapper
      .findAll('button')
      .find(b => b.text() === '09:00')
      .trigger('click');
    await wrapper
      .findAll('button')
      .find(b => b.text() === 'Review booking')
      .trigger('click');
    await flushPromises();
    expect(wrapper.get('aside').text()).toContain('Bia');
    await wrapper.get('#guest input[type=text]').setValue('Client');
    await wrapper
      .findAll('button')
      .find(b => b.text() === 'Use email instead')
      .trigger('click');
    await wrapper
      .get('#guest input[type=email]')
      .setValue('client@example.org');
    await wrapper.get('#guest').trigger('submit');
    await flushPromises();
    expect(wrapper.text()).toContain('Booking confirmed');
    expect(wrapper.get('aside').text()).toContain('Bia');
    expect(axios.post.mock.lastCall[1].provider_key).toBe('bia');
    expect(wrapper.text()).toContain('72,45');
    expect(localStorage.getItem('agenda:/book/test')).toBeNull();
  });

  it('shows duration without prices or coupons for an unpriced call and a free meeting', async () => {
    await wrapper.setProps({
      calendar: {
        ...calendar,
        services: [
          { id: 3, name: 'Introductory call', duration: 15, price_cents: null },
          { id: 4, name: 'Client meeting', duration: 30, price_cents: 0 },
        ],
      },
    });
    const choices = wrapper.findAll('input[type=checkbox]');
    await choices[0].setValue(true);
    await choices[1].setValue(true);
    expect(wrapper.get('aside').text()).toContain('45 min');
    expect(wrapper.get('aside').text()).toContain('Free');
    expect(wrapper.text()).not.toContain('R$');
    expect(wrapper.find('#coupon').exists()).toBe(false);
  });

  it('scopes saved details to one page and removes only that page on forget', async () => {
    const value = JSON.stringify({
      guest_name: 'Test',
      guest_email: 'test@example.org',
    });
    localStorage.setItem('agenda:/book/other', value);
    localStorage.setItem('agenda:/book/test', value);
    wrapper.unmount();
    wrapper = mount(BookingPage, { props: { calendar } });
    await wrapper.get('header button').trigger('click');
    expect(localStorage.getItem('agenda:/book/test')).toBeNull();
    expect(localStorage.getItem('agenda:/book/other')).toBe(value);
  });
});

it('keeps Portuguese Agenda keys, variables and plural branches aligned with English', () => {
  const placeholders = translation =>
    translation.split('|').map(part => (part.match(/\{\w+\}/g) || []).sort());
  expect(Object.keys(ptBR.AGENDA).sort()).toEqual(
    Object.keys(en.AGENDA).sort()
  );
  Object.entries(en.AGENDA).forEach(([key, value]) => {
    expect(ptBR.AGENDA[key].trim()).not.toBe('');
    expect(placeholders(ptBR.AGENDA[key])).toEqual(placeholders(value));
  });
});
