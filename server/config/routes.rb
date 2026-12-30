Rails.application.routes.draw do
  # Liveness: the process is up. Readiness: it can reach the databases and its storage.
  get "up" => "rails/health#show", as: :rails_health_check
  get "ready" => "health#ready"

  namespace :api, defaults: { format: :json } do
    get "version" => "version#show"

    namespace :worker do
      put "settings" => "settings#update"
      get "candidates" => "candidates#index"
      resources :articles, only: :show
      resources :runs, only: :create do
        post :selection, on: :member
        post :finish, on: :member
        put "packages/:id" => "packages#update", as: :package
      end
    end

    namespace :app do
      get "queue" => "queue#show"
      post "events" => "events#create"
      get "packages/:id/manifest" => "packages#manifest", as: :manifest
      get "packages/:id/files/:name" => "packages#file", as: :file, constraints: { name: /[^\/]+/ }, format: false
    end
  end
end
