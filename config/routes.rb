Rails.application.routes.draw do

  # The proxy will not send traffic to a container that fails this, so a broken
  # boot stops at the proxy instead of reaching anyone.
  get '/up', to: 'rails/health#show', as: :rails_health_check

  # Nothing here uploads through Active Storage's direct-upload API, and left
  # open it lets anyone create blobs and write files into storage. App routes
  # are matched before the engine's, so these win.
  not_found = ->(_env) { [404, { 'content-type' => 'text/plain' }, ['Not Found']] }
  post '/rails/active_storage/direct_uploads', to: not_found
  put '/rails/active_storage/disk/:encoded_token', to: not_found

  # Old/bad URLs to send to /dev/null
  # TODO handle inside nginx or similar instead! Yeesh
  get '/temp.png', controller: 'home', action: 'discard', as: 'discard_temp_png'
  get '/data/temp.png', controller: 'home', action: 'discard', as: 'discard_data_temp_png'
  get '/tags/temp.png', controller: 'home', action: 'discard', as: 'discard_tags_temp_png'

  # Existing accounts can log in; account creation remains disabled.
  resources :users, only: [:index, :show] do
    resources :tags
  end
  resource  :user_session
  resources :password_reset
  get '/signup', controller: 'users', action: 'new', as: 'signup'
  get '/login', controller: 'user_sessions', action: 'new', as: 'login'
  get '/logout', controller: 'user_sessions', action: 'destroy', as: 'logout'
  get '/forgot_password', controller: 'password_reset', action: 'new', as: 'forgot_password'
  get '/settings', controller: 'users', action: 'edit', as: 'settings'
  patch '/settings', controller: 'users', action: 'update'
  put '/settings', controller: 'users', action: 'update'

  # Tags/data
  archive_sets = %w[graffiti-analysis more-than-ink tag-series origins tempt1 nyc latest]
  get '/data/:set', controller: 'tags', action: 'index', as: :tag_set,
                    constraints: lambda { |request|
                      archive_sets.include?(request.path_parameters[:set]) &&
                        (request.path_parameters[:format].blank? || request.format.html?)
                    }

  # Link-preview picture for tags without a final image of their own.
  get '/data/:id/card.png', to: 'tag_cards#show', as: :tag_card, constraints: { id: /\d+/ }, defaults: { format: 'png' }

  resources :tags, path: 'data' do
    resources :favorites, only: [:create]

    collection do
      get :latest
      get :random
    end

    member do
      post :thumbnail
      put :thumbnail
      get :validate
    end
  end
  post '/tags' => 'tags#create' # backwards-compatibility

  # TODO can these be inside the :tags resource declaration but maintain the /shorturls?
  get '/latest', controller: 'tags', action: 'latest', as: 'latest_tag'
  get '/random', controller: 'tags', action: 'random', as: 'random_tag'

  get  '/validator' => 'tags#validate', as: 'validator'
  post '/validate' => 'tags#validate', as: 'validate'

  # Apps
  resources :visualizations, path: 'apps' do
    member do
      put :approve
      put :unapprove
    end
  end

  # Favorites index (user's favorites list)
  resources :favorites, only: [:index]

  get '/activity' => 'home#activity', as: 'activity'

  get '/about' => 'home#about', as: 'about'
  get '/upload' => 'home#upload', as: 'upload'

  # The repo's docs/ served as pages. `format: false` so a slug ending in
  # something like .md is passed through rather than parsed as a format.
  get '/docs' => 'docs#show', as: 'docs'
  get '/docs/*path' => 'docs#show', as: 'doc', format: false
  get '/api' => redirect('/docs/api'), as: 'api'
  get '/llms.txt' => 'docs#llms', as: 'llms'
  get '/llms-full.txt' => 'docs#llms_full', as: 'llms_full'

  # A sitemap index: the pages, then every tag in files of ids.
  get '/sitemap.xml' => 'sitemaps#index', as: 'sitemap', defaults: { format: 'xml' }
  get '/sitemaps/pages.xml' => 'sitemaps#pages', as: 'pages_sitemap', defaults: { format: 'xml' }
  get '/sitemaps/tags-:file.xml' => 'sitemaps#tags', as: 'tags_sitemap', constraints: { file: /\d+/ },
                                     defaults: { format: 'xml' }

  root controller: 'home', action: 'index'
end
