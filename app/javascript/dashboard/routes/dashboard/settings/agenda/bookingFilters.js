import { inject, provide, ref, watch } from 'vue';
import api from 'dashboard/api/agenda';

const catalogKey = Symbol('bookingServices');

export function provideBookingServices(accountId) {
  const services = ref(null);
  provide(catalogKey, services);
  watch(
    accountId,
    async (_, __, onCleanup) => {
      const controller = new AbortController();
      onCleanup(() => controller.abort());
      services.value = null;
      if (!accountId.value) return;
      try {
        const { data } = await api.read(
          'automation_services',
          {},
          controller.signal
        );
        if (!controller.signal.aborted) services.value = data;
      } catch {
        if (!controller.signal.aborted) services.value = [];
      }
    },
    { immediate: true }
  );
}

export const useBookingServices = () => inject(catalogKey, ref(null));

export const condition = (rule, key) =>
  rule.conditions.find(item => item.attribute_key === key);

export function bookingOrigin(rule) {
  const value = condition(rule, 'agenda_origin')?.values;
  return (Array.isArray(value) ? value[0] : value?.id) || 'all';
}

export function bookingSummary(rule, catalog, t) {
  const origin = {
    all: t('AGENDA.ALL_BOOKINGS'),
    public: t('AGENDA.PUBLIC_ONLY'),
    staff: t('AGENDA.STAFF_ONLY'),
  }[bookingOrigin(rule)];
  const ids = condition(rule, 'agenda_services')?.values;
  if (!ids) return [origin, t('AGENDA.ALL_SERVICES')].join(' · ');
  if (!catalog) return origin;
  const services = ids.map(
    id =>
      catalog.find(item => item.id === id)?.name || t('AGENDA.MISSING_SERVICE')
  );
  return [
    origin,
    t('AGENDA.ANY_SERVICES', { services: services.join(', ') }),
  ].join(' · ');
}
