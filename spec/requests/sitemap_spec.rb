require 'rails_helper'

RSpec.describe 'sitemaps' do
  def locs(xml, path)
    Nokogiri::XML(xml).remove_namespaces!.css(path).map(&:text)
  end

  it 'indexes the pages file and one file per block of tag ids, with the newest change in each' do
    Rails.cache.delete('sitemaps/tag-files')
    tag = FactoryBot.create(:tag)
    tag.update_column(:updated_at, Time.utc(2024, 5, 6)) # rubocop:disable Rails/SkipsModelValidations
    file = ((tag.id - 1) / SitemapsController::TAGS_PER_FILE) + 1

    get '/sitemap.xml'

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/xml')
    expect(response.headers['Cache-Control']).to include('public')
    expect(locs(response.body, 'sitemapindex > sitemap > loc'))
      .to eq(['http://www.example.com/sitemaps/pages.xml', "http://www.example.com/sitemaps/tags-#{file}.xml"])
    expect(locs(response.body, 'sitemap > lastmod')).to eq(['2024-05-06'])
  end

  it 'lists the pages, collections, docs, apps and the writers who have tags' do
    app = FactoryBot.create(:visualization, name: 'Tag ASCII', approved_at: 1.hour.ago)
    writer = FactoryBot.create(:tag).user
    lurker = FactoryBot.create(:user)

    get '/sitemaps/pages.xml'

    urls = locs(response.body, 'urlset > url > loc')
    expect(urls).to include('http://www.example.com/about', 'http://www.example.com/data/graffiti-analysis',
                            'http://www.example.com/docs/api/downloading-gml',
                            "http://www.example.com/apps/#{app.id}-tag-ascii",
                            "http://www.example.com/users/#{writer.login}")
    expect(urls).not_to include("http://www.example.com/users/#{lurker.login}")
  end

  it 'lists every tag in its file, with the still as an image where there is one' do
    plain = FactoryBot.create(:tag)
    still = FactoryBot.create(:tag)
    still.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
    file = ((plain.id - 1) / SitemapsController::TAGS_PER_FILE) + 1

    get "/sitemaps/tags-#{file}.xml"

    expect(response).to have_http_status(:ok)
    expect(response.headers['Cache-Control']).to include('public')
    doc = Nokogiri::XML(response.body)
    entries = doc.xpath('//sm:url', 'sm' => 'http://www.sitemaps.org/schemas/sitemap/0.9')
    expect(entries.map { |url| url.at_xpath('sm:loc', 'sm' => 'http://www.sitemaps.org/schemas/sitemap/0.9').text })
      .to eq(["http://www.example.com/data/#{plain.id}", "http://www.example.com/data/#{still.id}"])
    images = doc.xpath('//image:image/image:loc', 'image' => 'http://www.google.com/schemas/sitemap-image/1.1')
    expect(images.map(&:text)).to contain_exactly(%r{\Ahttp://www.example.com/rails/active_storage/blobs/.+/still.png\z})

    get "/sitemaps/tags-#{file}.xml", headers: { 'If-None-Match' => response.headers['ETag'] }
    expect(response).to have_http_status(:not_modified)
  end

  it 'has no file past the last tag' do
    FactoryBot.create(:tag)
    get '/sitemaps/tags-999.xml'
    expect(response).to have_http_status(:not_found)
    get '/sitemaps/tags-0.xml'
    expect(response).to have_http_status(:not_found)
  end
end
