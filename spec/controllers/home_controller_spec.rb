require 'rails_helper'

describe HomeController do
  render_views

  before do
    request.env["rack.url_scheme"] = "https"
  end

  it "/ works" do
    get :index
    expect(response.body).to include('Graffiti, captured in motion.')
    expect(response).to be_successful
  end

  it "rejects unsupported front-page formats without raising" do
    get :index, format: :json

    expect(response).to have_http_status(:not_acceptable)
  end

  it "serves wildcard Accept requests as HTML" do
    request.accept = "*/*"
    get :index

    expect(response).to be_successful
  end

  describe "the front page" do
    it "keeps the featured order and randomly chooses the tag in the player" do
      first, second = FactoryBot.create_list(:tag, 2)
      stub_const('Tag::FEATURED', [first.id, second.id])
      allow(controller).to receive(:rand).with(2).and_return(1)

      get :index

      expect(assigns(:tags).to_a).to eq([first, second])
      expect(assigns(:tag)).to eq(second)
      expect(response.body).to include('class="browse"')
      expect(response.body).to include('data-preview="/data/')
      expect(response.body).to include('page--quiet')
    end

    it "serves the set the tab asks for, and falls back to featured" do # rubocop:disable RSpec/MultipleExpectations
      stub_const('Tag::FEATURED', [])
      old = FactoryBot.create(:tag)
      new = FactoryBot.create(:tag, user: FactoryBot.create(:user, login: 'tempt1'))
      stub_const('Tag::NYC', [old.id])
      get :index, params: { set: 'latest' }
      expect(assigns(:tags).first(2)).to eq([new, old])
      get :index, params: { set: 'nyc' }
      expect(assigns(:tags)).to eq([old])
      get :index, params: { set: 'tempt1' }
      expect(assigns(:tags)).to eq([new])
      get :index, params: { set: 'bogus' }
      expect(assigns(:set)).to eq('featured')
      current = response.parsed_body.at_css('nav[aria-label="Archive"] a[aria-current="page"]')
      expect(current['href']).to eq(root_path)
      expect(response.body).not_to include('href="/?set=popular"')
    end

    it "supplies the selected tag's final image" do
      pictured = FactoryBot.create(:tag)
      pictured.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
      drawing = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [pictured.id, drawing.id])

      get :index, params: { tag: pictured.id }
      html = response.parsed_body
      final = html.at_css('.player__stage > a.player__final[data-player-final]')
      expect(final.key?('hidden')).to be(false)
      expect(final.at_css('img')['src']).to eq(html.at_css('.tag-card')['data-player-image'])
      expect(final['href']).to eq(final.at_css('img')['src'])
      expect(html.css('.tag-card').last['data-player-image']).to be_nil
    end

    it "hides the final image for tags without one" do
      drawing = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [drawing.id])
      get :index, params: { tag: drawing.id }
      final = response.parsed_body.at_css('.player__stage > a.player__final[data-player-final]')
      expect(final.key?('hidden')).to be(true)
      expect(final.at_css('img')).to be_nil
    end

    it "plays the tag ?tag= asks for" do
      chosen = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [chosen.id])
      get :index, params: { tag: chosen.id }
      expect(assigns(:tag)).to eq(chosen)
      expect(response.body).to match(%r{<a[^>]*aria-current="true"[^>]*href="/data/#{chosen.id}\?set=featured"})
    end

    it "keeps an unrelated ?tag selection inside the requested collection" do
      featured = FactoryBot.create(:tag)
      unrelated = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [featured.id])

      get :index, params: { tag: unrelated.id }

      expect(assigns(:tag)).to eq(featured)
      html = response.parsed_body
      expect(html.at_css('.tag-card')['href']).to eq(tag_path(featured, set: 'featured'))
      expect(html.at_css('[data-browse-open]')['href']).to eq(tag_path(featured, set: 'featured'))
    end

    it "keeps only the normalized collection and page on dedicated browsing links" do
      tags = FactoryBot.create_list(:tag, 31)
      get :index, params: { set: 'latest', page: 2, app: 'ignored', arbitrary: 'ignored' }

      html = response.parsed_body
      expect(html.at_css('.tag-card')['href']).to eq(tag_path(tags.first, set: 'latest', page: 2))
      expect(html.at_css('[data-browse-open]')['href']).to eq(tag_path(tags.first, set: 'latest', page: 2))
    end

    it "wraps the embedded player's navigation within the displayed grid" do
      first, second = FactoryBot.create_list(:tag, 2)
      stub_const('Tag::FEATURED', [first.id, second.id])
      get :index, params: { tag: first.id }

      html = response.parsed_body
      expect(html.at_css('[data-browse-prev]')['href']).to eq(tag_path(second, set: 'featured'))
      expect(html.at_css('[data-browse-next]')['href']).to eq(tag_path(second, set: 'featured'))
      expect(html.css('.tag-card').pluck('data-tag-id')).to eq([first.id.to_s, second.id.to_s])
    end

    it "does not offer embedded grid navigation for a single tag" do
      only = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [only.id])
      get :index

      html = response.parsed_body
      expect(html.at_css('a[data-browse-prev]')).to be_nil
      expect(html.at_css('a[data-browse-next]')).to be_nil
    end
  end

  it "/upload explains how to make a tag and lets you draw one" do
    get :upload
    expect(response).to be_successful
    expect(response.body).to include('Fat Tag')
    expect(response.body).to include('data-gml-recorder')
  end

  it "/about works" do
    get :about
    expect(response.body).to include('About')
    expect(response).to render_template('home/about')
    expect(response).to be_successful
  end

  it "/activity skips notifications whose subject model is gone" do
    tag = FactoryBot.create(:tag)
    Notification.insert!({ subject_type: 'Comment', subject_id: '1', verb: 'created' }) # rubocop:disable Rails/SkipsModelValidations
    get :activity
    expect(response).to be_successful
    expect(assigns(:notifications).map(&:subject)).to contain_exactly(tag.user, tag)
  end

  describe "pagination parameter validation" do
    # Test the controller logic without hitting the views
    controller described_class do
      def test_pagination_params
        @page, @per_page = pagination_params
        render plain: @page.to_s
      end
    end

    before do
      routes.draw { get 'test_pagination_params' => 'home#test_pagination_params' }
    end

    it "handles malicious page parameters safely" do
      get :test_pagination_params, params: { page: "'" }
      expect(response.body).to eq("1")
    end

    it "handles XSS attempt in page parameter" do
      get :test_pagination_params, params: { page: "<script>alert('XSS')</script>" }
      expect(response.body).to eq("1")
    end

    it "handles SQL injection attempt in page parameter" do
      get :test_pagination_params, params: { page: "'; DROP TABLE users; --" }
      expect(response.body).to eq("1")
    end

    it "handles valid page numbers" do
      get :test_pagination_params, params: { page: "2" }
      expect(response.body).to eq("2")
    end

    it "handles missing page parameter" do
      get :test_pagination_params
      expect(response.body).to eq("1")
    end

    it "handles zero and negative numbers" do
      get :test_pagination_params, params: { page: "0" }
      expect(response.body).to eq("1")

      get :test_pagination_params, params: { page: "-5" }
      expect(response.body).to eq("1")
    end
  end
end
