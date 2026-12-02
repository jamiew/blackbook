require 'English'

class TagsController < ApplicationController
  TAG_ATTRIBUTES = %i[gml gml_file application author description location image existing_application_id].freeze

  # We allow open access to API #create -- no authentication or forgery protection
  protect_from_forgery except: %i[show latest random create thumbnail validate]

  # The API is anonymous, so the limits are keyed on IP. Reads are generous
  # enough for an installation polling /latest and for a polite scraper. Writes
  # are tight because each one lands a file on the block volume and needs no
  # authentication at all. Both numbers are first guesses; tune them from the
  # alert mail. See config/initializers/rate_limit_alerts.rb.
  rate_limit to: 300, within: 1.minute, name: 'reads',
             only: %i[index show latest random validate],
             store: RATE_LIMIT_STORE,
             with: -> { too_many_requests(retry_after: 1.minute) }
  rate_limit to: 30, within: 1.hour, name: 'writes',
             only: %i[create thumbnail],
             store: RATE_LIMIT_STORE,
             with: -> { too_many_requests(retry_after: 1.hour) }
  before_action :get_tag, only: %i[show edit update destroy thumbnail]
  before_action :require_user, only: %i[new edit update destroy]
  before_action :require_owner, only: %i[edit update destroy]
  before_action :convert_app_id_to_app_name, only: %i[update create]

  # Basic caching for :index?page=1 and :show actions
  after_action :expire_caches, only: %i[update create destroy]

  def index
    @set = params[:set].presence_in(Tag::SETS.keys - ['featured'])
    @browse_context = @set ? collection_browse_context : data_browse_context
    set_search_context(@browse_context) unless @set

    if params[:page].present? && (integer_param(:page) || 0) <= 0
      flash.now[:error] = "Invalid page number specified"
      redirect_to(@set ? tag_set_path(@set) : tags_path) and return
    end

    @page, @per_page = pagination_params(per_page: 15)
    scope = archive_index_scope.with_attached_image.includes(user: { photo_attachment: :blob })
    @tags ||= scope.paginate(page: @page, per_page: @per_page)
    prepare_index_metadata

    # The callback is in the etag because JSONP changes the body.
    return if cached_for_api?(etag: [@tags.map { |t| [t.id, t.updated_at] }, jsonp_callback],
                              last_modified: @tags.filter_map(&:updated_at).max)

    respond_to do |wants|
      wants.html { render 'index' }
      wants.xml  { render xml: @tags.to_xml(dasherize: false, skip_types: true) }
      wants.json { render json: @tags.to_json, callback: jsonp_callback }
      wants.rss  { render rss: @tags }
    end
  end

  def show
    app = @tag.sexy_app_name.presence
    set_page_title "#{helpers.tag_name(@tag)} by #{helpers.tag_author(@tag)}#{", drawn with #{app}" if app} " \
                   "(#{@tag.created_at.year})"

    # Checked before the GML is touched, so a 304 costs no disk read.
    # iphone_rotate is in the etag because it changes the .gml body, and so are
    # the JSONP callback, preview and player, which swap the .json body.
    #
    # #random routes through here and must never validate: a 304 would defeat
    # the point, and a shared cache would pin one "random" tag for everybody.
    if action_name == 'random'
      response.headers['Cache-Control'] = 'no-store'
    elsif cached_for_api?(etag: [@tag, jsonp_callback, params[:iphone_rotate], params[:preview], params[:player]],
                          last_modified: @tag.updated_at)
      return
    end

    # We only need these instance variables when rendering HTML (aka ghetto interlok)
    if ['html', nil].include?(params[:format])
      prepare_browse_context
      load_browse_neighbours
    end

    # Freak out if GML data is missing; this really isn't ever supposed to happen
    raise MissingDataError if @tag.gml.blank?

    @tag.count_view! if loading_the_tag?

    respond_to do |wants|
      wants.html  { render }
      wants.gml   { render xml: @tag.public_gml(iphone_rotate: params[:iphone_rotate]) }
      wants.xml   { render xml: @tag.to_xml(dasherize: false, skip_types: true) }
      # CORS headers used to be set by hand here, and only here. Rack::Cors now
      # covers every API format and answers the preflight. See config/initializers/cors.rb.
      # ?preview=1 is the grid's cut-down payload and ?player=1 is what the
      # page inlines for its own player. See Tag#preview_data and #player_data.
      wants.json do
        body = if params[:preview]
                 @tag.preview_data
               elsif params[:player]
                 @tag.player_data
               else
                 @tag.to_json
               end
        render json: body, callback: jsonp_callback
      end
    end
  end

  # Quick accessor to grab the latest tag -- great for running installations with the freshest GML
  # Hand off to :show except for HTML, which should redirect -- keep permalinks happy
  def latest
    @tag = Tag.order(created_at: :desc).first
    redirect_to(tag_path(@tag), status: :found) and return if [nil, 'html'].include?(params[:format])

    show
  end

  # Just a random tag -- redirect to canonical for HTML, but otherwise don't bother (API)
  def random
    @tag = Tag.random
    redirect_to(tag_path(@tag), status: :found) and return if [nil, 'html'].include?(params[:format])

    show
  end

  # Create/edit tags
  def new
    set_page_title 'Upload a Graffiti Markup Language (GML) file'
    @tag = Tag.new
  end

  def edit
    set_page_title "Edit tag ##{@tag.id}"
    render action: 'new'
  end

  # Calls either create_from_form (on-site, more strict) or create_from_api (less strict)
  def create
    if params.blank?
      logger.warn "no params"
      raise "No params!"
    end

    if params[:check] == 'connected' # DustTag weirdness?
      head :ok
      return
    end

    if params[:tag].present? # sent by the form
      create_from_form
    elsif params[:gml].present? # sent from an app!
      create_from_api
    else
      # Otherwise error out, without displaying any sensitive or internal params
      error_text = "Error, could not create tag from your parameters: #{clean_params.inspect}"
      logger.warn error_text
      render plain: error_text, status: :unprocessable_content # Unprocessable Entity
    end
  end

  def update
    if @tag.update(tag_parameters)
      flash[:notice] = "Tag ##{@tag.id} updated"
      redirect_to tag_path(@tag)
    else
      flash[:error] = "Could not update tag: #{@tag.errors.full_messages.to_sentence}"
      render action: 'edit'
    end
  end

  def destroy
    if @tag.destroy
      flash[:notice] = "Tag ##{@tag.id} destroyed"
    else
      flash[:error] = "Could not destroy tag: #{@tag.errors.full_messages.to_sentence}"
    end
    redirect_back_or_to(root_path)
  end

  # Upload an image for a tag if one doesn't already exist (for GMLImageRenderer)
  def thumbnail
    render plain: 'thumbnail already exists', status: :conflict and return if @tag.image.attached?

    @tag.image = params[:image]
    @tag.save!
    # Images posted here are drawn from the GML by GMLImageRenderer, not
    # captured by the app that made the tag. Recording which is which lets the
    # page say so, rather than passing a reconstruction off as an original.
    @tag.image.blob.update!(metadata: @tag.image.blob.metadata.merge(generated: true))
    render plain: "OK", status: :ok, layout: false
  rescue StandardError
    logger.error $ERROR_INFO
    render plain: "Error: #{$ERROR_INFO}", status: :internal_server_error
  end

  # Interactive GML Syntax Validator
  def validate
    if params[:id]
      @tag = Tag.find(params[:id])
    elsif params[:tag] && params[:tag][:id]
      @tag = Tag.find(params[:tag][:id])
    else
      @tag = Tag.new(optional_tag_parameters)
      @tag.gml = params[:gml] if @tag.gml.blank? && params[:gml]
    end
    @tag.validate_gml

    set_page_title "GML Syntax Validator"
    @noindex = true if @tag.gml.present?

    # Rails resolves a format-less XHR to :js; these callers want the plain-text report
    request.format = :text if request.xhr? && params[:format].blank?

    respond_to do |wants|
      wants.html { render 'validator' }
      joined_hash = @tag.validation_results.transform_values { |v| v.join(";\n") }
      wants.xml   { render xml: joined_hash.to_xml(dasherize: false, skip_types: true) }
      # callback: belongs on render, not on to_json, which ignores it. Passing it
      # to to_json is why JSONP silently returned plain JSON here for years.
      wants.json  { render json: @tag.validation_results, callback: jsonp_callback }
      wants.text  { render plain: validation_results_text }
    end
  end

  protected

  def get_tag
    @tag = Tag.find(params[:id])
  end

  def require_owner
    raise NoPermissionError unless current_user && @tag && (@tag.user == current_user || is_admin?)
  end

  # Create a tag uploaded w/o a user or authentication, via the ghetto-API
  # this is currently used for tempt from the Eyewriter, but will be expanded...
  def create_from_api
    opts = {
      gml: params[:gml],
      ip: request.remote_ip,
      location: params[:location],
      application: params[:application],
      remote_secret: params[:secret],
      gml_uniquekey: params[:uniquekey],
      image: params[:image]
    }

    # Merge opts & params to let people attempt to add whatever...
    @tag = Tag.new(opts)
    if @tag.save
      if params[:redirect] && %w[true 1].include?(params[:redirect].to_s)
        redirect_to(@tag, status: :found) and return
      elsif params[:redirect_back].present? && request.referer.present?
        redirect_to(request.referer, allow_other_host: true) and return
      elsif params[:redirect_to].present?
        redirect_to(params[:redirect_to], allow_other_host: true) and return
      else
        render plain: @tag.id, status: :ok # OK
      end
    else
      logger.error "Could not create tag from API... Tag: #{@tag.errors.full_messages.inspect}\nGMLObject#{@tag.gml_object.inspect}"
      render plain: "ERROR: #{@tag.errors.inspect}", status: :unprocessable_content # Unprocessable Entity
    end
  end

  # construct & save a tag submitted manually, through the website
  # We do some strange field expansion right now that could be moved into filters or model accessors
  def create_from_form
    # Read the GML uploaded gml file and dump it into the GML field
    # GML file overrides anything in the textarea -- that was probably accidental input
    file = params[:tag][:gml_file]
    params[:tag][:gml] = file.read if file

    # Build object with permitted params. The owner is assigned off the session, never
    # mass-assigned: `permit` drops non-scalars, so a User in params silently vanished.
    @tag = Tag.new(tag_parameters)
    @tag.user = current_user

    # GML data of some kind is required -- catching this ourselves due to GmlObject complexity...
    # Allowing screenshot-only's for now... delete later.
    # if params[:tag].blank? || params[:tag][:gml].blank?
    #   raise "bad GML data"

    @tag.save!
    flash[:notice] = "Tag created"
    redirect_to tag_path(@tag)
  rescue StandardError
    flash[:error] = "Error saving your tag! #{$ERROR_INFO}"
    render action: 'new', status: :unprocessable_content # Unprocessable entity
  end

  # The chips on /data combine with the active search context.
  def filters
    context = @browse_context
    scope = Tag.all
    scope = scope.joins(:image_attachment) if context[:has] == 'still'
    scope = scope.from_device if context[:from] == 'device'
    scope = scope.where.not(user_id: nil) if context[:who] == 'claimed'
    scope = scope.where(user_id: nil) if context[:who] == 'anon'
    year = context[:year].to_i
    scope = scope.where(created_at: Time.zone.local(year).all_year) if year > 2000
    scope
  end

  # A page view, a file download or a play in the browse grid counts once.
  # Prefetches, thumbnails (?preview=1) and cache hits (the 304 in show) do not.
  def loading_the_tag?
    purposes = [request.headers['Purpose'], request.headers['Sec-Purpose']].compact
    return false if purposes.any? { |value| value.downcase.start_with?('prefetch') }

    params[:format].blank? || params[:format] == 'gml' || (params[:format] == 'json' && params[:player].present?)
  end

  def convert_app_id_to_app_name
    # Sub in an existing application if specified...
    return unless params[:tag] && params[:tag][:existing_application_id] && params[:tag][:application].blank?

    app = begin
      Visualization.find(params[:tag][:existing_application_id])
    rescue StandardError
      nil
    end
    params[:tag][:application] = app.name if app.present?
  end

  def expire_caches
    formats = [nil, 'json', 'gml', 'xml', 'rss', 'txt']

    # Tags#show
    if @tag && !@tag.new_record?
      formats.each { |format| expire_fragment(controller: 'tags', action: 'show', id: @tag.id, format: format) }
      # Write-through(ish) object caching of the raw GML
      Rails.cache.write(@tag.gml_hash_cache_key, @tag.convert_gml_to_hash)
    end

    # Tags#index
    formats.each { |format| expire_fragment(controller: 'tags', action: 'index', format: format) }

    # Home#index -- FIXME which of these is correct?!
    expire_fragment(controller: 'home', action: 'index')
    expire_fragment('home/index')
  end

  private

  def collection_browse_context
    context = { set: @set }
    page, per_page = pagination_params(per_page: 15)
    context[:page] = page if page > 1
    context[:per_page] = per_page if params[:per_page].present?
    context
  end

  def archive_index_scope
    return Tag.curated(@set) if @set

    Tag.order(created_at: :desc, id: :desc)
       .where(@search_context && @search_context[:conditions])
       .merge(filters)
  end

  def prepare_index_metadata
    if @set
      prepare_collection_metadata
    else
      prepare_data_facets
      @index_title = @search_context ? search_page_title : 'All GML tags'
      set_page_title(@index_title)
      @canonical_url = data_canonical_url
      @data_description = data_description
      @noindex = @tags.empty?
    end
  end

  # The page itself, without per_page or chips it does not use. On
  # /users/:id/tags the account is in the path, not the query.
  def data_canonical_url
    query = @browse_context.except(:per_page)
    query = query.except(:user_id) if request.path_parameters.key?(:user_id)
    "#{request.base_url}#{request.path}#{"?#{query.to_query}" if query.any?}"
  end

  def data_description
    count = helpers.pluralize(helpers.number_with_delimiter(@tags.total_entries), 'graffiti motion capture')
    page = " Page #{@page}." if @page > 1
    if @search_context
      "#{search_page_title.truncate(70)} on 000000book: #{count} as GML files to replay or download.#{page}"
    else
      "Every tag in 000000book, newest first: #{count} as GML files. Replay any of them or download the data.#{page}"
    end
  end

  def prepare_collection_metadata
    @set_title = Tag::SETS.fetch(@set)
    @set_description = Tag::SET_DESCRIPTIONS.fetch(@set)
    @set_description += " Page #{@page}." if @page > 1
    @canonical_url = tag_set_url(@set, page: (@page if @page > 1))
    @noindex = @page > 1 && @tags.empty?
    set_page_title("#{@set_title} · GML collection")
  end

  def search_page_title
    value = @search_context[:value]
    case @search_context[:key]
    when :application then "Tags drawn with #{value}"
    when :location then "Tags from #{value}"
    when :keywords then "Tags with keyword #{value}"
    else "Tags by #{value}"
    end
  end

  def prepare_data_facets
    @years = Rails.cache.fetch('tags/years', expires_in: 1.hour) do
      Tag.distinct.pluck(Arel.sql('YEAR(created_at)')).compact.sort.reverse
    end
    @applications = Tag.select("DISTINCT application AS name")
                       .where.not(application: [nil, ""])
                       .order(:name)
                       .to_a
  end

  def data_browse_context
    permitted = params.permit(:app, :user, :author, :location, :keywords, :user_id, :has, :from, :who, :year)
    context = {}
    search_key = %i[app user author location keywords user_id].find { |key| permitted[key].present? }
    context[search_key] = permitted[search_key] if search_key
    context[:has] = 'still' if permitted[:has] == 'still'
    context[:from] = 'device' if permitted[:from] == 'device'
    context[:who] = permitted[:who] if %w[claimed anon].include?(permitted[:who])
    context[:year] = permitted[:year].to_i if permitted[:year].to_i > 2000
    page, per_page = pagination_params(per_page: 15)
    context[:page] = page if page > 1
    context[:per_page] = per_page if params[:per_page].present?
    context
  end

  def set_search_context(context)
    @search_context = nil
    if context[:app]
      @search_context = { key: :application, value: context[:app],
                          conditions: ["application = ? OR gml_application = ?", context[:app], context[:app]] }
    elsif context[:user]
      @search_context = { key: :user, value: context[:user],
                          conditions: ["SUBSTRING(gml_uniquekey_hash, -5, 5) = ?", context[:user].gsub('anon-', '')] }
    elsif context[:author]
      @search_context = { key: :author, value: context[:author], conditions: ['author = ?', context[:author]] }
    elsif context[:location]
      @search_context = { key: :location, value: context[:location], conditions: ["location LIKE ?", context[:location]] }
    elsif context[:keywords]
      # Keywords are stored comma-separated, so a keyword matches anywhere in the list.
      @search_context = { key: :keywords, value: context[:keywords],
                          conditions: ["gml_keywords LIKE ?", "%#{Tag.sanitize_sql_like(context[:keywords])}%"] }
    elsif context[:user_id]
      @user = User.find_by_param(context[:user_id])
      raise ActiveRecord::RecordNotFound if @user.blank?

      @search_context = { key: :user, value: @user.login, conditions: ["user_id = ?", @user.id] }
    end
  end

  def prepare_browse_context
    set = params[:set].presence_in(Tag::SETS.keys)
    if set
      @browse_context = { set: set }
      page = pagination_params.first
      @browse_context[:page] = page if page > 1
      @browse_scope = Tag.curated(set)
    else
      @browse_context = data_browse_context
      set_search_context(@browse_context)
      @browse_scope = Tag.where(@search_context && @search_context[:conditions]).merge(filters)
    end

    # A stale or hand-edited URL must not advertise neighbours in an unrelated set.
    return if @browse_scope.exists?(id: @tag.id)

    @browse_context = {}
    @browse_scope = Tag.all
  end

  def load_browse_neighbours
    scope = @browse_scope.includes(:user)
    if @browse_context[:set].present? && @browse_context[:set] != 'latest'
      # Curated collections are small enough to preserve their editorial order.
      ids = @browse_scope.pluck(:id)
      position = ids.index(@tag.id)
      @strip = scope.where(id: ids[[position - 8, 0].max..(position + 8)]).to_a
      current = @strip.index(@tag)
      @prev = current.positive? ? @strip[current - 1] : nil
      @next = @strip[current + 1]
    else
      # Seek by the same stable order as the grid, not an archive-wide offset.
      before = scope.where('tags.created_at > :time OR (tags.created_at = :time AND tags.id > :id)',
                           time: @tag.created_at, id: @tag.id)
                    .reorder(created_at: :asc, id: :asc).limit(8).to_a
      after = scope.where('tags.created_at < :time OR (tags.created_at = :time AND tags.id < :id)',
                          time: @tag.created_at, id: @tag.id)
                   .reorder(created_at: :desc, id: :desc).limit(8).to_a
      @prev = before.first
      @next = after.first
      @strip = before.reverse + [@tag] + after
    end
  end

  def tag_parameters
    params.expect(tag: TAG_ATTRIBUTES)
  end

  def validation_results_text
    @tag.validation_results.map { |k, v| "#{k}=#{v.join(',') || 'none'}" }.join("\n")
  end

  # The validator accepts a bare ?gml= with no :tag key at all
  def optional_tag_parameters
    params.fetch(:tag, {}).permit(TAG_ATTRIBUTES)
  end
end
