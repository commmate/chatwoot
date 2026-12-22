class Public::AgendaSubscriptionsController < PublicController
  rate_limit to: 60, within: 1.minute, store: Rack::Attack.cache.store

  def show
    response.headers['Cache-Control'] = 'private, no-store'
    response.headers['Referrer-Policy'] = 'no-referrer'
    subscription = Agenda::Subscription.from_token!(params[:calendar_token])
    send_data Agenda::PersonalCalendar.new(subscription.account_user).render,
              type: 'text/calendar; charset=utf-8', disposition: :inline, filename: 'agenda.ics'
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end
end
