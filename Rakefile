# frozen_string_literal: true

require "rake/testtask"
require "rubygems/package"

spec = Gem::Specification.load("vagrant-talos.gemspec")
desc "Build the plugin gem in pkg/"
task :package do
  mkdir_p "pkg"
  Gem::Package.build(spec, false, true, "pkg/#{spec.file_name}")
end

Rake::TestTask.new do |task|
  task.pattern = "tests/*_test.rb"
end

desc "Verify the packaged gem's integrity and file list"
task verify: :package do
  package = Gem::Package.new("pkg/#{spec.file_name}")
  package.verify
  abort "Unexpected package contents" unless package.contents.sort == spec.files.sort
  abort "Missing plugin entry point" unless package.contents.include?("lib/#{spec.name}.rb")
  abort "Unexpected runtime dependencies" unless package.spec.runtime_dependencies.empty?
end

desc "Exercise the local gem using an isolated Vagrant home and simulated Talos"
task smoke: :verify do
  sh "sh", "tests/smoke.sh", "pkg/#{spec.file_name}"
end

task default: %i[test verify]
