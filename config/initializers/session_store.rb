# Pinned so renaming the application module does not log everyone out.
Rails.application.config.session_store :cookie_store, key: '_blackbook4_session'
