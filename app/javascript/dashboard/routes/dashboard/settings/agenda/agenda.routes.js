import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { frontendURL } from 'dashboard/helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/agenda'),
      component: SettingsWrapper,
      props: { keepAlive: false },
      children: [
        {
          path: 'sync',
          name: 'agenda_sync',
          component: () => import('./CalendarSync.vue'),
          meta: {
            featureFlag: FEATURE_FLAGS.AGENDA,
            permissions: ['administrator', 'settings_agenda_manage'],
          },
        },
        {
          path: '',
          name: 'agenda_settings',
          component: () => import('./Index.vue'),
          meta: {
            featureFlag: FEATURE_FLAGS.AGENDA,
            permissions: ['administrator', 'settings_agenda_manage'],
            reuseOnQueryChange: true,
          },
        },
      ],
    },
  ],
};
