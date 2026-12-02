class UserMailer < ApplicationMailer
  def password_reset_instructions(user)
    @edit_password_reset_url = edit_password_reset_url(user.generate_token_for(:password_reset))
    mail(to: user.email, subject: "Password Reset Instructions")
  end
end
