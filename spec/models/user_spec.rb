require 'rails_helper'

RSpec.describe User, type: :model do
  it "creates" do
    user = FactoryBot.build(:user)
    user.save!
  end

  it "fails without a login" do
    expect { FactoryBot.create(:user, login: '') }.to raise_error
  end

  it "fails without an email" do
    expect { FactoryBot.create(:user, email: '') }.to raise_error
  end

  describe "#deliver_password_reset_instructions!" do
    let(:user) { FactoryBot.create(:user) }

    it "sends an email" do
      expect do
        user.deliver_password_reset_instructions!
      end.to change { ActionMailer::Base.deliveries.count }.by(1)
    end

    it "sends a token that identifies the user" do
      user.deliver_password_reset_instructions!
      token = user.generate_token_for(:password_reset)
      expect(described_class.find_by_token_for(:password_reset, token)).to eq(user)
    end
  end

  describe "password reset tokens" do
    let(:user) { FactoryBot.create(:user) }

    it "stops working once the password changes" do
      token = user.generate_token_for(:password_reset)
      expect(described_class.find_by_token_for(:password_reset, token)).to eq(user)

      user.update!(password: 'a-brand-new-one', password_confirmation: 'a-brand-new-one')

      expect(described_class.find_by_token_for(:password_reset, token)).to be_nil
    end

    it "rejects a token that was not issued here" do
      expect(described_class.find_by_token_for(:password_reset, 'made-up')).to be_nil
    end
  end

  describe "Password validation" do
    let(:user) do
      FactoryBot.create(:user, login: "testuser_#{rand(100_000)}", email: "test_#{rand(100_000)}@example.com",
                               password: 'password123')
    end

    it "requires matching password confirmation when password is set" do
      user.password = 'newpassword'
      user.password_confirmation = 'different'

      expect(user).not_to be_valid
      expect(user.errors[:password_confirmation]).to be_present
    end

    it "allows password change with matching confirmation" do
      user.password = 'newpassword'
      user.password_confirmation = 'newpassword'

      expect(user).to be_valid
    end

    it "doesn't require confirmation when password isn't changed" do
      user.name = 'New Name'
      user.password_confirmation = nil

      expect(user).to be_valid
    end
  end

  describe "Unique constraints" do
    let(:user) { FactoryBot.create(:user) }

    it "prevents duplicate logins" do
      duplicate_user = FactoryBot.build(:user, login: user.login)
      expect(duplicate_user).not_to be_valid
      expect(duplicate_user.errors[:login]).to include("is already taken by another user; try a different one.")
    end

    it "prevents duplicate emails" do
      duplicate_user = FactoryBot.build(:user, email: user.email)
      expect(duplicate_user).not_to be_valid
      expect(duplicate_user.errors[:email]).to include("already exists in our system; an email address can only be used once.")
    end

    it "allows blank device keys" do
      user.iphone_uniquekey = nil
      expect(user).to be_valid

      user.iphone_uniquekey = ''
      expect(user).to be_valid
    end

    it "prevents claiming another user's device key" do
      other = FactoryBot.build(:user, iphone_uniquekey: user.iphone_uniquekey)
      expect(other).not_to be_valid
      expect(other.errors[:iphone_uniquekey]).to be_present
    end
  end

  describe "device pairing" do
    it "claims the device's unclaimed tags and releases the old key's" do
      user = FactoryBot.create(:user, iphone_uniquekey: 'OLD-KEY')
      old_tag = FactoryBot.create(:tag, user: user)
      new_tag = FactoryBot.create(:tag, user: nil)
      Tag.where(id: old_tag.id).update_all(gml_uniquekey: 'OLD-KEY') # rubocop:disable Rails/SkipsModelValidations
      Tag.where(id: new_tag.id).update_all(gml_uniquekey: 'NEW-KEY') # rubocop:disable Rails/SkipsModelValidations

      user.update!(iphone_uniquekey: 'NEW-KEY')

      expect(new_tag.reload.user).to eq(user)
      expect(old_tag.reload.user).to be_nil
    end
  end
end
