# frozen_string_literal: true

require_relative "lib/vagrant_talos/version"

Gem::Specification.new do |spec|
  spec.name = "vagrant-talos"
  spec.version = VagrantTalos::VERSION
  spec.summary = "Manage native Talos Hypervisor VMs from Vagrant"
  spec.description = "Preview, create, access and gracefully retire native Talos guests using talosctl and cloud-init."
  spec.authors = ["Danny Sheehan"]
  spec.homepage = "https://github.com/dannysheehan/vagrant-talos"
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 3.1"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "documentation_uri" => "#{spec.homepage}#readme",
    "rubygems_mfa_required" => "true"
  }
  spec.files = Dir["lib/**/*.rb"].sort + %w[
    LICENSE README.md CHANGELOG.md SECURITY.md CONTRIBUTING.md
    docs/roadmap.md examples/README.md examples/Vagrantfile
  ]
  spec.require_paths = ["lib"]
end
