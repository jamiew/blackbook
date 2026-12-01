require 'rails_helper'

# What search engines, link previews and language-model agents read.
RSpec.describe 'search, social and agents' do
  before do
    @tag = FactoryBot.create(:tag)
    @app = FactoryBot.create(:visualization, approved_at: 1.hour.ago)
  end

  # One sweep over every page rather than five sweeps, so the list of pages
  # lives in one place.
  it 'gives every page a distinct title, a description, a canonical URL, a card and structured data' do # rubocop:disable RSpec/MultipleExpectations
    pages = ['/', '/data', "/data/#{@tag.id}", '/apps', "/apps/#{@app.id}", '/upload', '/about', '/users',
             "/users/#{@tag.user.login}", '/docs', '/docs/api/downloading-gml', '/activity']
    titles = pages.map do |path|
      get path
      expect(response).to have_http_status(:ok), path
      body = response.body

      expect(body).to match(%r{<link href="http://www.example.com#{Regexp.escape(path)}" rel="canonical">}), path
      description = body[/content="([^"]+)" name="description"/, 1]
      expect(description.to_s.length).to be_between(50, 170), "#{path}: #{description.inspect}"
      expect(body).to match(%r{content="http://www.example.com/[^"]+" property="og:image"}), path
      expect(body).to match(/content="[^"]+" property="og:image:alt"/), path

      blocks = body.scan(%r{<script type="application/ld\+json">(.*?)</script>}m).flatten
      expect(blocks).not_to be_empty, path
      blocks.each { |json| expect(JSON.parse(json)).to include('@context' => 'https://schema.org') }

      body[%r{<title>([^<]+)</title>}, 1]
    end
    expect(titles.uniq.size).to eq(titles.size), titles.inspect
  end

  it 'previews a tag with no final image as its own strokes, drawn at card size' do
    get "/data/#{@tag.id}"
    card = response.body[/content="([^"]+)" property="og:image"/, 1]
    expect(card).to eq("http://www.example.com/data/#{@tag.id}/card.png")
    expect(response.body).to include('content="630" property="og:image:height"')

    get URI(card).path
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('image/png')
    expect(MiniMagick::Image.read(response.body).dimensions).to eq([1200, 630])
  end

  it 'previews a collection with its first tag' do
    tempt1 = FactoryBot.create(:user, login: 'tempt1')
    tag = FactoryBot.create(:tag, user: tempt1)
    get '/data/tempt1'
    expect(response.body).to include(%(content="http://www.example.com/data/#{tag.id}/card.png" property="og:image"))
  end

  it 'has no card to draw for a tag without points' do
    empty = FactoryBot.create(:tag, data: '<gml><tag><drawing></drawing></tag></gml>')
    get "/data/#{empty.id}/card.png"
    expect(response).to have_http_status(:not_found)
  end

  it 'describes the archive as a dataset, a tag as a work and an app as software' do
    get '/data'
    expect(response.body).to include('"@type":"Dataset"')
    get "/data/#{@tag.id}"
    expect(response.body).to include('"@type":"CreativeWork"').and include(".gml")
    get "/apps/#{@app.id}"
    expect(response.body).to include('"@type":"SoftwareApplication"')
  end

  it 'gives each collection and page distinct metadata matching its structured data' do # rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
    pages = ['/', '/data/tempt1', '/data/nyc', '/data/latest', '/data/latest?page=2']
    titles = []
    descriptions = []

    pages.each do |path|
      get path
      expect(response).to have_http_status(:ok), path
      html = response.parsed_body
      title = html.at_css('title').text
      description = html.at_css('meta[name="description"]')['content']
      canonical = "http://www.example.com#{path}"
      collection = html.css('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
                       .find { |data| data['@type'] == 'CollectionPage' }

      expect(html.at_css('link[rel="canonical"]')['href']).to eq(canonical)
      expect(html.at_css('meta[property="og:url"]')['content']).to eq(canonical)
      expect(html.at_css('meta[property="og:title"]')['content']).to eq(title)
      expect(html.at_css('meta[property="og:description"]')['content']).to eq(description)
      expect(description.length).to be_between(50, 170)
      expect(collection).to include('url' => canonical, 'description' => description)
      expect(collection['name']).to be_present
      expect(title).to include(collection['name'])
      titles << title
      descriptions << description
    end

    expect(titles.uniq.size).to eq(pages.size)
    expect(descriptions.uniq.size).to eq(pages.size)
  end

  it 'normalizes collection canonicals without selection or tracking parameters' do
    [
      ['/', { set: 'featured', page: '1', tag: @tag.id, utm_source: 'test' }, '/'],
      ['/data/nyc', { page: '1', tag: @tag.id, extra: 'test' }, '/data/nyc'],
      ['/data/latest', { page: '02', tag: @tag.id, utm_source: 'test' }, '/data/latest?page=2'],
      ['/', { set: 'unknown', page: '-2', tag: @tag.id }, '/']
    ].each do |entrypoint, params, path|
      get entrypoint, params: params
      html = response.parsed_body
      canonical = "http://www.example.com#{path}"
      expect(html.at_css('link[rel="canonical"]')['href']).to eq(canonical)
      expect(html.at_css('meta[property="og:url"]')['content']).to eq(canonical)
      collection = html.css('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
                       .find { |data| data['@type'] == 'CollectionPage' }
      expect(collection['url']).to eq(canonical)
    end
  end

  it 'lists only rendered collection members with absolute URLs, page positions and the full total' do # rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
    artist = FactoryBot.create(:user, login: 'tempt1')
    tags = FactoryBot.create_list(:tag, 32, user: artist, created_at: 1.day.ago)
    expected_tags = tags.sort_by(&:id).reverse

    [1, 2, 3].each do |page|
      get '/data/tempt1', params: { page: page }
      html = response.parsed_body
      collection = html.css('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
                       .find { |data| data['@type'] == 'CollectionPage' }
      list = collection.fetch('mainEntity')
      elements = list.fetch('itemListElement')
      offset = (page - 1) * 15
      members = expected_tags.slice(offset, 15)
      paths = members.map { |tag| "/data/#{tag.id}" }

      expect(list).to include('@type' => 'ItemList', 'numberOfItems' => 32)
      expect(elements.map { |item| item['@type'] }.uniq).to eq(['ListItem'])
      expect(elements.map { |item| item['position'] }).to eq(((offset + 1)..(offset + members.size)).to_a)
      expect(elements.map { |item| item.dig('item', 'url') }).to eq(
        paths.map { |path| "http://www.example.com#{path}" }
      )
      expect(elements.map { |item| item.dig('item', 'name') }).to eq(members.map { |tag| "Tag ##{tag.id}" })
      expect(html.css('.tag-grid a.tag-card').map { |node| URI.parse(node['href']).path }).to eq(paths)
      next unless page == 1

      next_page = URI.parse(html.at_css('a[rel="next"]')['href'])
      expect(next_page.path).to eq('/data/tempt1')
      expect(Rack::Utils.parse_query(next_page.query)).to include('page' => '2')
    end
  end

  it 'includes canonical collection entry points in the sitemap without a duplicate featured URL' do # rubocop:disable RSpec/MultipleExpectations
    get '/sitemap.xml'
    expect(response).to have_http_status(:ok)
    urls = Nokogiri::XML(response.body).remove_namespaces!.css('url > loc').map(&:text)
    expect(urls).to include(
      'http://www.example.com/', 'http://www.example.com/data/tempt1',
      'http://www.example.com/data/nyc', 'http://www.example.com/data/latest'
    )
    expect(urls.grep(/[?&]set=featured/)).to be_empty
    expect(urls.grep(/[?&]set=popular/)).to be_empty
    expect(urls.grep(/[?&]page=/)).to be_empty
    expect(urls.count('http://www.example.com/')).to eq(1)
  end

  it 'serves the docs as markdown for agents, and says so' do
    get '/docs/api/downloading-gml.md'
    expect(response.media_type).to eq('text/markdown')
    expect(response.body).to start_with('# Downloading GML')
    get '/docs.md'
    expect(response.media_type).to eq('text/markdown')

    get '/docs/api/downloading-gml'
    expect(response.headers['Link']).to include('/docs/api/downloading-gml.md>; rel="alternate"; type="text/markdown"')
    expect(response.body).to include('type="text/markdown"')
  end

  it 'has a web manifest, and an llms.txt that points at the markdown' do
    get '/manifest.json'
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['icons']).to be_present

    get '/llms.txt'
    expect(response.body).to include('.md').and include('preview=1')
  end
end
