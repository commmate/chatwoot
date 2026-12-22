import { requireBookingFeature } from 'dashboard/routes/dashboard/agenda/bookingAccess';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Automation from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/automation'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          redirect: to => {
            return { name: 'automation_list', params: to.params };
          },
        },
        {
          path: 'local-templates',
          name: 'local_booking_templates',
          beforeEnter: requireBookingFeature,
          component: () => import('../agenda/LocalTemplates.vue'),
          meta: {
            featureFlag: FEATURE_FLAGS.BOOKING_MESSAGES,
            permissions: ['administrator', 'settings_automation_manage'],
          },
        },
        {
          path: 'list',
          name: 'automation_list',
          component: Automation,
          meta: {
            reuseOnQueryChange: true,
            featureFlag: FEATURE_FLAGS.AUTOMATIONS,
            // CommMate: Allow administrators or users with settings_automation_manage permission
            permissions: ['administrator', 'settings_automation_manage'],
          },
        },
      ],
    },
  ],
};
