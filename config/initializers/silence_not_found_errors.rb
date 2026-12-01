# A 404 is a bot, a stale link or a removed tag, not a bug. Rails still answers
# with its 404 page; this only keeps the backtrace out of the production log.
if Rails.env.production?
  module SilenceNotFoundErrors
    def log_error(request, wrapper)
      return if wrapper.status_code == 404

      super
    end
  end

  ActionDispatch::DebugExceptions.prepend(SilenceNotFoundErrors)
end
