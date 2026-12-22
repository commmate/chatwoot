/* global axios */
import ApiClient from './ApiClient';

class AgendaAPI extends ApiClient {
  constructor() {
    super('agenda', { accountScoped: true });
  }

  read(path, params, signal) {
    return axios.get(this.url + '/' + path, { params, signal });
  }

  save(path, data, method = 'post', headers = {}) {
    return axios({ url: this.url + '/' + path, data, method, headers });
  }
}
export default new AgendaAPI();
