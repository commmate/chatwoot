scope '/api/v1/accounts/:account_id/agenda', module: 'api/v1/accounts/agenda', as: :account_agenda, defaults: { format: :json } do
  resource :subscription, only: [:show, :update, :destroy] do
    post :link
    post :google
    delete :disconnect
  end
  get 'properties/:service_id', to: 'property_calendars#index'
  scope 'properties/:service_id/:provider', controller: 'property_calendars' do
    put 'import', action: :connect
    post 'refresh', action: :refresh
    delete 'import', action: :remove
  end
  resources :message_templates, only: [:index, :create, :update, :destroy]
  get 'automation_services', to: 'automation_services#index'
  get 'settings', to: 'calendars#settings'
  resource :calendar, only: [:show, :update]
  resources :events, only: [:index, :create, :destroy] do
    post :review, on: :member
    post :complete, on: :member
    get :review_options, on: :member
    post :send_review, on: :member
    get :destination, on: :member
    put :destination, on: :member
    get :slots, on: :collection
    get :nights, on: :collection
    get :contacts, on: :collection
  end
  resources :coupons, only: [:create, :update]
  resources :services, only: [:create, :update, :destroy]
  get 'agents/:id/services', to: 'assignments#show'
  put 'agents/:id/services', to: 'assignments#update'
  resource :stay_messaging, controller: 'stay_messaging', only: [:show, :update]
  get 'agents/:id/availability', to: 'availability#show'
  put 'agents/:id/availability', to: 'availability#update'
  put 'business_hours', to: 'calendars#business_hours'
end

scope '/book/:token', controller: 'public/bookings' do
  get '/manage', action: :manage, as: :agenda_manage
  get '/manage/details', action: :details
  get '/manage/slots', action: :change_slots
  post '/manage', action: :change
  get '/', action: :show, as: :agenda_booking
  get '/providers', action: :providers
  get '/slots', action: :slots
  get '/nights', action: :nights
  post '/quote', action: :quote
  post '/', action: :create
end

get '/agenda/subscription.ics', to: 'public/agenda_subscriptions#show', as: :agenda_subscription, format: false
