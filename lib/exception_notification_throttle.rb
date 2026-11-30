require 'active_support'
require 'active_support/cache'
require 'active_support/core_ext/numeric/time'

class ExceptionNotificationThrottle
  INTERVAL = 1.hour
  ESCALATION_COUNT = 10

  def initialize
    # Separate from Rails.cache: counters must be atomic and retain their original
    # expiry. Limits are per process and reset on restart or cache eviction.
    @cache = ActiveSupport::Cache::MemoryStore.new
  end

  def call(_env, exception)
    # Messages often contain request IDs or user input. Group by the failure site
    # instead, so changing those values cannot turn repeats into new alerts.
    key = "#{exception.class.name}:#{exception.backtrace&.first}"
    count = @cache.increment(key, 1, expires_in: INTERVAL)
    count != 1 && count != ESCALATION_COUNT
  end
end
