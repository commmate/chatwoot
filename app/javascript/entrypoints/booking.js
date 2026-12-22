import { createApp } from 'vue';
import { createI18n } from 'vue-i18n';
import 'dashboard/assets/scss/app.scss';
import en from 'dashboard/i18n/locale/en/agenda.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/agenda.json';
import ManageBooking from 'shared/agenda/ManageBooking.vue';
import BookingPage from 'shared/agenda/BookingPage.vue';

const element = document.getElementById('app');
const calendar = JSON.parse(element.dataset.calendar);
createApp(calendar?.manage ? ManageBooking : BookingPage, { calendar })
  .use(
    createI18n({
      legacy: false,
      locale: document.documentElement.lang,
      fallbackLocale: 'pt-BR',
      messages: { en, 'pt-BR': ptBR },
    })
  )
  .mount(element);
