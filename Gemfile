source 'https://rubygems.org'
ruby File.open(File.dirname(__FILE__)+'/.ruby-version', 'rb') { |f| f.read.chomp }

# The Rails frameworks the app loads (see config/application.rb), not the
# `rails` meta-gem. Action Cable, Mailbox and Text are unused; leaving them out
# keeps their dependencies, like websocket-driver, off the server entirely.
%w[activesupport activemodel activerecord activejob activestorage
   actionpack actionview actionmailer railties].each do |framework|
  gem framework, '~> 8.1.0'
end
gem 'mysql2'
gem 'puma', '~> 8.0'

# Serves assets, compression and caching in front of Puma.
gem 'thruster', require: false

# Assets
gem 'propshaft'

# Performance
gem 'bootsnap', require: false

# Frontend
gem 'haml'

# Auth. bcrypt backs has_secure_password; scrypt stays to verify the hashes
# Authlogic wrote, which cannot be converted. See User#authenticate_legacy_scrypt.
gem 'bcrypt', '~> 3.1'
gem 'scrypt', '~> 3.0'

# Covers read API responses and OPTIONS before routing and beta authentication.
gem 'rack-cors'

# Active Storage variants (thumbnails) and the link-preview cards.
gem 'image_processing', '~> 2.1'
# image_processing 2.x does not include the configured MiniMagick backend.
gem 'mini_magick'

# Renders docs/*.md with tables and fenced code.
gem 'redcarpet'

# Utilities
gem 'nokogiri', '~> 1.15'
gem 'will_paginate'

# Operations
gem 'dotenv-rails', groups: [:development, :test]
gem 'lograge'
gem 'exception_notification'

# Hash.from_xml parses GML through REXML, which left Ruby's default gems in 3.4.
gem 'rexml'

group :development, :test do
  gem 'rspec-rails', '~> 8.0'
  gem 'factory_bot'
  gem 'rails-controller-testing'
  gem 'rubocop', require: false
  gem 'rubocop-rails', require: false
  gem 'rubocop-rspec', require: false
end

group :development do
  gem 'ruby-lsp', require: false
end
