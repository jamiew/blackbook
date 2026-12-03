require 'json'
require 'logger'

# Every unhandled exception as one JSON line, in a file of its own. Error
# emails are throttled and the container's output rolls over, so this is the
# one complete record. Production mounts log/ from the host, so it also
# outlives deploys. Find a line's request in the server logs by request_id.
class ExceptionLog
  BACKTRACE_LINES = 30

  def initialize(path, files: 10, size: 10 * 1024 * 1024)
    # Logger locks the file while it rotates, so Puma's workers can share it.
    @logger = Logger.new(path, files, size)
    @logger.formatter = ->(_severity, _time, _progname, line) { "#{line}\n" }
  end

  # The ActiveSupport::ErrorReporter subscriber interface.
  def report(error, handled:, severity:, context:, source: nil)
    @logger.info(JSON.generate(entry(error, handled:, severity:, source:, context:)))
  end

  private

  def entry(error, handled:, severity:, source:, context:)
    {
      time: Time.now.utc.iso8601(3), class: error.class.name, message: error.message,
      cause: error.cause && "#{error.cause.class}: #{error.cause.message}",
      handled:, severity:, source:, job: context[:job]&.class&.name,
      **request_details(context[:controller]), backtrace: backtrace(error)
    }.compact
  end

  def request_details(controller)
    return {} unless controller.respond_to?(:request)

    request = controller.request
    { method: request.request_method, url: request.url, request_id: request.request_id,
      ip: request.remote_ip, user_agent: request.user_agent, params: request.filtered_parameters }
  end

  # The app's own frames, or the raw trace when the error never reached them.
  def backtrace(error)
    lines = error.backtrace || []
    cleaned = Rails.backtrace_cleaner.clean(lines)
    (cleaned.presence || lines).first(BACKTRACE_LINES)
  end
end
