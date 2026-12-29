Gem::Specification.new do |spec|
  spec.name = "vagrant-talos"
  spec.version = "0.1.0.pre.1"
  spec.summary = "Inspect and plan native Talos Hypervisor VMs from Vagrant"
  spec.authors = ["Danny Sheehan"]
  spec.homepage = "https://github.com/dannysheehan/vagrant-talos"
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 3.1"
  spec.files = Dir["lib/**/*.rb"] + %w[LICENSE README.md CHANGELOG.md]
  spec.require_paths = ["lib"]
end
