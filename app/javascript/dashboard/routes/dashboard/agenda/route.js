import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { frontendURL } from 'dashboard/helper/URLHelper';

export default {
  name: 'agenda',
  path: frontendURL('accounts/:accountId/agenda'),
  component: () => import('./AgendaPage.vue'),
  props: route => ({ key: route.params.accountId }),
  meta: {
    featureFlag: FEATURE_FLAGS.AGENDA,
    permissions: ['administrator', 'agenda_manage'],
  },
};
