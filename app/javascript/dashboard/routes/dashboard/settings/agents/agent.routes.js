import { FEATURE_FLAGS } from '../../../../featureFlags';
import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import AgentHome from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/agents'),
      component: SettingsWrapper,
      props: { keepAlive: false },
      children: [
        {
          path: '',
          redirect: to => {
            return { name: 'agent_list', params: to.params };
          },
        },
        {
          path: ':agentId/agenda',
          name: 'agent_agenda_services',
          redirect: to => ({
            name: 'agent_settings',
            params: to.params,
            query: { tab: 'agenda' },
          }),
        },
        {
          path: ':agentId(\\d+)',
          name: 'agent_settings',
          component: () => import('./AgentSettings.vue'),
          meta: {
            reuseOnQueryChange: true,
            featureFlag: FEATURE_FLAGS.AGENT_MANAGEMENT,
            permissions: ['administrator', 'settings_agents_manage'],
          },
        },
        {
          path: 'list',
          name: 'agent_list',
          component: AgentHome,
          meta: {
            featureFlag: FEATURE_FLAGS.AGENT_MANAGEMENT,
            // CommMate: Allow administrators or users with settings_agents_manage permission
            permissions: ['administrator', 'settings_agents_manage'],
          },
        },
      ],
    },
  ],
};
