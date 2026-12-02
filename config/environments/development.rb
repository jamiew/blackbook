Rails.application.configure do
  config.active_storage.service = :local

  config.enable_reloading = true
  config.eager_load = false

  config.consider_all_requests_local       = true
  config.action_controller.perform_caching = false

  config.action_mailer.raise_delivery_errors = false

  config.active_support.deprecation = :log
  config.active_record.migration_error = :page_load
  config.server_timing = true
  config.assets.quiet = true

  # Tailscale MagicDNS names, so a real phone on the tailnet can load this
  # machine: `tailscale serve --bg 3000`, then https://<machine>.<tailnet>.ts.net.
  # Rails' own ".ts.net" shorthand allows one label; these names have two. It is
  # wrapped in \A..\z with an optional port, so nothing else may end in ts.net.
  config.hosts << /[a-z0-9-]+\.[a-z0-9-]+\.ts\.net/i
end
