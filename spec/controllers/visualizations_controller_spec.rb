require 'rails_helper'

describe VisualizationsController do
  render_views

  before do
    @visualization = create(:visualization)
  end

  describe "GET #index" do
    it "routes from GET /apps" do
      { get: "/apps" }.should route_to("visualizations#index")
    end

    it "lists approved visualizations with pagination defaults" do
      @visualization.update!(approved_at: Time.current)
      get :index
      expect(response).to be_successful
      expect(assigns(:visualizations)).to be_present
      expect(assigns(:page)).to eq(1)
      expect(assigns(:per_page)).to eq(20)
    end

    it "renders an app that has no website" do
      @visualization.update!(approved_at: 1.hour.ago, website: nil)
      get :index
      expect(response).to be_successful
      expect(response.body).to include(@visualization.name)
    end

    it "narrows by language and by open source" do
      @visualization.update!(approved_at: 1.hour.ago, kind: 'javascript')
      closed = create(:visualization, approved_at: 1.hour.ago, kind: 'processing', source_url: nil)
      @visualization.update!(source_url: 'https://github.com/example/app')
      get :index, params: { kind: 'javascript' }
      expect(assigns(:visualizations)).to contain_exactly(@visualization)
      get :index, params: { source: 'open' }
      expect(assigns(:visualizations)).to contain_exactly(@visualization)
      expect(assigns(:visualizations)).not_to include(closed)
      expect(response.parsed_body.at_css('.chip[aria-pressed="true"]').text).to eq('Open source')
    end

    it "plays a tag made with the app on its card" do
      @visualization.update!(approved_at: 1.hour.ago)
      tag = create(:tag, application: @visualization.name)
      get :index
      expect(response.body).to include(%(data-preview="/data/#{tag.id}.json?preview=1"))
    end

    it "uses uploaded app artwork before a live sample and a shared fallback otherwise" do
      @visualization.update!(approved_at: 1.hour.ago)
      @visualization.image.attach(io: StringIO.new('x'), filename: 'app.png', content_type: 'image/png')
      create(:tag, application: @visualization.name)
      unused = create(:visualization, approved_at: 1.hour.ago)

      get :index

      cards = response.parsed_body.css('.tag-card').index_by { |card| card.at_css('.tag-card__title').text }
      pictured = cards.fetch(@visualization.name)
      fallback = cards.fetch(unused.name)
      result = [
        pictured.at_css('img.app-card__art')['alt'],
        pictured.at_css('canvas'),
        fallback.at_css('img.app-card__art')['src']
      ]
      expect(result).to eq([@visualization.name, nil, '/images/defaults/app.svg'])
    end

    context "when apps have different archive usage" do
      before do
        @visualization.update!(name: 'Alpha', approved_at: 1.hour.ago)
        @popular = create(:visualization, name: 'Zulu', approved_at: 2.hours.ago)
        @tied = create(:visualization, name: 'Beta', approved_at: 1.hour.ago)
        @unused = create(:visualization, name: 'Unused', approved_at: 1.minute.ago)
        create(:visualization, name: 'Pending')
        create(:tag, application: @visualization.name, gml_application: @visualization.name)
        create(:tag, application: @visualization.name, gml_application: @popular.name)
        create(:tag, application: nil, gml_application: @popular.name)
        create(:tag, application: @popular.name, gml_application: nil)
        create(:tag, application: @tied.name, gml_application: nil)
        create(:tag, application: nil, gml_application: @tied.name)
      end

      it 'ranks the six picks ahead of popular apps without giving them tags' do
        names = ['Tag ASCII', 'Fat Tag Deluxe - Katsu Edition', 'Graffiti Analysis 2.0: DustTag',
                 'Webmarker', 'Graffiti Analysis', 'EyeWriter']
        names.reverse_each { |name| create(:visualization, name: name, approved_at: 1.hour.ago) }
        get :index, params: { per_page: 7 }
        expect(assigns(:visualizations).map(&:name)).to eq(names + [@popular.name])
        card = response.parsed_body.at_css('.tag-card')
        expect(card.at_css('img')['src']).to eq('/images/apps/archive/tag-ascii.webp')
        expect(card.at_css('.tag-card__who').text).to eq('0 tags')
      end

      it 'filters pinned apps before ranking' do
        featured = create(:visualization, name: 'Tag ASCII', kind: 'javascript', approved_at: 1.hour.ago)
        get :index, params: { kind: 'processing' }
        expect(assigns(:visualizations)).not_to include(featured)
      end

      it "ranks by distinct tags, breaks ties by name and retains unused approved apps" do
        get :index
        apps = assigns(:visualizations)
        expect(apps.map(&:id)).to eq([@popular, @visualization, @tied, @unused].map(&:id))
        expect(apps.map(&:archived_tag_count)).to eq([3, 2, 2, 0])
      end

      it "shows each app's tag count" do
        get :index
        cards = response.parsed_body.css('.tag-card')
        expect(cards.map { |card| card.at_css('.tag-card__who').text }).to eq(
          ['3 tags', '2 tags', '2 tags', '0 tags']
        )
      end

      it "paginates the ranked apps without losing the total" do
        get :index, params: { page: 2, per_page: 2 }
        expect(assigns(:visualizations).map(&:id)).to eq([@tied.id, @unused.id])
        expect(assigns(:visualizations).total_entries).to eq(4)
      end
    end

    context "when an app writes a different name into its GML" do
      it "counts those tags once and plays the newest on the card" do
        fat_tag = create(:visualization, name: 'Fat Tag Deluxe - Katsu Edition', approved_at: 1.hour.ago)
        create(:tag, application: nil, gml_application: 'Fat Tag - Katsu Edition')
        create(:tag, application: 'FAT TAG Katsu ed.', gml_application: nil)
        newest = create(:tag, application: fat_tag.name, gml_application: 'Fat Tag - Katsu Edition')

        get :index
        app = assigns(:visualizations).find { |v| v.id == fat_tag.id }
        expect([app.archived_tag_count, assigns(:samples)[fat_tag.name]]).to eq([3, newest])
      end
    end
  end

  describe "GET #show" do
    it "routes from GET /apps/:id" do
      { get: "/apps/1" }.should route_to("visualizations#show", id: "1")
    end

    it 'keeps the uploaded icon on the card and adds archive photos only on the detail page' do
      @visualization.update!(name: 'EyeWriter', approved_at: 1.hour.ago)
      @visualization.image.attach(io: StringIO.new('x'), filename: 'eye.png', content_type: 'image/png')
      get :index
      icon = response.parsed_body.at_css('.app-card__art')['src']
      expect(icon).to include('eye.png')

      get :show, params: { id: @visualization.to_param }
      photos = response.parsed_body.css('.app-gallery img').pluck('src')
      expect(photos).to include('/images/apps/archive/eyewriter-glasses.webp', a_string_including('eye.png'))
    end

    it "renders the visualization name" do
      get :show, params: { id: @visualization.to_param }
      expect(response).to be_successful
      expect(response.body).to match(@visualization.name)
    end

    # /apps/1 in production has no website, and the view called gsub on it.
    it "renders an app that has no website" do
      @visualization.update!(website: nil)
      get :show, params: { id: @visualization.to_param }
      expect(response).to be_successful
    end

    it "serves only the public fields as JSON and XML" do
      get :show, params: { id: @visualization.id, format: 'json' }
      expect(response.parsed_body.keys).to match_array(Visualization::PUBLIC_ATTRIBUTES)

      get :show, params: { id: @visualization.id, format: 'xml' }
      expect(response.media_type).to eq('application/xml')
      expect(response.body).to include("<name>#{@visualization.name}</name>")
      expect(response.body).not_to include('user-id')
    end

    it "plays the newest tag made with the app" do
      create(:tag, gml_application: @visualization.name)
      newest = create(:tag, application: @visualization.name)
      get :show, params: { id: @visualization.to_param }
      expect(assigns(:sample)).to eq(newest)
      expect(response.body).to include('data-gml-player')
    end

    it "404s if that record does not exist" do
      expect do
        Visualization.where(id: 666).first.should be_nil
        get :show, params: { id: 666 }
      end.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "POST #create" do
    before do
      @user = create(:user)
      login_as_user(@user)
    end

    it "routes from POST /apps" do
      { post: "/apps" }.should route_to("visualizations#create")
    end

    it "creates the visualization and redirects" do
      unique_name = "test_#{rand(100_000)}"
      expect do
        post :create,
             params: { visualization: { name: unique_name, description: 'test', authors: 'test', embed_url: 'test',
                                        source_url: 'https://github.com/example/app' } }
        expect(response).to be_redirect
        expect(Visualization.find_by(name: unique_name).source_url).to eq('https://github.com/example/app')
        expect(flash[:notice]).not_to be_blank
        expect(flash[:error]).to be_blank
      end.to change(Visualization, :count).by(1)
    end

    it "fails with no data" do
      expect do
        post :create
        expect(flash[:error]).not_to be_blank
      end.not_to change(Visualization, :count)
    end

    it "fails with bad data" do
      expect do
        post :create, params: { visualization: { name: 'other_fields_missing' } }
        expect(flash[:error]).not_to be_blank
      end.not_to change(Visualization, :count)
    end

    it "fails if you include HTML links" do
      expect do
        post :create, params: { visualization: { name: 'idk', authors: '<a href="me.com">it me</a>' } }
        expect(flash[:error]).not_to be_blank
      end.not_to change(Visualization, :count)
    end
  end
end
