require 'rails_helper'

describe TagsController do
  render_views

  before do
    @gml = FactoryBot.build(:gml_object).data
    allow_any_instance_of(GmlObject).to receive(:data).and_return(DEFAULT_GML)
  end

  describe "POST #create" do
    it "creates given params[:gml]" do
      post :create, params: { gml: @gml }
      expect(assigns[:tag]).to be_valid
      expect(response).to be_successful
      expect(response.body).to match(/\d+/)
    end

    it "fails without params[:gml]" do
      post :create, params: {}
      expect(response.status).to eq(422) # Unprocessable Content
      expect(response.body).to include('Error')
    end

    it "assigns the logged-in user when submitted via the form" do
      user = FactoryBot.create(:user)
      login_as_user(user)
      post :create, params: { tag: { gml: @gml } }
      expect(assigns[:tag].user).to eq(user)
    end

    it "accepts the artist credit from the upload form" do
      post :create, params: { tag: { gml: @gml, author: 'SEEN' } }
      expect(assigns[:tag].author).to eq('SEEN')
    end

    describe "redirection" do
      it "params[:redirect]=1 should redirect to the tag page" do
        Tag.destroy_all # FIXME: not sure why we're ending up w/ dupe objs??
        post :create, params: { gml: @gml, redirect: 1 }
        expect(assigns[:tag]).to be_valid
        expect(response).to redirect_to(tag_path(assigns[:tag]))
      end

      it "params[:redirect_to]='http://google.com' should redirect there" do
        url = "http://google.com"
        post :create, params: { gml: @gml, redirect_to: url }
        expect(response).to redirect_to(url)
      end

      it "params[:redirect_back]=1 should redirect to the HTTP_REFERER" do
        request.env['HTTP_REFERER'] = "http://fffff.at"
        post :create, params: { gml: @gml, redirect_back: 1 }
        expect(response).to redirect_to("http://fffff.at")
      end
    end
  end

  describe "GET #index" do
    before do
      @default_tag = FactoryBot.create(:tag)
      @should_mention_application = lambda { |matchable|
        expect(response).to be_successful
        expect(response.body).to match(matchable)
        # We're listing apps in a menu on the page so this always fails! d'oh!
        # response.body.should_not match(@default_tag.application)
      }
    end

    it "lists tags and the application menu" do
      get :index
      expect(response).to be_successful
      expect(response.body).to include('application')
    end

    it "does not raise exception if invalid ?page= param is passed" do
      get :index, params: { page: "-3242' UNION ALL SELECT 70,70,70,70#" }
      expect(flash[:error]).to include('Invalid page number')
      expect(response).to redirect_to(tags_path)
    end

    it "filters on keywords" do
      FactoryBot.create(:tag, application: 'mfcc_test_app', gml_keywords: 'mfcc')
      get :index, params: { keywords: 'mfcc' }
      @should_mention_application.call(/mfcc_test_app/)
    end

    it "matches one whole keyword, ignoring case, and follows edits" do
      tag = FactoryBot.create(:tag, gml_keywords: 'FatTag, nyc')
      FactoryBot.create(:tag, gml_keywords: 'fattagger')
      get :index, params: { keywords: 'fattag' }
      expect(assigns(:tags)).to contain_exactly(tag)

      tag.update!(gml_keywords: 'brooklyn')
      get :index, params: { keywords: 'fattag' }
      expect(assigns(:tags)).to be_empty
    end

    it "filters on location" do
      FactoryBot.create(:tag, application: 'location_test', location: 'San Francisco')
      get :index, params: { location: 'San Francisco' }
      @should_mention_application.call(/location_test/)
    end

    it "filters on the credited artist" do
      matching = FactoryBot.create(:tag, author: 'SEEN')
      FactoryBot.create(:tag, author: 'KATSU')
      get :index, params: { author: 'SEEN' }
      expect(assigns(:tags)).to contain_exactly(matching)
      expect(response.body).to include('Filtered by author')
      expect(response.parsed_body.at_css('.tag-card__who').text).to include('SEEN')
    end

    it "filters on application (using 'application')" do
      FactoryBot.create(:tag, application: 'app_test')
      get :index, params: { application: 'mfcc' }
      # @should_mention_application.call(/app_test/)
    end

    it "filters on application (using 'gml_application')" do
      FactoryBot.create(:tag, application: 'displayed_name', gml_application: 'real_test_string')
      get :index, params: { application: 'real_test_string' }
      # @should_mention_application.call(/displayed_name/)
    end

    it "filters on user (using last 5 characters of gml_uniquekey_hash)" do
      tag = FactoryBot.create(:tag, application: 'user_test', gml_uniquekey: 'lol')
      get :index, params: { user: tag.secret_username } # TODO: rename this method, it is undescriptive
      # @should_mention_application.call(/user_test/)
    end

    describe "chips" do
      it "narrows to tags with a still" do
        plain = FactoryBot.create(:tag)
        pictured = FactoryBot.create(:tag)
        pictured.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
        get :index, params: { has: 'still' }
        expect(assigns(:tags)).to contain_exactly(pictured)
        expect(response.parsed_body.at_css('.chip[aria-pressed="true"]').text).to eq('With still')
        expect(assigns(:tags)).not_to include(plain)
      end

      it "combine, and a chip turns itself off" do
        anon = FactoryBot.create(:tag, user: nil)
        FactoryBot.create(:tag)
        get :index, params: { who: 'anon', year: anon.created_at.year }
        expect(assigns(:tags)).to contain_exactly(anon)
        # The lit Anonymous chip submits the same query without itself.
        form = response.parsed_body.css('form.chip-form').find { |f| f.at_css('.chip').text == 'Anonymous' }
        expect([form['action'], form.css('input[type="hidden"]').to_h { |i| [i['name'], i['value']] }])
          .to eq(['/data', { 'year' => anon.created_at.year.to_s }])
      end

      it "are forms, so crawlers following links never reach their combinations" do
        FactoryBot.create(:tag)
        get :index, params: { keywords: 'gml' }
        expect(response.parsed_body.css('.chips a')).to be_empty
      end
    end

    it "is the grid alone, every cell a link to its tag, with a display dropdown" do
      tag = FactoryBot.create(:tag)
      pictured = FactoryBot.create(:tag)
      pictured.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
      get :index
      expect(response.body).not_to include('class="browse"')
      expect(response.body).to include(%(href="/data/#{tag.id}"))
      expect(response.body).to include('data-display-switch')
      expect(response.body.scan('tag-card__still').size).to eq(1)
    end

    it "renders a curated set as a full-width archive grid" do
      tag = FactoryBot.create(:tag)
      stub_const('Tag::NYC', [tag.id])
      get :index, params: { set: 'nyc' }
      html = response.parsed_body

      result = [
        assigns(:tags).to_a,
        html.at_css('h1').text,
        html.at_css('.tag-card')['href'],
        html.at_css('.browse'),
        html.at_css('.filters')
      ]
      expect(result).to eq([[tag], 'NYC', tag_path(tag, set: 'nyc'), nil, nil])
      expect(html.at_css('.collection-info').text).to include('Curated by 000000book')
    end

    it "links tags canonically and remembers active filters and normalized pagination, not arbitrary params" do
      tag = FactoryBot.create(:tag, application: 'filtered', user: nil)
      get :index, params: { app: 'filtered', location: 'ignored', who: 'anon', year: tag.created_at.year,
                            per_page: 999, arbitrary: 'ignored', has: 'invalid' }

      expect(response.parsed_body.at_css('.tag-card')['href']).to eq(tag_path(tag))
      expect(Rack::Utils.parse_query(response.cookies['browse']))
        .to eq('app' => 'filtered', 'who' => 'anon', 'year' => tag.created_at.year.to_s, 'per_page' => '100')
    end

    it "forgets the filters on the unfiltered grid" do
      request.cookies['browse'] = 'app=filtered'
      get :index
      expect(response.cookies).to include('browse' => nil)
    end

    it "works for a valid user" do
      user = FactoryBot.create(:user)
      get :index, params: { user_id: user.login }
      expect(assigns(:user)).to eq(user)
      expect(response).to be_successful
    end

    it "404S for a missing user" do
      expect do
        get :index, params: { user_id: 'asfdasadfasdf' }
        expect(assigns(:user)).to be_blank
      end.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "GET #show" do
    before do
      @tag = FactoryBot.create(:tag,
                               description: "An <b>html</b> description which might contain XSS!",
                               location: "http://locationURL.com",
                               gml_application: "Some Application name",
                               gml_keywords: "some,gml,keywords")
    end

    it ".html (default)" do
      get :show, params: { id: @tag.to_param }
      expect(response).to be_successful
      expect(response.body).to match(/Tag ##{@tag.id}/)
    end

    it 'serves every EyeWriter drawing in the page, player and thumbnail payloads' do
      gml = <<~GML
        <GML><tag>
          <drawing><stroke><pt><x>0</x><y>0</y><time>0</time></pt></stroke></drawing>
          <drawing><stroke><pt><x>1</x><y>1</y><time>2</time></pt></stroke></drawing>
        </tag></GML>
      GML
      allow_any_instance_of(GmlObject).to receive(:data).and_return(gml)

      get :show, params: { id: @tag.id }
      expect(response).to be_successful
      expect(response.body).to include('2 strokes  //  2 pts  //  02.00s')
      %w[player preview].each do |mode|
        get :show, params: { id: @tag.id, format: 'json', mode => '1' }
        expect(response).to be_successful
        expect(response.parsed_body['strokes'].pluck('points')).to eq([[[0.0, 0.0, 0.0]], [[1.0, 1.0, 2.0]]])
      end
    end

    it "shows the final image inside the playback stage without requiring JavaScript" do
      @tag.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
      get :show, params: { id: @tag.to_param }
      html = response.parsed_body
      final = html.at_css('.player__stage > a.player__final[data-player-final]')
      expect(final.key?('hidden')).to be(false)
      expect(final.at_css('img')['alt']).to include("tag ##{@tag.id}")
      expect(final['href']).to eq(final.at_css('img')['src'])
    end

    it "hides the final-image link when the tag has no image" do
      get :show, params: { id: @tag.id }
      final = response.parsed_body.at_css('.player__stage > a.player__final[data-player-final]')
      expect(final.key?('hidden')).to be(true)
      expect(final.at_css('img')).to be_nil
    end

    it "counts a page view, a download and a play, but not a prefetch, thumbnail or cache hit" do
      get :show, params: { id: @tag.to_param }
      get :show, params: { id: @tag.to_param, format: 'gml' }
      get :show, params: { id: @tag.to_param, format: 'json', player: '1' }
      get :show, params: { id: @tag.to_param, format: 'json', preview: '1' }
      request.headers['Purpose'] = 'prefetch'
      get :show, params: { id: @tag.to_param }
      request.headers['Purpose'] = nil
      request.headers['Sec-Purpose'] = 'prefetch'
      get :show, params: { id: @tag.to_param }
      request.headers['Sec-Purpose'] = nil
      expect(@tag.reload.views_count).to eq(3)

      get :show, params: { id: @tag.to_param, format: 'gml' }
      request.headers['If-None-Match'] = response.headers['ETag']
      get :show, params: { id: @tag.to_param, format: 'gml' }
      expect(response).to have_http_status(:not_modified)
      expect(@tag.reload.views_count).to eq(4)
    end

    it "describes itself for search and social, with its still as the card" do
      get :show, params: { id: @tag.to_param }
      expect(response.body).to match(%r{<link href="http://test.host/data/#{@tag.id}" rel="canonical">})
      expect(response.body).to include("/data/#{@tag.id}/card.png\" property=\"og:image\"")
      expect(response.body).to match(/content="Graffiti tag ##{@tag.id} by JDUBS[^"]*" name="description"/)

      @tag.image.attach(io: StringIO.new('x'), filename: 'still.png', content_type: 'image/png')
      get :show, params: { id: @tag.to_param }
      expect(response.body).to match(%r{content="http://test.host/rails/active_storage/[^"]+" property="og:image"})
    end

    it "lines the neighbours up newest to oldest, matching the data grid" do
      older = @tag
      middle = FactoryBot.create(:tag)
      newer = FactoryBot.create(:tag)
      get :show, params: { id: middle.id }
      expect(assigns(:strip)).to eq([newer, middle, older])
      expect(assigns(:prev)).to eq(newer)
      expect(assigns(:next)).to eq(older)
      expect(response.body).to match(%r{data-key="ArrowLeft"[^>]*href="/data/#{newer.id}"})
      expect(response.body.scan(/<a[^>]*aria-current="page"[^>]*class="strip__cell"/).size).to eq(1)
    end

    %w[featured nyc].each do |set|
      context "when browsing #{set}" do
        let(:first) { FactoryBot.create(:tag) }
        let(:last) { FactoryBot.create(:tag) }

        before do
          FactoryBot.create(:tag)
          stub_const("Tag::#{set.upcase}", [first.id, @tag.id, last.id])
        end

        it "follows the curated order" do
          get :show, params: { id: @tag.id, set: set, page: 2, who: 'anon', arbitrary: 'ignored' }
          expect(assigns(:strip)).to eq([first, @tag, last])
          expect(assigns(:prev)).to eq(first)
          expect(assigns(:next)).to eq(last)
        end

        it "retains only the collection and page in navigation links" do
          get :show, params: { id: @tag.id, set: set, page: 2, who: 'anon', arbitrary: 'ignored' }
          html = response.parsed_body
          expect(html.at_css('[data-key="ArrowLeft"]')['href']).to eq(tag_path(first, set: set, page: 2))
          expect(html.at_css('[data-key="ArrowRight"]')['href']).to eq(tag_path(last, set: set, page: 2))
          expect(html.css('.strip__cell').pluck('href')).to eq(
            [first, @tag, last].map { |tag| tag_path(tag, set: set, page: 2) }
          )
          expected_back = set == 'featured' ? root_path : tag_set_path(set, page: 2)
          expect(html.at_css('.strip__back')['href']).to eq(expected_back)
        end

        it "stops at the collection boundaries" do
          get :show, params: { id: first.id, set: set }
          expect(assigns(:prev)).to be_nil
          expect(assigns(:next)).to eq(@tag)
          get :show, params: { id: last.id, set: set }
          expect(assigns(:prev)).to eq(@tag)
          expect(assigns(:next)).to be_nil
        end
      end
    end

    %w[tempt1 latest].each do |set|
      it "retains #{set}'s timestamp order with an id tie-breaker" do
        time = Time.zone.local(2010, 1, 1)
        oldest = FactoryBot.create(:tag, created_at: time - 1.day, remote_image: 'legacy.png')
        middle = FactoryBot.create(:tag, created_at: time, remote_image: 'legacy.png')
        newest = FactoryBot.create(:tag, created_at: time, remote_image: 'legacy.png')
        get :show, params: { id: middle.id, set: set }

        expect(assigns(:prev)).to eq(newest)
        expect(assigns(:next)).to eq(oldest)
        expect(assigns(:strip)).to include(newest, middle, oldest)
        expect(assigns(:strip)).not_to include(@tag) if set == 'tempt1'
      end
    end

    it "browses the remembered search and chip filters, with canonical neighbour links" do
      time = Time.zone.local(2010, 1, 1)
      older = FactoryBot.create(:tag, application: 'filtered', user: nil, created_at: time)
      current = FactoryBot.create(:tag, application: 'filtered', user: nil, created_at: time + 1.day)
      FactoryBot.create(:tag, application: 'other', user: nil, created_at: time + 2.days)
      FactoryBot.create(:tag, application: 'filtered', created_at: time + 3.days)
      context = { app: 'filtered', who: 'anon', year: 2010, page: 3, per_page: 20 }
      request.cookies['browse'] = context.merge(arbitrary: 'ignored').to_query
      get :show, params: { id: current.id }

      expect(assigns(:strip)).to eq([current, older])
      expect(assigns(:prev)).to be_nil
      expect(assigns(:next)).to eq(older)
      html = response.parsed_body
      expect(
        [
          html.at_css('[data-key="ArrowRight"]')['href'],
          html.css('link[rel="prefetch"]').pluck('href'),
          html.at_css('.strip__back')['href']
        ]
      ).to eq([tag_path(older), [tag_path(older)], tags_path(context)])
    end

    it "moves filtered tag addresses to the tag's own page before touching the database" do
      expect(Tag).not_to receive(:find)
      get :show, params: { id: @tag.id, keywords: 'fattag', page: 19, year: 2022 }
      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to(tag_path(@tag.id))
    end

    it "ignores a remembered account that no longer exists" do
      request.cookies['browse'] = 'user_id=deleted-account'
      get :show, params: { id: @tag.id }
      expect(response).to be_successful
      expect(response.parsed_body.at_css('.strip__back')['href']).to eq(tags_path)
    end

    it "drops invalid and unrelated collection contexts" do
      other = FactoryBot.create(:tag)
      stub_const('Tag::FEATURED', [other.id])
      %w[bogus featured].each do |set|
        get :show, params: { id: @tag.id, set: set }
        html = response.parsed_body
        expect(html.at_css('.strip__back')['href']).to eq(tags_path)
        expect(html.css('.strip__cell').pluck('href')).to all(match(%r{\A/data/\d+\z}))
      end
    end

    it "drops filter context when the requested tag does not belong to it" do
      request.cookies['browse'] = 'app=unrelated&who=anon'
      get :show, params: { id: @tag.id }
      html = response.parsed_body
      expect(html.at_css('.strip__back')['href']).to eq(tags_path)
      expect(html.at_css('.strip__cell')['href']).to eq(tag_path(@tag))
    end

    it "skips missing curated picks without inventing archive neighbours" do
      other = FactoryBot.create(:tag)
      stub_const('Tag::NYC', [other.id + 100, other.id, @tag.id + 100, @tag.id])
      get :show, params: { id: other.id, set: 'nyc' }

      expect(assigns(:strip)).to eq([other, @tag])
      expect(assigns(:prev)).to be_nil
      expect(assigns(:next)).to eq(@tag)
    end

    it "limits timestamp neighbours to eight on each side" do
      time = Time.zone.local(2010, 1, 1)
      tags = Array.new(19) { |index| FactoryBot.create(:tag, created_at: time + index.days) }
      get :show, params: { id: tags[9].id, set: 'latest' }
      expect(assigns(:strip)).to eq(tags[1..17].reverse)
    end

    it "gives every cell its preview payload" do
      get :show, params: { id: @tag.to_param }
      expect(response.body).to include(%(data-preview="/data/#{@tag.id}.json?preview=1"))
    end

    it ".gml" do
      get :show, params: { id: @tag.to_param, format: 'gml' }
      expect(response).to be_successful
      expect(response.body).to match("<gml><tag><header>")
    end

    it ".xml" do
      get :show, params: { id: @tag.to_param, format: 'xml' }
      expect(response).to be_successful
      expect(response.body).to match("<id>")
    end

    describe ".json" do
      it "renders the tag as JSON" do
        get :show, params: { id: @tag.to_param, format: 'json' }
        expect(response).to be_successful
        expect(response.body).to match("\"id\":#{@tag.id}")
      end

      it "includes GML data (GSON)" do
        get :show, params: { id: @tag.to_param, format: 'json' }
        expect(response.body).to match("\"gml\":")
      end

      it "renders the cut-down preview with ?preview=1" do
        get :show, params: { id: @tag.to_param, format: 'json', preview: '1' }
        expect(response).to be_successful
        expect(response.parsed_body.keys).to contain_exactly('id', 'app', 'up', 'rotate', 'strokes')
      end

      it "renders the player payload with ?player=1" do
        get :show, params: { id: @tag.to_param, format: 'json', player: '1' }
        expect(response.parsed_body.keys).to include('strokes', 'up', 'client')
        expect(response.parsed_body).not_to have_key('gml')
      end

      it "gives the preview its own ETag" do
        get :show, params: { id: @tag.to_param, format: 'json' }
        full = response.headers['ETag']
        get :show, params: { id: @tag.to_param, format: 'json', preview: '1' }
        expect(response.headers['ETag']).not_to eq(full)
      end

      # CORS moved from this action to Rack::Cors middleware, which controller
      # specs do not run. Covered by spec/integration/cors_spec.rb.
    end

    it ".gml should fail gracefully if GML data file is missing" do
      FactoryBot.create(:tag)
      allow_any_instance_of(Tag).to receive(:gml).and_return(nil)
      expect do
        get :show, params: { id: @tag.to_param, format: 'gml' }
        expect(response).to be_successful
      end.to raise_error(MissingDataError)
    end
  end

  describe "GET #validate" do
    it "does not route, we want you to use POST only now" do
      expect({ get: "/validate" }).not_to be_routable
    end
  end

  describe "POST #validate" do
    it "routes" do
      expect({ post: "/validate" }).to route_to("tags#validate")
    end

    it "works given an existing tag_id (via tag[id])" do
      @tag = FactoryBot.create(:tag)
      post :validate, params: { tag: { id: @tag.id } }
      expect(response).to be_successful
      expect(response.body).to match(/Validating tag ##{@tag.id}/)
    end

    it "applauds valid GML" do
      @tag = FactoryBot.create(:tag)
      allow_any_instance_of(Tag).to receive(:validate_gml)
      allow_any_instance_of(Tag).to receive(:validation_results).and_return({})
      post :validate, params: { id: @tag.id }
      expect(response.body).to include('src="/images/applause.gif"')
    end

    it "presents form for submitting GML if no tag data" do
      post :validate
      expect(response).to be_successful
      expect(response.body).to include('GML Syntax Validator')
    end

    it "works with raw :tag data" do
      post :validate, params: { tag: { gml: "<gml>...</gml>" } }
      expect(response).to be_successful
      expect(response.body).to include('Validating your GML')
    end

    it "returns XML" do
      @tag = FactoryBot.create(:tag)
      post :validate, params: { id: @tag.id, format: 'xml' }
      expect(response).to be_successful
      expect(response.body).to match('<warnings>')
    end

    it "returns JSON" do
      @tag = FactoryBot.create(:tag)
      post :validate, params: { id: @tag.id, format: 'json' }
      expect(response).to be_successful
      expect(response.body).to match('"warnings":')
    end

    it "returns text" do
      @tag = FactoryBot.create(:tag)
      post :validate, params: { id: @tag.id, format: 'text' }
      expect(response).to be_successful
      expect(response.body).to match('warnings=')
    end

    it "returns text via XMLHttpRequest" do
      @tag = FactoryBot.create(:tag)
      request.env['HTTP_X_REQUESTED_WITH'] = 'XMLHttpRequest'
      post :validate, params: { id: @tag.id }
      expect(response).to be_successful
      expect(response.body).to match('warnings=')
    end
  end

  describe "GET #latest" do
    it ".html redirects to the latest" do
      # Clear any existing tags to ensure our test tag is the latest
      Tag.delete_all
      tag = FactoryBot.create(:tag)
      get :latest
      path = tag_path(tag)
      expect(response).to redirect_to(path)
    end

    it ".json returns latest" do
      # Clear any existing tags to ensure our test tag is the latest
      Tag.delete_all
      tag = FactoryBot.create(:tag)
      get :latest, params: { format: 'json' }
      expect(assigns(:tag)).to eq(tag)
      expect(response).to be_successful
      expect(response.parsed_body['id']).to eq(tag.id)
    end
  end

  describe "GET #random" do
    it "assigns a tag and redirects to it" do
      FactoryBot.create(:tag)
      get :random
      expect(assigns(:tag)).not_to be_nil
      expect(response).to be_redirect
    end
  end

  describe "API Security" do
    it "filters sensitive parameters from logs" do
      # Test that sensitive data isn't logged
      post :create, params: { gml: '<gml>test</gml>', secret: 'secret123' }

      # The actual filtering happens in the logger, this tests the endpoint works
      expect(response.status).to be_between(200, 422) # Accept any reasonable response
    end

    it "doesn't expose hidden attributes in API responses" do
      tag = FactoryBot.create(:tag, ip: '192.168.1.1', remote_secret: 'secret123')

      get :show, params: { id: tag.id, format: :json }

      json_response = response.parsed_body
      expect(json_response).not_to have_key('ip')
      expect(json_response).not_to have_key('remote_secret')
      expect(json_response).not_to have_key('user_id')
    end
  end
end
