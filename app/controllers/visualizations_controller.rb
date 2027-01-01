class VisualizationsController < ApplicationController
  before_action :get_visualization, only: %i[show edit update destroy approve unapprove]
  before_action :require_admin, only: %i[approve unapprove]
  before_action :require_owner, only: %i[edit update destroy]
  before_action :require_user, only: %i[new create]

  def index
    set_page_title "GML applications"
    current_objects
    @canonical_url = visualizations_url(page: (@page if @page > 1))
  end

  def show
    return if redirect_html_alias(@visualization) { visualization_path(@visualization) }

    set_page_title "#{@visualization.name}, a GML application"
    respond_to do |format|
      format.html do
        @examples = tags_for_app(@visualization.name).with_attached_image.includes(:user).limit(5).to_a
        @sample = @examples.shift
      end
      format.json { render json: @visualization }
      format.xml { render xml: @visualization }
    end
  end

  def new
    set_page_title "Register an application"
    @visualization = Visualization.new
  end

  def edit
    set_page_title "Edit #{@visualization.name}"
  end

  def create
    @visualization = current_user.visualizations.new(visualization_parameters)
    if @visualization.save
      flash[:notice] = "Application created"
      redirect_to visualization_path(@visualization)
    else
      flash[:error] = "Errors creating application"
      render :new
    end
  end

  def update
    if @visualization.update(visualization_parameters)
      flash[:notice] = "Application updated"
      redirect_to visualization_path(@visualization)
    else
      flash[:error] = "Errors updating application"
      render :edit
    end
  end

  def destroy
    @visualization.destroy!
    flash[:notice] = "Application deleted"
    redirect_to visualizations_path
  end

  def approve
    @visualization.update!(approved_at: Time.zone.now, approved_by: current_user.id)
    flash[:notice] = "App was approved!"
    redirect_back_or_default(@visualization)
  end

  def unapprove
    @visualization.update!(approved_at: nil, approved_by: nil)
    flash[:notice] = "App was unapproved"
    redirect_back_or_default(@visualization)
  end

  private

  def get_visualization
    @visualization = Visualization.find(params[:id])
  end

  def current_objects
    @page, @per_page = pagination_params
    which = is_admin? ? Visualization : Visualization.approved
    # A kind gets a chip only if something listed is written in it. Read before
    # the filters below, so a chip never disappears because you are standing on it.
    kinds = which.distinct.pluck(:kind)
    @kinds = Visualization::KINDS.select { |_, value| value.present? && kinds.include?(value) }
    if params[:user_id]
      @user = User.find_by_param(params[:user_id])
      raise ActiveRecord::RecordNotFound if @user.nil?

      which = which.where(user_id: @user.id)
    end
    @visualizations = chipped(which).with_archived_tag_counts.with_attached_image.includes(:user)
                                    .in_order_of(:name, Visualization::PINNED_NAMES, filter: false)
                                    .order(Arel.sql('archived_tag_count DESC'), name: :asc, id: :asc)
                                    .paginate(page: @page, per_page: @per_page)
    @samples = sample_tags(sample_app_names)
  end

  # The chips. They combine: ?kind=javascript&source=open.
  def chipped(scope)
    scope = scope.where(kind: params[:kind]) if params[:kind].present?
    scope = scope.open_source if params[:source] == 'open'
    scope = scope.where(is_embeddable: true) if params[:embeddable].present?
    scope
  end

  def sample_app_names
    @visualizations.reject { |app| app.image.attached? }.map(&:name)
  end

  # The newest tag made with each app, by name, so a card can play one. Tags
  # name their app in either of two columns. One LIMIT 1 per app: an app like
  # DustTag has tens of thousands of tags, and loading them to pick one is not
  # an option.
  def sample_tags(names)
    names.index_with { |name| tags_for_app(name).first }.compact
  end

  def tags_for_app(name)
    names = Visualization.tag_app_names(name)
    Tag.where(application: names).or(Tag.where(gml_application: names)).order(created_at: :desc, id: :desc)
  end

  def require_owner
    raise NoPermissionError unless current_user && (@visualization.user == current_user || is_admin?)
  end

  def visualization_parameters
    params.fetch(:visualization, {}).permit(:name, :version, :description, :authors, :website, :source_url, :kind,
                                            :image, :is_embeddable, :embed_url, :embed_callback, :embed_params,
                                            :embed_code)
  end
end
