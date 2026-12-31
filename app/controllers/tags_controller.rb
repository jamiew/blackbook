class TagsController < ApplicationController
  TAG_ATTRIBUTES = %i[gml gml_file application author description location image existing_application_id].freeze

  # Search and chip filters stay out of tag URLs. Every tag times every filter
  # combination was millions of pages, each running its own neighbour queries,
  # and crawlers on rotating addresses walked them all (December 2026). Tag
  # links are canonical instead, and the grid a visitor came from rides along
  # in a cookie, which those crawlers never send back. Collections stay in the
  # URL: there are few of them and their neighbours are cheap.
  ARCHIVE_CONTEXT_KEY = :browse
  ARCHIVE_CONTEXT_PARAMS = %w[app user author location keywords user_id has from who year page per_page].freeze

  # The upload API is anonymous, so these take no forgery token.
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
  before_action :drop_archive_context_from_url, only: :show
  before_action :get_tag, only: %i[show edit update destroy thumbnail]
  before_action :require_user, only: %i[new edit update destroy]
  before_action :require_owner, only: %i[edit update destroy]
  before_action :convert_app_id_to_app_name, only: %i[update create]

  after_action :cache_gml_hash, only: :create

  def index
    @set = params[:set].presence_in(Tag::SETS.keys - ['featured'])
    @browse_context = @set ? collection_browse_context : data_browse_context
    set_search_context(@browse_context) unless @set
    return if @user && redirect_html_alias(@user, :user_id) { user_tags_path(@user) }

    if params[:page].present? && (integer_param(:page) || 0) <= 0
      flash.now[:error] = "Invalid page number specified"
      redirect_to(@set ? tag_set_path(@set) : tags_path) and return
    end

    @page, @per_page = pagination_params(per_page: 15)
    @tags ||= @set ? with_index_includes(archive_index_scope).paginate(page: @page, per_page: @per_page) : paginate_archive
    prepare_index_metadata

    # The callback is in the etag because JSONP changes the body.
    return if cached_for_api?(etag: [@tags.map { |t| [t.id, t.updated_at] }, jsonp_callback],
                              last_modified: @tags.filter_map(&:updated_at).max)

    respond_to do |wants|
      wants.html do
        remember_archive_context unless @set
        render 'index'
      end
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

    if html_format?
      prepare_browse_context
      load_browse_neighbours
    end

    raise MissingDataError if @tag.gml.blank?

    @tag.count_view! if loading_the_tag?

    respond_to do |wants|
      wants.html  { render }
      wants.gml   { render xml: @tag.public_gml(iphone_rotate: params[:iphone_rotate]) }
      wants.xml   { render xml: @tag.to_xml(dasherize: false, skip_types: true) }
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

  # The newest tag, for installations that want the freshest GML. HTML
  # redirects to the permalink; API formats are served in place.
  def latest
    @tag = Tag.order(created_at: :desc).first
    html_format? ? redirect_to(tag_path(@tag), status: :found) : show
  end

  def random
    @tag = Tag.random
    html_format? ? redirect_to(tag_path(@tag), status: :found) : show
  end

  def new
    set_page_title 'Upload a Graffiti Markup Language (GML) file'
    @tag = Tag.new
  end

  def edit
    set_page_title "Edit tag ##{@tag.id}"
  end

  # The site's form sends params[:tag]; apps send a bare params[:gml].
  def create
    # DustTag checks it can reach the server this way.
    return head(:ok) if params[:check] == 'connected'

    if params[:tag].present?
      create_from_form
    elsif params[:gml].present?
      create_from_api
    else
      error_text = "Error, could not create tag from your parameters: #{clean_params.inspect}"
      logger.warn error_text
      render plain: error_text, status: :unprocessable_content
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

  # GMLImageRenderer posts a rendered image for a tag that has none.
  def thumbnail
    render plain: 'thumbnail already exists', status: :conflict and return if @tag.image.attached?

    @tag.image = params[:image]
    @tag.save!
    # Marked so the page can say the picture is a reconstruction, not an
    # original capture.
    @tag.image.blob.update!(metadata: @tag.image.blob.metadata.merge(generated: true))
    render plain: "OK", status: :ok, layout: false
  rescue StandardError => e
    logger.error e
    render plain: "Error: #{e}", status: :internal_server_error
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
      # callback: belongs on render; to_json ignores it.
      wants.json  { render json: @tag.validation_results, callback: jsonp_callback }
      wants.text  { render plain: validation_results_text }
    end
  end

  private

  def html_format?
    [nil, 'html'].include?(params[:format])
  end

  def get_tag
    @tag = Tag.find(params[:id])
  end

  def require_owner
    raise NoPermissionError unless current_user && @tag && (@tag.user == current_user || is_admin?)
  end

  # An anonymous upload from an app, through the public API.
  def create_from_api
    @tag = Tag.new(
      gml: params[:gml],
      ip: request.remote_ip,
      location: params[:location],
      application: params[:application],
      remote_secret: params[:secret],
      gml_uniquekey: params[:uniquekey],
      image: params[:image]
    )
    if @tag.save
      if %w[true 1].include?(params[:redirect].to_s)
        redirect_to(@tag, status: :found)
      elsif params[:redirect_back].present? && request.referer.present?
        redirect_to(request.referer, allow_other_host: true)
      elsif params[:redirect_to].present?
        redirect_to(params[:redirect_to], allow_other_host: true)
      else
        render plain: @tag.id, status: :ok
      end
    else
      logger.error "Could not create tag from API: #{@tag.errors.full_messages.inspect}"
      render plain: "ERROR: #{@tag.errors.inspect}", status: :unprocessable_content
    end
  end

  # An upload through the site's form, owned by whoever is logged in.
  def create_from_form
    # An uploaded file wins over the textarea, which was probably accidental input.
    file = params[:tag][:gml_file]
    params[:tag][:gml] = file.read if file

    # The owner comes from the session, never from params.
    @tag = Tag.new(tag_parameters)
    @tag.user = current_user
    @tag.save!
    flash[:notice] = "Tag created"
    redirect_to tag_path(@tag)
  rescue StandardError => e
    flash[:error] = "Error saving your tag! #{e}"
    render action: 'new', status: :unprocessable_content
  end

  # The chips on /data combine with the active search context.
  def filters
    context = @browse_context
    scope = Tag.all
    if context[:has] == 'still'
      # Nearly every tag has an image, so MySQL would rather read all the
      # attachments and sort them, ~300ms a page. Walking tags in date order
      # and stopping at the limit takes under 1ms.
      scope = scope.joins(:image_attachment).optimizer_hints('JOIN_ORDER(tags, active_storage_attachments)')
    end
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

  # The form's application dropdown sends an id; tags store the app's name.
  def convert_app_id_to_app_name
    return unless params[:tag] && params[:tag][:existing_application_id] && params[:tag][:application].blank?

    app = Visualization.find_by(id: params[:tag][:existing_application_id])
    params[:tag][:application] = app.name if app
  end

  # A new tag can reuse a deleted tag's id, so overwrite any parse cached under it.
  def cache_gml_hash
    Rails.cache.write(@tag.gml_hash_cache_key, @tag.convert_gml_to_hash) if @tag&.persisted?
  end

  def collection_browse_context
    with_pagination({ set: @set })
  end

  def with_pagination(context, source = params)
    page, per_page = pagination_params(per_page: 15, source:)
    context[:page] = page if page > 1
    context[:per_page] = per_page if source[:per_page].present?
    context
  end

  # Old links and crawler queues still hold the filtered addresses. The API
  # formats ignore these parameters, so only pages move.
  def drop_archive_context_from_url
    return if params[:format].present? || params[:set].present?
    return unless request.query_parameters.keys.intersect?(ARCHIVE_CONTEXT_PARAMS)

    redirect_to tag_path(params[:id]), status: :moved_permanently
  end

  def remember_archive_context
    if @browse_context.any?
      cookies[ARCHIVE_CONTEXT_KEY] = { value: @browse_context.to_query, httponly: true, same_site: :lax }
    else
      cookies.delete(ARCHIVE_CONTEXT_KEY)
    end
  end

  def remembered_archive_context
    query = cookies[ARCHIVE_CONTEXT_KEY]
    return {} if query.blank?

    data_browse_context(ActionController::Parameters.new(Rack::Utils.parse_nested_query(query)))
  rescue Rack::Utils::ParameterTypeError, Rack::Utils::InvalidParameterError
    {}
  end

  def archive_index_scope
    return Tag.curated(@set) if @set

    Tag.order(created_at: :desc, id: :desc)
       .where(@search_context && @search_context[:conditions])
       .merge(filters)
  end

  # A deep OFFSET over tags.* makes MySQL sort the whole table, ~350ms by page
  # 4000. Paging over ids walks the created_at index instead (~20ms), then
  # loads just that page. Filtered totals cost ~300ms to count and only feed
  # the pager, so they are cached for a few minutes.
  def paginate_archive
    scope = archive_index_scope
    WillPaginate::Collection.create(@page, @per_page) do |pager|
      ids = scope.limit(pager.per_page).offset(pager.offset).pluck(:id)
      pager.replace(with_index_includes(Tag.where(id: ids)).in_order_of(:id, ids).to_a)
      pager.total_entries ||= Rails.cache.fetch(['tags/count', Digest::SHA256.hexdigest(scope.to_sql)],
                                                expires_in: 10.minutes) { scope.count }
    end
  end

  def with_index_includes(scope)
    scope.with_attached_image.includes(user: { photo_attachment: :blob })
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
    @applications = Rails.cache.fetch('tags/applications', expires_in: 1.hour) do
      Tag.where.not(application: [nil, ""]).distinct.order(:application).pluck(:application)
    end
  end

  def data_browse_context(source = params)
    permitted = source.permit(:app, :user, :author, :location, :keywords, :user_id, :has, :from, :who, :year)
    context = {}
    search_key = %i[app user author location keywords user_id].find { |key| permitted[key].present? }
    context[search_key] = permitted[search_key] if search_key
    context[:has] = 'still' if permitted[:has] == 'still'
    context[:from] = 'device' if permitted[:from] == 'device'
    context[:who] = permitted[:who] if %w[claimed anon].include?(permitted[:who])
    context[:year] = permitted[:year].to_i if permitted[:year].to_i > 2000
    with_pagination(context, source)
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
      # Any one of a tag's keywords, ignoring case. See Tag#index_keywords.
      @search_context = { key: :keywords, value: context[:keywords],
                          conditions: { id: TagKeyword.where(keyword: context[:keywords].strip).select(:tag_id) } }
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
      @browse_context = remembered_archive_context
      begin
        set_search_context(@browse_context)
      rescue ActiveRecord::RecordNotFound
        # The cookie names an account deleted since.
        @browse_context = {}
        @search_context = nil
      end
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
    @tag.validation_results.map { |k, v| "#{k}=#{v.join(',')}" }.join("\n")
  end

  # The validator accepts a bare ?gml= with no :tag key at all
  def optional_tag_parameters
    params.fetch(:tag, {}).permit(TAG_ATTRIBUTES)
  end
end
