class ApplicationMailer < ActionMailer::Base
  # No `default from:` here: a mailer default would override the SES-verified
  # sender that production sets in config.action_mailer.default_options.
  default_url_options[:host] = '000000book.com'
  layout 'mailer'
end
