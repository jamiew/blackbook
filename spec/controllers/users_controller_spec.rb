require 'rails_helper'

describe UsersController do
  render_views

  before do
    request.env["rack.url_scheme"] = "https"
  end

  describe "actions requiring a current user" do
    let!(:user) { FactoryBot.create(:user) }

    before do
      login_as_user(user)
    end

    it "works on :edit" do
      get :edit
      expect(response).to render_template('users/edit')
    end

    it "redirects back to settings page on :update" do
      patch :update, params: { user: { email: 'my@newemail.com' } }
      expect(response).to redirect_to(settings_path)
      expect(flash[:notice]).to be_present
    end

    it "re-renders edit on failed :update with mismatched passwords" do
      patch :update, params: { user: { password: 'newpassword', password_confirmation: 'different' } }
      expect(response).to render_template(:edit)
      expect(assigns(:user).errors).to be_present
    end
  end

  describe '#show' do
    let(:default_user) { FactoryBot.create(:user) }

    it 'permanently redirects a user id to the login' do
      get :show, params: { id: default_user.id }
      expect(response).to have_http_status(:moved_permanently)
      expect(response).to redirect_to(user_path(default_user))
    end

    it 'works with user login' do
      expect(default_user.login).not_to eq(default_user.id)
      get :show, params: { id: default_user.login }
      expect(response).to be_successful
      expect(assigns(:user)).to eq(default_user)
    end

    it 'works if you are logged-in' do
      get :show, params: { id: default_user.login }
      expect(response).to be_successful
    end

    it 'skips notifications whose subject model is gone' do
      tag = FactoryBot.create(:tag, user: default_user)
      Notification.insert!({ subject_type: 'Comment', subject_id: '1', verb: 'created', # rubocop:disable Rails/SkipsModelValidations
                             user_id: default_user.id })
      get :show, params: { id: default_user.login }
      expect(response).to be_successful
      expect(assigns(:notifications).map(&:subject)).to contain_exactly(default_user, tag)
    end

    it 'returns 404 if user does not exist' do
      expect(User.find_by(id: 666)).to be_nil
      expect do
        get :show, params: { id: 666 }
      end.to raise_error(ActiveRecord::RecordNotFound)
    end

    it ".json does NOT work" do
      expect do
        get :show, params: { id: default_user.to_param, format: :json }
      end.to raise_error(ActionController::UnknownFormat)
    end

    it ".xml does NOT work" do
      expect do
        get :show, params: { id: default_user.to_param, format: :xml }
      end.to raise_error(ActionController::UnknownFormat)
    end
  end
end
