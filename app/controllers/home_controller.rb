class HomeController < ApplicationController
  def index
    return head :not_acceptable if request.format.symbol && !request.format.html?

    @set = selected_set
    @page = pagination_params.first
    prepare_collection
    @set_title = Tag::SETS.fetch(@set)
    @set_description = Tag::SET_DESCRIPTIONS.fetch(@set)
    @set_description += " Page #{@page}." if @page > 1
    @canonical_url = root_url(canonical_collection_params)
    @noindex = @page > 1 && @tags.empty?
    @browse = true
    @quiet = true
    set_page_title("#{@set_title} graffiti · GML archive")
  end

  def activity
    @page, @per_page = pagination_params
    @notifications = Notification.displayable.paginate(page: @page, per_page: @per_page).order(id: :desc)
                                 .includes(:subject)
    set_page_title "Activity"
  end

  def upload
    set_page_title 'Make and upload a tag'
  end

  # The static pages, the docs, every approved app and the newest 500 tags.
  # The archive has 76,000 tags; the rest are reachable through /data, and the
  # API is the better way in for anything that wants them all.
  def sitemap
    @docs = DocsPage.all
    @apps = Visualization.approved.select(:id, :updated_at)
    @tags = Tag.order(created_at: :desc).limit(500).select(:id, :updated_at)
    expires_in 1.day, public: true
  end

  def about
    # Six of the archive's own tags, alive, as the page's second graphic.
    @tags = Array.new(6) { Tag.random }.compact.uniq
    set_page_title 'About'
  end

  # Ghetto handling for known-bad URLs -- mapping them here as a blackhole
  def discard
    logger.warn "Discarding request..."
    head :not_modified
  end

  private

  def selected_set
    params[:set].presence_in(Tag::SETS.keys) || 'featured'
  end

  def canonical_collection_params
    { set: (@set unless @set == 'featured'), page: (@page if @page > 1) }.compact
  end

  def prepare_collection
    @browse_context = { set: @set }
    @browse_context[:page] = @page if @page > 1
    scope = Tag.curated(@set).with_attached_image.includes(:user)
    @tags = scope.paginate(page: @page, per_page: 30)
    @tag = (scope.find_by(id: params[:tag]) if params[:tag].present?) || default_collection_tag
  end

  def default_collection_tag
    return @tags.first unless @set == 'featured' && @page == 1 && @tags.any?

    @tags.to_a.fetch(rand(@tags.length))
  end
end
