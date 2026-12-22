import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { ACTION_PARAMETERS_REQUIRED } from 'dashboard/helper/validations';
import { useBookingServices, bookingOrigin, condition } from './bookingFilters';
import {
  BOOKING_EVENTS,
  TIMED_BOOKING_EVENTS,
  MIN_DELAY_MINUTES,
  MAX_DELAY_MINUTES,
} from '../automation/constants';

export const isBookingEvent = key =>
  BOOKING_EVENTS.some(event => event.key === key);
export const linkVariable = '[[booking.manage]]';
export const supportsLink = rule =>
  ['agenda_booking_created', 'agenda_booking_reminder'].includes(
    rule.event_name
  );
export function messageText(rule) {
  const params = rule.actions[0].action_params;
  return (Array.isArray(params) ? params[0] : params) || '';
}

export function editableBooking(rule) {
  // Native selects resolve their own labels when the catalog finishes loading.
  return {
    ...rule,
    conditions: rule.conditions.map(item => ({
      ...item,
      query_operator: 'and',
      values:
        item.attribute_key === 'agenda_services'
          ? item.values.map(id => ({ id }))
          : { id: item.values[0] },
    })),
    actions: rule.actions.map(action => ({
      ...action,
      action_params: [...action.action_params],
    })),
  };
}

function newCondition(key) {
  return {
    attribute_key: key,
    filter_operator: 'equal_to',
    query_operator: 'and',
    values: key === 'agenda_services' ? [] : {},
  };
}

export function resetBooking(rule) {
  rule.conditions = [newCondition('labels')];
  rule.actions = [{ action_name: 'send_message', action_params: [] }];
  if (TIMED_BOOKING_EVENTS.includes(rule.event_name))
    rule.execution_delay =
      rule.event_name === 'agenda_booking_reminder' ? 1440 : 2880;
}

export function useBookingRule(automation, operators, t) {
  const labels = useMapGetter('labels/getCampaignLabels');
  const services = useBookingServices();
  const missing = computed(() => {
    const ids = condition(automation.value, 'agenda_services')?.values || [];
    return ids.filter(
      ({ id }) => !services.value?.some(service => service.id === id)
    );
  });
  const filter = (key, label, options, icon) => ({
    attributeKey: key,
    value: key,
    label,
    options,
    icon,
    inputType: key === 'agenda_services' ? 'multiSelect' : 'searchSelect',
    filterOperators: [operators.value.equal_to],
    attributeModel: 'standard',
  });
  const filters = computed(() => [
    filter(
      'labels',
      t('AGENDA.SUBSCRIPTION'),
      labels.value.map(({ id, title }) => ({ id, name: title })),
      'i-lucide-tag'
    ),
    filter(
      'agenda_origin',
      t('AGENDA.ORIGIN'),
      [
        { id: 'public', name: t('AGENDA.PUBLIC_ONLY') },
        { id: 'staff', name: t('AGENDA.STAFF_ONLY') },
      ],
      'i-lucide-calendar-days'
    ),
    filter(
      'agenda_services',
      t('AGENDA.SERVICES'),
      [
        ...(services.value || []),
        ...missing.value.map(({ id }) => ({
          id,
          name: t('AGENDA.MISSING_SERVICE'),
        })),
      ],
      'i-lucide-list-checks'
    ),
  ]);

  function append() {
    const rule = automation.value;
    const next = filters.value.find(item => !condition(rule, item.value));
    if (next) rule.conditions.push(newCondition(next.value));
  }

  function validate(errors) {
    const rule = automation.value;
    const text = messageText(rule);
    if (!text.trim()) errors.action_0 = ACTION_PARAMETERS_REQUIRED;
    if (
      text.includes(linkVariable) &&
      (!supportsLink(rule) || bookingOrigin(rule) !== 'public')
    )
      errors.link = true;
    if (missing.value.length) errors.services = true;
    if (!labels.value.some(label => label.id === rule.conditions[0].values?.id))
      errors.condition_0 = 'VALUE_REQUIRED';
    const minutes = rule.execution_delay;
    if (
      TIMED_BOOKING_EVENTS.includes(rule.event_name) &&
      (!Number.isInteger(minutes) ||
        minutes < MIN_DELAY_MINUTES ||
        minutes > MAX_DELAY_MINUTES ||
        (rule.event_name === 'agenda_booking_reminder' && minutes % 60 !== 0))
    )
      errors.execution_delay = true;
  }
  return { filters, append, validate };
}
