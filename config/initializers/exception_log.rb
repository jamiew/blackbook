require_relative '../../lib/exception_log'

Rails.error.subscribe(ExceptionLog.new(Rails.root.join('log/exceptions.log'))) if Rails.env.production?
