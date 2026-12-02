class HomeController < ApplicationController
  def index
    if (set = legacy_collection_set)
      redirect_to tag_set_path(set, page: legacy_collection_page), status: :moved_permanently
      return
    end

    return head :not_acceptable if request.format.symbol && !request.format.html?

    @set = 'featured'
    @page = 1
    prepare_collection
    @set_title = Tag::SETS.fetch(@set)
    @set_description = Tag::SET_DESCRIPTIONS.fetch(@set)
    @canonical_url = root_url
    @browse = true
    @quiet = true
    set_page_title('Blackbook (000000book) - the open database for Graffiti Markup Language (.gml) files', false)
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

  def legacy_collection_set
    params[:set].presence_in(Tag::SETS.keys - ['featured'])
  end

  def legacy_collection_page
    page = pagination_params.first
    page if page > 1
  end

  def prepare_collection
    @browse_context = { set: @set }
    scope = Tag.curated(@set).with_attached_image.includes(:user)
    @tags = scope.paginate(page: @page, per_page: 30)
    @tag = (scope.find_by(id: params[:tag]) if params[:tag].present?) || default_collection_tag
  end

  def default_collection_tag
    return @tags.first unless @tags.any?

    @tags.to_a.fetch(rand(@tags.length))
  end
end
