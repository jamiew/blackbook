require 'rails_helper'
require Rails.root.join('lib/exception_notification_throttle')

RSpec.describe ExceptionNotificationThrottle do
  include ActiveSupport::Testing::TimeHelpers

  let(:throttle) { described_class.new }
  let(:error) do
    RuntimeError.new('failed request').tap do |exception|
      exception.set_backtrace(['app/controllers/tags_controller.rb:123:in `show`'])
    end
  end

  around do |example|
    # Each throttle owns an isolated cache; no shared Rails.cache is cleared.
    travel_to(Time.utc(2026, 1, 1, 12)) { example.run }
  end

  it 'sends the first occurrence promptly and escalates only at ten' do
    results = Array.new(11) { throttle.call({}, error) }

    expect(results).to eq([false] + ([true] * 8) + [false, true])
  end

  it 'suppresses an ongoing flood rather than sending at exponential counts' do
    results = Array.new(1_000) { throttle.call({}, error) }

    expect(results.count(false)).to eq(2)
  end

  it 'starts a new window despite errors continuing right up to expiry' do
    10.times { throttle.call({}, error) }
    travel 59.minutes
    expect(throttle.call({}, error)).to be(true)
    travel 1.minute
    expect(throttle.call({}, error)).to be(false)
    expect(Array.new(8) { throttle.call({}, error) }).to all(be(true))
    expect(throttle.call({}, error)).to be(false)
    expect(throttle.call({}, error)).to be(true)
  end

  it 'reminds on the next recurrence each hour, not when the error has stopped' do
    expect(throttle.call({}, error)).to be(false)
    3.times do
      travel 1.hour
      expect(throttle.call({}, error)).to be(false)
      expect(throttle.call({}, error)).to be(true)
    end
  end

  it 'groups changing messages at the same failure site' do
    results = Array.new(100) do |index|
      changed = RuntimeError.new("failed request #{index}")
      changed.set_backtrace(error.backtrace)
      throttle.call({}, changed)
    end

    expect(results.count(false)).to eq(2)
  end

  it 'tracks different failure sites and exception classes independently' do
    other_site = RuntimeError.new('failed request')
    other_site.set_backtrace(['app/controllers/tags_controller.rb:456:in `create`'])
    other_class = ArgumentError.new('failed request')
    other_class.set_backtrace(error.backtrace)

    [error, other_site, other_class].each do |exception|
      expect(throttle.call({}, exception)).to be(false)
      expect(throttle.call({}, exception)).to be(true)
    end
  end

  it 'groups exceptions without backtraces without failing' do
    expect(throttle.call({}, RuntimeError.new('first'))).to be(false)
    expect(throttle.call({}, RuntimeError.new('second'))).to be(true)
  end

  it 'claims the two notifications atomically across concurrent requests' do
    results = Array.new(8) do
      Thread.new { Array.new(25) { throttle.call({}, error) } }
    end.flat_map(&:value)

    expect(results.count(false)).to eq(2)
  end

  it 'lets the real middleware suppress emails without swallowing exceptions' do
    # Rack registers a process-wide ignore condition; restore it after the spec.
    ignores = ExceptionNotifier.class_variable_get(:@@ignores)
    original_ignores = ignores.dup
    deliveries = []
    notifier = ->(exception, _options) { deliveries << exception }
    allow(ExceptionNotifier).to receive(:notifiers).and_return([:email])
    allow(ExceptionNotifier).to receive(:registered_exception_notifier).with(:email).and_return(notifier)
    middleware = ExceptionNotification::Rack.new(->(_env) { raise error }, ignore_if: throttle)

    100.times do
      expect { middleware.call({}) }.to(raise_error { |raised| expect(raised).to equal(error) })
    end

    expect(deliveries).to eq([error, error])
  ensure
    ignores.replace(original_ignores)
  end

  it 'leaves normal Rack responses unchanged' do
    response = [200, { 'content-type' => 'text/plain' }, ['ok']]
    middleware = ExceptionNotification::Rack.new(->(_env) { response })

    expect(middleware.call({})).to equal(response)
  end
end
