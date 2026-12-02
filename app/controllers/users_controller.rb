# Signups are closed: accounts are shown and edited here, never created.
class UsersController < ApplicationController
  before_action :require_user, only: %i[edit update]
  before_action :set_user_from_current_user, only: %i[edit update]

  # Show all users
  def index
    @page, @per_page = pagination_params(per_page: 28)
    @users = User.with_attached_photo.paginate(page: @page, per_page: @per_page)
    # One grouped count for the page rather than one COUNT per writer.
    @tag_counts = Tag.where(user_id: @users.map(&:id)).group(:user_id).count
    set_page_title "Writers"
    # default_respond_to(@users, layout: true, exclude: [:email,:password,:crypted_password,:persistence_token])
  end

  # Show one user
  def show
    @user = User.find_by_param(params[:id])
    raise ActiveRecord::RecordNotFound if @user.nil?

    @page, @per_page = pagination_params(per_page: 10)

    @tags = @user.tags.order(created_at: :desc).with_attached_image.includes(:user)
                 .paginate(page: @page, per_page: @per_page)
    @notifications = @user.notifications.displayable.includes(:subject, :user).order(created_at: :desc)
                          .paginate(page: 1, per_page: 15)

    named = @user.name.present? && @user.name != @user.login
    set_page_title "#{named ? "#{@user.name} (#{@user.login})" : @user.login}: graffiti tags and profile"
    # An account with nothing uploaded is a thin page, and often a spam signup.
    @noindex = @tags.total_entries.zero?

    respond_to do |format|
      format.html {}
    end
  end

  def edit
    set_page_title "Settings"
  end

  def update
    if @user.update(user_parameters)
      flash[:notice] = "Settings updated! "
      redirect_to(settings_path)
    else
      # Errors printed to form
      render action: :edit
    end
  end

  private

  def user_parameters
    params.expect(user: %i[login email password password_confirmation name iphone_uniquekey photo
                           location website about])
  end

  protected

  def set_user_from_current_user
    @user = @current_user # makes our views "cleaner" and more consistent
  end
end
