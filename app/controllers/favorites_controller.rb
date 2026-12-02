class FavoritesController < ApplicationController
  before_action :require_user

  def index
    @user = current_user
    @page, @per_page = pagination_params(per_page: 10)
    @tags = Tag.where(id: @user.favorites.tags.select(:object_id)).order(created_at: :desc).with_attached_image
               .paginate(page: @page, per_page: @per_page)
    @favorites = @tags

    set_page_title "Your favorites"
    @noindex = true
    render template: 'tags/index'
  end

  # Toggles: favorites a tag, or unfavorites it if it already is one.
  def create
    attrs = { object_id: params[:tag_id], object_type: 'Tag' }
    fave = current_user.favorites.find_by(attrs)
    if fave
      fave.destroy
      flash[:notice] = "Unfavorited"
    else
      current_user.favorites.create!(attrs)
      flash[:notice] = "Favorited!"
    end
    redirect_back_or_to(root_path)
  end
end
