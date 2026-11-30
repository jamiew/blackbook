require 'rails_helper'
require 'digest'

# The player is vendored under public/ rather than the asset pipeline, because
# Propshaft fingerprints filenames and that breaks the modules' relative
# imports. This pins the path the layout advertises to files that exist.
RSpec.describe 'vendored canvasplayer' do
  let(:base) { ApplicationController.helpers.canvasplayer_path }
  let(:digests) do
    {
      'gml.js' => '91bc34c3fec6a834f2d1b7bc2033955d407739c0a74b33513bee7453d6efd8d6',
      'gml-player.js' => 'dec7a7a3c9d687bdbf686e8f67b48f9d4281518b203ef469ba3d5628d10dc9bd',
      'gml-ui.js' => 'd0cea8bcaab7a9606691ae06d842610356bc44c26335d99ec9250f82ba639621',
      'gml-ui.css' => 'ced373a3b8c4ac28e5b29bd36d3ab8b372a34ee6da1288c0867d06fd04125ead',
      'gml-three.js' => '8c0f1e5a07ad320489ea84c6052a4605c700dd96fb14a0540a526997e912cef7',
      'three.module.min.js' => '3e690ac7d180b0aadf0891bea39eec643e29e2d3e75c99b18689518665f69ba6'
    }
  end

  it 'serves the pinned upstream bytes with browser-compatible module and stylesheet types' do
    expect(base).to eq('/canvasplayer/7.0.0')
    digests.each do |file, digest|
      get "#{base}/#{file}"
      expect(response).to have_http_status(:ok), file
      expect(Digest::SHA256.hexdigest(response.body)).to eq(digest), file
      if file.end_with?('.js')
        expect(response.media_type).to be_in(%w[text/javascript application/javascript]), file
      else
        expect(response.media_type).to eq('text/css'), file
      end
    end
  end

  it 'records the commit it came from' do
    source = Rails.root.join("public#{base}/SOURCE").read
    expect(source).to include('Commit:  b3d5be814a278b7b2bceed9c9d0e1e9db22da7d7')
    expect(source).to include('Local edits: none.')
    digests.each { |file, digest| expect(source).to include("#{digest}  #{file}") }
  end

  it 'tells the page where it is' do
    get '/'
    expect(response.body).to match(/<meta[^>]*name="canvasplayer"[^>]*>/)
    expect(response.body).to match(/<meta[^>]*content="#{Regexp.escape(base)}"[^>]*>/)
  end
end
