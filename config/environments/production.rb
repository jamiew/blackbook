require_relative '../../lib/exception_notification_throttle'

Rails.application.configure do
  config.active_storage.service = :production

  config.enable_reloading = false
  config.eager_load = true

  config.consider_all_requests_local       = false
  config.action_controller.perform_caching = true

  config.public_file_server.enabled = ENV['RAILS_SERVE_STATIC_FILES'].present?

  config.force_ssl = true

  # Two things must answer over plain HTTP:
  # - The health check. The proxy polls it on the container directly, without
  #   X-Forwarded-Proto, so a redirect would mark every container unhealthy and
  #   no deploy would finish.
  # - The upload API. Phone apps such as Fat Tag post to http:// and do not
  #   follow a redirect, so their tags would be silently lost.
  http_writes = %r{\A/(?:tags|data|validate|data/\d+/thumbnail)(?:\.\w+)?\z}
  config.ssl_options = {
    redirect: {
      exclude: lambda { |request|
        request.path == '/up' || ((request.post? || request.put?) && request.path.match?(http_writes))
      }
    }
  }

  config.log_level = :info
  # The proxy checks /up about once a second.
  config.silence_healthcheck_path = '/up'

  # In a container the log has to go to stdout, or it is lost with the
  # container. The deploy sets this.
  config.logger = ActiveSupport::TaggedLogging.logger($stdout) if ENV["RAILS_LOG_TO_STDOUT"].present?

  # Amazon SES over SMTP, with credentials in Rails encrypted credentials
  # (`bin/rails credentials:edit`). Falls back to :sendmail when unconfigured.
  ses = Rails.application.credentials.ses

  if ses.present?
    config.action_mailer.delivery_method = :smtp
    config.action_mailer.smtp_settings = {
      address: ses[:smtp_address],
      port: ses.fetch(:port, 587),
      user_name: ses[:smtp_username],
      password: ses[:smtp_password],
      authentication: :login,
      enable_starttls_auto: true
    }
    config.action_mailer.default_options = { from: ses[:from] }
    # Without this a delivery failure is swallowed and nobody finds out.
    config.action_mailer.raise_delivery_errors = true
  else
    config.action_mailer.delivery_method = :sendmail
  end

  config.i18n.fallbacks = true
  config.active_support.deprecation = :notify
  config.log_formatter = ::Logger::Formatter.new
  config.active_record.dump_schema_after_migration = false

  config.lograge.enabled = true
  config.active_record.logger = nil

  # The gem's grouping expiry slides on every error, so it cannot provide
  # reminders during a continuous failure. Send occurrences 1 and 10 per fixed
  # hour instead; the first recurrence after expiry starts the next hour.
  # Anything Rails answers with a 404 is a missing page, not a bug, so it never mails.
  throttle = ExceptionNotificationThrottle.new
  config.middleware.use ExceptionNotification::Rack,
    ignore_exceptions: ['ActionController::BadRequest'] + ExceptionNotifier.ignored_exceptions,
    ignore_if: lambda { |env, exception|
      ActionDispatch::ExceptionWrapper.status_code_for_exception(exception.class.name) == 404 ||
        throttle.call(env, exception)
    },
    email: {
      email_prefix: "[blackbook-prod] ",
      # The SES-verified sender, like every other mailer.
      sender_address: ses.present? ? ses[:from] : %{"000000book Errors" <no-reply@000000book.com>},
      exception_recipients: config.x.alert_recipients
    }
end
