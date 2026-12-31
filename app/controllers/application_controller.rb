class ApplicationController < ActionController::Base
  helper_method :current_user, :page_title, :set_page_title, :noindex?

  # Rate limiting keeps its own store rather than sharing Rails.cache, which is
  # an unconfigured file store backing the expensive Tag#gml_hash GML parse.
  # Each Puma worker counts on its own, so a client spread across workers can
  # get up to WEB_CONCURRENCY times the limit. Counters reset on deploy. That is
  # acceptable: these limits stop floods and protect anonymous writes, they are
  # not exact quotas.
  RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)

  # Rails interpolates a JSONP callback into the response body without escaping
  # it, as `/**/name(...)`. Anything that is not a plain function name is
  # dropped rather than reflected back at whoever asked for it.
  JSONP_CALLBACK = /\A[A-Za-z_$][\w$.]{0,63}\z/
  MAX_PAGE = 10_000

  # Beta gate, off unless both are set. Here rather than in nginx because
  # kamal-proxy owns 80 and 443 and has no basic auth. To turn it on, add both
  # to env.secret in config/deploy.yml. /up is unaffected, since
  # Rails::HealthController does not descend from this class.
  if ENV["BETA_AUTH_USER"].present? && ENV["BETA_AUTH_PASSWORD"].present?
    http_basic_authenticate_with(
      name: ENV.fetch("BETA_AUTH_USER"),
      password: ENV.fetch("BETA_AUTH_PASSWORD")
    )
  end

  rescue_from NoPermissionError, with: :permission_denied

  protected

  def redirect_html_alias(record, key = :id)
    id = request.path_parameters[key]
    return false unless id && request.format.html? && id.to_s != record.to_param.to_s

    path = yield
    path += "?#{request.query_string}" if request.query_string.present?
    redirect_to path, status: :moved_permanently
  end

  def jsonp_callback
    callback = params[:callback].presence
    callback if callback&.match?(JSONP_CALLBACK)
  end

  # True when the client's cached copy is still good and we should stop here.
  #
  # HTML never validates: those pages render an owner/admin modbox, so a public
  # validator would hand one visitor another visitor's view. API responses are
  # the same for everyone, which is what makes `public: true` safe.
  def cached_for_api?(**validators)
    return false if request.format.html?

    !stale?(**validators, public: true)
  end

  # The `with:` handler for rate_limit. Rails' default raises and renders a 429
  # HTML page, which is no use to a client that asked for .json or .gml, so this
  # answers in the requested format and says when to come back. It renders
  # directly rather than going through require_user and friends, which redirect
  # with a flash and cannot produce a machine-readable status.
  def too_many_requests(retry_after:)
    response.headers['Retry-After'] = retry_after.to_i.to_s
    # Duration#inspect already reads as "1 minute" / "1 hour"
    message = "Rate limit exceeded. Try again in #{retry_after.inspect}."

    # Switched on the requested format rather than negotiated with respond_to.
    # Most API clients send `Accept: */*`, which negotiation resolves to whatever
    # is declared first -- so a plain `POST /data`, whose success response is
    # plain text, would get a JSON error. Match the format the client asked for.
    case request.format.symbol
    when :json
      render json: { error: message }, status: :too_many_requests, callback: jsonp_callback
    when :xml
      render xml: { error: message }.to_xml(root: 'error'), status: :too_many_requests
    else
      render plain: message, status: :too_many_requests
    end
  end

  # [page, per_page] from the query, clamped to sane values.
  def pagination_params(per_page: 20, source: params)
    requested_per_page = integer_param(:per_page, source)
    per_page = [requested_per_page, 100].min if requested_per_page&.positive?
    page = (integer_param(:page, source) || 1).clamp(1, MAX_PAGE)
    [page, per_page]
  end

  # A query parameter as an integer, or nil. Scanners send `page[x]=1`, which
  # arrives as a hash and has no #to_i.
  def integer_param(key, source = params)
    value = source[key]
    Integer(value, 10, exception: false) if value.is_a?(String)
  end

  def set_page_title(title, suffix = true)
    title += " - 000000book" if suffix
    title += " (page #{@page})" if @page.to_i > 1
    @page_title = title
  end

  def page_title
    @page_title || '000000book'
  end

  # Forms and account pages are nothing a search result should land on. Pages
  # that are thin for other reasons set @noindex themselves.
  NOINDEX_ACTIONS = %w[new edit create update].freeze

  def noindex?
    @noindex || NOINDEX_ACTIONS.include?(action_name)
  end

  def permission_denied
    render plain: "You don't have permission to do that", status: :forbidden
  end

  private

  def current_user
    return @current_user if defined?(@current_user)

    @current_user = session[:user_id] && User.find_by(id: session[:user_id])
  end

  def log_in(user)
    # Rotating the session id makes a session fixated before login useless.
    # It also empties the session, so carry return_to across by hand or
    # redirect_back_or_default sends everyone to the default instead.
    return_to = session[:return_to]
    reset_session
    session[:return_to] = return_to if return_to.present?
    session[:user_id] = user.id
    @current_user = user
  end

  def log_out
    reset_session
    @current_user = nil
  end

  def is_admin?
    current_user&.admin? || false
  end
  helper_method :is_admin?

  def is_owner?(object)
    current_user.present? && object.respond_to?(:user) && object.user == current_user
  end
  helper_method :is_owner?

  def require_user
    return if current_user

    store_location
    flash[:error] = "You must be logged in to do that"
    redirect_to(login_path)
  end

  def require_no_user
    return unless current_user

    flash[:error] = "You're already logged in."
    redirect_to(user_path(current_user))
  end

  def require_admin
    return if is_admin?

    store_location
    flash[:error] = "You don't have permission to access this page."
    redirect_to(current_user ? root_path : login_path)
  end

  # Remembers the page to return to after logging in.
  def store_location
    session[:return_to] = request.url
  end

  def redirect_back_or_default(default, opts = {})
    if session[:return_to].blank?
      redirect_to(default, opts)
    else
      redirect_to(session[:return_to], opts)
      session[:return_to] = nil
    end
  end

  # Request params without the routing keys.
  def clean_params
    params.except(:controller, :action, :id, :format)
  end
end
