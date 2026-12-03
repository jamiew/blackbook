require 'rails_helper'
require 'exception_log'

RSpec.describe ExceptionLog do
  let(:path) { Rails.root.join('tmp', "exceptions-#{SecureRandom.hex(4)}.log") }

  after { FileUtils.rm_f(path) }

  def raised(error)
    raise error
  rescue StandardError => e
    e
  end

  it 'records the request that failed, without its secrets' do
    request = ActionDispatch::TestRequest.create(
      'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/session', 'action_dispatch.request_id' => 'abc-123',
      'action_dispatch.parameter_filter' => [:password],
      'action_dispatch.request.parameters' => { 'password' => 'hunter2' }
    )
    controller = Struct.new(:request).new(request)
    error = raised(RangeError.new('invalid offset'))
    described_class.new(path).report(error, handled: false, severity: :error, context: { controller: },
                                            source: 'application.action_dispatch')
    entry = JSON.parse(File.read(path).lines.last)
    expect(entry).to include('class' => 'RangeError', 'message' => 'invalid offset', 'method' => 'POST',
                             'url' => 'http://test.host/session', 'request_id' => 'abc-123',
                             'params' => { 'password' => '[FILTERED]' })
    expect(entry['backtrace']).to be_present
  end
end
