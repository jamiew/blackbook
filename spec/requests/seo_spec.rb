require 'rails_helper'

# What search engines, link previews and language-model agents read.
RSpec.describe 'search, social and agents' do
  before do
    @tag = FactoryBot.create(:tag)
    @app = FactoryBot.create(:visualization, name: 'Tag ASCII', approved_at: 1.hour.ago)
  end

  # One sweep over every page rather than five sweeps, so the list of pages
  # lives in one place.
  it 'gives every page a distinct title, a description, a canonical URL, a card and structured data' do # rubocop:disable RSpec/MultipleExpectations
    pages = ['/', '/data', "/data/#{@tag.id}", '/apps', "/apps/#{@app.id}-tag-ascii", '/upload', '/about', '/users',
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

  it "previews a tag whose final image's filename has an apostrophe" do
    @tag.image.attach(io: StringIO.new('x'), filename: "SMIL'BAD-O.D'O.png", content_type: 'image/png')
    get "/data/#{@tag.id}"
    expect(response).to have_http_status(:ok)
    card = response.body[/content="([^"]+)" property="og:image"/, 1]
    expect(CGI.unescapeHTML(card)).to end_with("/SMIL'BAD-O.D'O.png")
    expect(structured('VisualArtwork')['image']).to end_with("/SMIL'BAD-O.D'O.png")
  end

  it 'has no card to draw for a tag without points' do
    empty = FactoryBot.create(:tag, data: '<gml><tag><drawing></drawing></tag></gml>')
    get "/data/#{empty.id}/card.png"
    expect(response).to have_http_status(:not_found)
  end

  # Every JSON-LD block on the current page, parsed.
  def structured_data
    response.parsed_body.css('script[type="application/ld+json"]').map { |node| JSON.parse(node.text) }
  end

  def structured(type)
    structured_data.find { |data| data['@type'] == type }
  end

  def breadcrumb_names
    structured('BreadcrumbList')['itemListElement'].map { |item| item['name'] }
  end

  it 'describes the archive as a dataset, a tag as a work and an app as software' do # rubocop:disable RSpec/MultipleExpectations
    get '/data'
    dataset = structured('Dataset')
    expect(dataset).to include('@id' => 'http://www.example.com/data#dataset', 'url' => 'http://www.example.com/data',
                               'description' => a_string_matching('Motion-captured graffiti'), 'license' => %r{\Ahttps://})
    expect(dataset['creator']).to include('@type' => 'Organization', 'name' => 'Free Art and Technology Lab',
                                          'url' => 'https://fffff.at')
    expect(structured('CollectionPage').dig('mainEntity', 'itemListElement', 0, 'item', 'url'))
      .to eq("http://www.example.com/data/#{@tag.id}")
    expect(breadcrumb_names).to eq(%w[000000book Data])
    get "/data/#{@tag.id}"
    expect(structured('VisualArtwork')).to be_present
    get visualization_path(@app)
    expect(structured('SoftwareApplication')).to include('name' => @app.name, 'url' => visualization_url(@app))
    expect(breadcrumb_names).to eq(['000000book', 'Applications', @app.name])
  end

  it 'redirects numeric and outdated app links to the current name' do
    [@app.id, "#{@app.id}-old-name"].each do |id|
      get "/apps/#{id}?ref=one%20two"
      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to("/apps/#{@app.id}-tag-ascii?ref=one%20two")
    end
  end

  it 'keeps pagination when redirecting a writer archive without redirecting data filters' do
    user = @tag.user
    get "/users/#{user.id}/tags?page=2"
    expect(response).to redirect_to("/users/#{user.login}/tags?page=2")
    follow_redirect!
    expect(response).to have_http_status(:ok)

    get "/data?user_id=#{user.id}"
    expect(response).to have_http_status(:ok)
  end

  it 'describes a tag as a work with its maker, files, views and place in the dataset' do # rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
    tag = FactoryBot.create(:tag, author: 'SEEN', title: 'SEEN 3', location: 'New York', gml_keywords: 'nyc, subway',
                                  views_count: 41, data: <<~GML)
                                    <gml><tag><drawing>
                                      <stroke><pt><x>0</x><y>0</y><time>0</time></pt><pt><x>1</x><y>1</y><time>2.5</time></pt></stroke>
                                      <stroke><pt><x>0</x><y>1</y><time>3</time></pt></stroke>
                                    </drawing></tag></gml>
                                  GML
    get "/data/#{tag.id}"
    html = response.parsed_body
    work = structured('VisualArtwork')
    url = "http://www.example.com/data/#{tag.id}"

    expect(html.at_css('title').text).to start_with("SEEN 3, tag ##{tag.id} by SEEN, drawn with TestApp")
    expect(html.at_css('meta[name="description"]')['content'])
      .to eq("SEEN 3, graffiti tag ##{tag.id} by SEEN, drawn with TestApp in #{tag.created_at.year}: " \
             '2 strokes, 3 points, and 3.0 seconds. Replay it or download the GML.')
    expect(work).to include('name' => "SEEN 3, tag ##{tag.id}", 'url' => url, 'artform' => 'Graffiti tag',
                            'keywords' => %w[nyc subway], 'dateCreated' => tag.created_at.iso8601,
                            'image' => "#{url}/card.png")
    expect(work['creator']).to eq('@type' => 'Person', 'name' => 'SEEN')
    expect(work['contributor']).to include('name' => tag.user.login, 'url' => "http://www.example.com/users/#{tag.user.login}")
    expect(work['contentLocation']).to eq('@type' => 'Place', 'name' => 'New York')
    expect(work['encoding'].pluck('contentUrl')).to eq(["#{url}.gml", "#{url}.json"])
    expect(work['interactionStatistic']).to include('userInteractionCount' => 41)
    expect(work['isPartOf']).to eq('@id' => 'http://www.example.com/data#dataset')
    expect(breadcrumb_names).to eq(['000000book', 'Data', "SEEN 3, tag ##{tag.id}"])

    # What a crawler that runs no JavaScript reads in the page itself.
    expect(html.at_css('link[rel="alternate"][type="application/xml"]')['href']).to eq("#{url}.gml")
    expect(html.at_css('link[rel="alternate"][type="application/json"]')['href']).to eq("#{url}.json")
    expect(html.at_css('.player__meta').text).to eq('2 strokes  //  3 pts  //  03.00s')
    expect(html.at_css('.player__context time')['datetime']).to eq(tag.created_at.iso8601)
    expect(html.css('.actions a').pluck('href')).to include("/data/#{tag.id}.gml", "/data/#{tag.id}.json")
    expect(html.at_css('noscript').inner_html).to include("/data/#{tag.id}/card.png")
  end

  it 'places a tag browsed from a collection in that collection' do
    stub_const('Tag::NYC', [@tag.id])
    get "/data/#{@tag.id}", params: { set: 'nyc' }
    expect(structured('VisualArtwork')['isPartOf'].first).to include('name' => 'NYC', 'url' => 'http://www.example.com/data/nyc')
    expect(breadcrumb_names).to eq(['000000book', 'NYC', "Tag ##{@tag.id}"])
  end

  it 'offers a keyword search that finds a keyword anywhere in the list' do
    tagged = FactoryBot.create(:tag, gml_keywords: 'some,gml,keywords')
    get '/'
    site = structured_data.find { |data| data['@graph'] }['@graph'].find { |node| node['@type'] == 'WebSite' }
    template = site.dig('potentialAction', 'target', 'urlTemplate')
    expect(template).to eq('http://www.example.com/data?keywords={search_term_string}')

    get URI(template.sub('{search_term_string}', 'gml')).request_uri
    expect(response.parsed_body.css('.tag-grid a.tag-card').map do |card|
      URI(card['href']).path
    end).to eq(["/data/#{tagged.id}"])
  end

  it 'describes a writer as a person with their tags, and hides an empty profile from search' do # rubocop:disable RSpec/MultipleExpectations
    user = @tag.user
    user.update!(name: 'Jay Dubs', website: 'example.com', tagline: 'Writes on walls')
    get "/users/#{user.login}"
    profile = structured('ProfilePage')
    expect(profile['mainEntity']).to include('@type' => 'Person', 'name' => 'Jay Dubs', 'alternateName' => user.login,
                                             'sameAs' => 'http://example.com', 'description' => 'Writes on walls')
    expect(profile.dig('mainEntity', 'agentInteractionStatistic', 'userInteractionCount')).to eq(1)
    expect(structured('ItemList')['itemListElement'].map { |item| item.dig('item', 'url') })
      .to eq(["http://www.example.com/data/#{@tag.id}"])
    expect(breadcrumb_names).to eq(['000000book', 'Writers', user.login])
    expect(response.parsed_body.at_css('meta[name="robots"]')['content']).to start_with('index')

    get "/users/#{FactoryBot.create(:user).login}"
    expect(response.parsed_body.at_css('meta[name="robots"]')['content']).to start_with('noindex')
  end

  it 'credits the team on the about page' do
    get '/about'
    page = structured('AboutPage')
    expect(page.dig('about', '@type')).to eq('Organization')
    expect(page.dig('about', 'member').pluck('name')).to include('Jamie Wilkinson', 'Evan Roth')
  end

  it 'keeps forms and private pages out of search results' do
    %w[/login /forgot_password].each do |path|
      get path
      expect(response.parsed_body.at_css('meta[name="robots"]')['content']).to start_with('noindex'), path
    end
  end

  it 'gives a later page of a list its own canonical' do
    FactoryBot.create_list(:tag, 15)
    get '/data', params: { page: 2, per_page: 15, has: '' }
    expect(response.parsed_body.at_css('link[rel="canonical"]')['href']).to eq('http://www.example.com/data?page=2')
    get '/users', params: { page: 2 }
    expect(response.parsed_body.at_css('link[rel="canonical"]')['href']).to eq('http://www.example.com/users?page=2')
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
      expect(elements.map { |item| item.dig('item', 'name') }).to eq(members.map { |tag| "Tag ##{tag.id} by JDUBS" })
      expect(html.css('.tag-grid a.tag-card').map { |node| URI.parse(node['href']).path }).to eq(paths)
      next unless page == 1

      next_page = URI.parse(html.at_css('a[rel="next"]')['href'])
      expect(next_page.path).to eq('/data/tempt1')
      expect(Rack::Utils.parse_query(next_page.query)).to include('page' => '2')
    end
  end

  it 'includes canonical collection entry points in the sitemap without a duplicate featured URL' do # rubocop:disable RSpec/MultipleExpectations
    get '/sitemaps/pages.xml'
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

  it 'has a web manifest, and an llms.txt that points at the markdown' do # rubocop:disable RSpec/MultipleExpectations
    get '/manifest.json'
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['icons']).to be_present

    get '/llms.txt'
    expect(response.body).to include('.md').and include('preview=1')
    expect(response.body).to include('[NYC](http://www.example.com/data/nyc)').and include('/sitemap.xml')

    get '/llms-full.txt'
    expect(response.media_type).to eq('text/plain')
    expect(response.body).to start_with('# 000000book').and include("# Downloading GML\n")
  end

  it 'welcomes AI crawlers under the same rules as everyone else' do
    # A crawler obeys only the group naming it, so a group of its own would
    # drop the disallows that keep crawlers off the expensive URLs.
    groups = []
    Rails.public_path.join('robots.txt').read.lines.map(&:strip).grep(/\A[A-Za-z-]+:/).each do |line|
      field, value = line.split(':', 2).map(&:strip)
      next if field == 'Sitemap'

      groups << { agents: [], rules: [] } if field == 'User-agent' && (groups.empty? || groups.last[:rules].any?)
      field == 'User-agent' ? groups.last[:agents] << value : groups.last[:rules] << line
    end
    expect(groups.size).to eq(1)
    expect(groups.first[:agents]).to include('GPTBot', 'ClaudeBot', 'Googlebot', '*')
    expect(groups.first[:rules]).to include('Disallow: /random', 'Disallow: /data?')
  end
end
