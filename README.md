# vagrant-talos

A community project working toward a Vagrant provider for native Talos
Hypervisor VMs. Independent of HashiCorp and Sidero Labs.

**Development status** — The plugin currently provides the read-only
`vagrant talos-list` command. It does not register a lifecycle provider yet.
`vagrant up --provider=talos` and `vagrant destroy` are not implemented.
There is no RubyGems release.

## Try a local build

Use Ruby 3.1 or later, Vagrant 2.4 and a trusted talosctl 1.15 binary.
From the repository root, build the gem and use an isolated Vagrant home
in a new shell. Replace the documentation address and local paths.

```sh
gem build vagrant-talos.gemspec
export VAGRANT_HOME="$(mktemp -d)"
vagrant plugin install ./vagrant-talos-0.1.0.pre.1.gem
export TALOS_NODE=192.0.2.10
export TALOSCTL=/opt/talos/bin/talosctl
export TALOSCONFIG=/secure/talosconfig
vagrant talos-list
```

The command queries one host with talosctl and prints only VM names, power
states and stages. It does not require Corral or SSH access to the guests.
See [example output](examples/README.md).

## Development

Run `ruby tests/driver_test.rb` with Minitest available. Tests use synthetic
data and require no cluster credentials. See the [roadmap](docs/roadmap.md),
[contribution guide](CONTRIBUTING.md) and [security policy](SECURITY.md).

Licensed under [Apache 2.0](LICENSE).
