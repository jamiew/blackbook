Rails.application.configure do
  config.active_storage.service = :test

  config.enable_reloading = false
  config.eager_load = false

  config.public_file_server.enabled = true
  config.public_file_server.headers = {
    'Cache-Control' => 'public, max-age=3600'
  }

  config.consider_all_requests_local       = true
  config.action_controller.perform_caching = false

  # Not the default file store: that is tmp/cache, which development shares, and
  # tag ids collide between the two databases, so a test run could leave the dev
  # site serving another tag's parsed GML. Not :null_store either, because
  # RateLimitAlerts is backed by Rails.cache and silently never trips when its
  # writes go nowhere. In memory, per process, nothing on disk.
  config.cache_store = :memory_store

  # Render the real error page for exceptions that map to a status code (e.g.
  # RecordNotFound -> 404) and raise everything else.
  config.action_dispatch.show_exceptions = :rescuable

  config.action_controller.allow_forgery_protection = false
  config.action_mailer.delivery_method = :test
  config.active_support.deprecation = :stderr

  # Saving a tag writes data/<id>.gml for real, so the suite must not share
  # development's directory: it once replaced thousands of real files with
  # fixtures.
  config.x.gml_data_dir = Rails.root.join("tmp/test-gml")

  config.log_level = :warn
  config.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new("log/test.log"))
end
