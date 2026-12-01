require 'rails_helper'

RSpec.describe "Docs", type: :request do
  describe "GET /docs" do
    it "renders the index from docs/README.md" do
      get '/docs'

      expect(response).to be_successful
      expect(response.body).to include('Graffiti Markup Language (GML)')
    end

    it "rewrites relative .md links onto /docs so they do not 404" do
      get '/docs'

      expect(response.body).to include('href="/docs/api/downloading-gml"')
      # The "Edit on GitHub" link legitimately ends in .md, so only internal
      # hrefs are checked here.
      expect(response.body).not_to match(%r{href="(?!https?://)[^"]*\.md"})
    end

    it "introduces GML before the API with accessible, server-rendered content" do
      get '/docs'

      page = response.parsed_body
      article = page.at_css('.docs__body')
      expect(page.css('h1').size).to eq(1)
      expect(article.at_css('img[src="/images/000000book-handshake.jpg"]')['alt']).to be_present
      expect(article.css('a').pluck('href')).to include('/docs/api', '/data', '/upload', '/validator')
      expect(article.at_css('a[href*="web.archive.org"]')).to be_present
      expect(page.css('.docs__nav h1, .docs__nav h2, .docs__nav h3, .docs__nav h4')).to be_empty
    end

    it "keeps the replay consistent with the XML example" do
      get '/docs'

      page = response.parsed_body
      xml = Nokogiri::XML(page.at_css('.docs__body pre code').text) { |config| config.strict.nonet }
      points = xml.xpath('/gml/tag/drawing/stroke/pt').map do |point|
        %w[x y time].map { |coordinate| point.at_xpath(coordinate).text.to_f }
      end
      demo = page.at_css('#gml-demo').parent
      payload = JSON.parse(demo.at_css('script[type="application/json"]').text)

      expect(xml.at_xpath('/gml')['spec']).to eq('1.0')
      expect(payload.fetch('strokes')).to eq([{ 'points' => points }])
      expect(demo.at_css('[data-gml-player] canvas')['aria-label']).to be_present
    end

    it "keeps the introduction and XML available as markdown" do
      get '/docs.md'

      expect(response).to be_successful
      expect(response.media_type).to eq('text/markdown')
      expect(response.body).to include('# Graffiti Markup Language (GML)', '<gml spec="1.0">')
      expect(response.body).not_to include('<canvas')
    end
  end

  describe "GET /docs/*path" do
    it "renders a nested page" do
      get '/docs/api/uploading-gml'

      expect(response).to be_successful
      expect(response.body).to include('Uploading GML')
    end

    it "serves a directory as its README" do
      get '/docs/api'

      expect(response).to be_successful
      expect(response.body).to include('The 000000book API')
      page = response.parsed_body
      expect(page.at_css('.docs__body a[href="/docs"]').text).to eq('What is GML?')
      expect(page.css('.docs__demo')).to be_empty
    end

    # The slug comes straight off the URL, so `..` must not reach the rest of
    # the app. config/master.key and credentials.yml.enc live two levels up.
    it "refuses to escape docs/" do
      ['/docs/../config/master.key', '/docs/../../etc/passwd',
       '/docs/../Gemfile', '/docs/%2e%2e/config/database'].each do |path|
        get path
        expect(response).to have_http_status(:not_found), "#{path} was served"
      end
    end

    it "404s an unknown page rather than raising" do
      get '/docs/nope'

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('No such page')
    end

    it "does not publish internal runbooks" do
      ['/docs/deployment', '/docs/deployment.md', '/docs/operations', '/docs/operations.md'].each do |path|
        get path
        expect(response).to have_http_status(:not_found), "#{path} was served"
      end
    end
  end

  describe "GET /api" do
    it "redirects to the API docs" do
      get '/api'

      expect(response).to redirect_to('/docs/api')
    end
  end

  describe "GET /llms.txt" do
    it "serves plain text listing every docs page" do
      get '/llms.txt'

      expect(response).to be_successful
      expect(response.media_type).to eq('text/plain')
      expect(response.body).to include('# 000000book', '/docs/api/downloading-gml')
    end
  end
end
