# frozen_string_literal: true

source "https://rubygems.org"

gemspec

# CI runs the tests with each supported version of Rails.
rails_version = ENV["RAILS_VERSION"]
%w[activejob activerecord railties].each { |name| gem name, "~> #{rails_version}.0" } if rails_version

gem "bundler-audit", require: false
gem "minitest", "~> 6.0"
gem "rake", "~> 13.0"
gem "rubocop-rails-omakase", require: false
gem "sqlite3"
gem "webrick"
