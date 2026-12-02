require 'rails_helper'

# Scanners send nested and junk query strings; a page should treat them as
# absent, never as a 500.
RSpec.describe 'ApplicationController#pagination_params' do
  let(:tag) { FactoryBot.create(:tag) }

  it 'ignores a page that arrives as a hash' do
    ["/data?page[x]=1", "/users/#{tag.user.login}?page[x]=1", '/activity?per_page[x]=1'].each do |path|
      get path
      expect(response.status).to be < 500, path
    end
  end

  it 'bounds a page too large for a SQL offset' do
    get '/activity?page=99999999999999999999'
    expect(response.status).to be < 500
  end

  it 'links the RSS feed for a filtered list to that list' do
    get "/data?author=#{tag.author}&year=2026"
    href = response.body[%r{<link[^>]+type="application/rss\+xml"[^>]*>}][/href="([^"]+)"/, 1]
    expect(href).to eq(CGI.escapeHTML("/data.rss?author=#{tag.author}&year=2026"))
  end
end
