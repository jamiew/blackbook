require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_view/railtie"

Bundler.require(*Rails.groups)

module Blackbook4
  class Application < Rails::Application
    config.load_defaults 8.1

    # Rails 8 defaults to :vips. ImageMagick is what this app has always used,
    # and the Dockerfile and a plain macOS setup already have it.
    config.active_storage.variant_processor = :mini_magick

    # Where GmlObject reads and writes the raw .gml files. A setting rather
    # than a constant so the test environment can point somewhere disposable:
    # the suite writes real files.
    config.x.gml_data_dir = Rails.root.join("data")

    # A tag whose .gml file is gone answers like any other missing page.
    config.action_dispatch.rescue_responses['MissingDataError'] = :not_found

    # 8.1 defaults to :raise. The upload API takes a caller-supplied
    # `?redirect_to=` with `allow_other_host: true`, so a scheme-less value like
    # "example.com" is expected input.
    config.action_controller.action_on_path_relative_redirect = :log

    # Where operational alerts go: rate limit trips and exception notifications.
    # ALERT_EMAIL takes a comma-separated list.
    config.x.alert_recipients = ENV.fetch('ALERT_EMAIL', 'info@000000book.com').split(',')

    # The fallback sender. Production replaces it with the SES-verified address.
    # Set here, not as a `default from:` in ApplicationMailer, because a mailer
    # default would override production's.
    config.action_mailer.default_options = { from: '000000book <no-reply@000000book.com>' }

    config.generators do |g|
      g.test_framework :rspec
    end
  end
end
