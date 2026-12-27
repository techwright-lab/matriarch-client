# frozen_string_literal: true

require_relative "lib/matriarch/version"

Gem::Specification.new do |spec|
  spec.name = "matriarch-client"
  spec.version = Matriarch::VERSION
  spec.authors = [ "TechWright Labs" ]
  spec.email = [ "engineering@techwright.io" ]

  spec.summary = "Sends the customers, events and alerts of a Rails app to the Matriarch customer hub"
  spec.description = "A Rails app describes its customer in one class. The gem sends that snapshot, events and " \
                     "alerts to the hub in background jobs, with retries over an outage and a full sync, and never " \
                     "breaks a request of the app."
  spec.homepage = "https://github.com/techwright-lab/matriarch-client"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*"].select { |path| File.file?(path) } + %w[README.md CHANGELOG.md LICENSE]
  end
  spec.require_paths = [ "lib" ]

  spec.add_dependency "activejob", ">= 8.0"
  spec.add_dependency "activerecord", ">= 8.0"
  spec.add_dependency "railties", ">= 8.0"
end
