# vagrant-talos

Inspect native Talos Hypervisor VMs and preview a new guest from a Vagrantfile.
This community project is independent of HashiCorp and Sidero Labs.

**Read-only preview release.** The provider supports status and planning.
Creation, power operations, SSH, provisioning and destruction are unavailable.
No RubyGems release has been published.

## Build and try it

Use Ruby 3.1+, Vagrant 2.4 and a trusted talosctl 1.15 binary on Linux.
Run from the repository root in a new shell. The isolated plugin installation
uses only the locally built gem. No Ansible, Corral or Vagrant box is needed.

```zsh
gem build vagrant-talos.gemspec
export VAGRANT_HOME="$(mktemp -d)"
vagrant plugin install ./vagrant-talos-0.1.0.pre.1.gem --plugin-clean-sources
export TALOS_NODE=192.0.2.10
export TALOSCTL=/opt/talos/bin/talosctl
export TALOSCONFIG=/secure/talosconfig
vagrant talos-list
```

Supply one IPv4 address or DNS name and absolute controller paths.
The [inventory command](examples/README.md) needs VM status read access.

## Preview a guest

Copy the [example Vagrantfile](examples/Vagrantfile) to a private directory.
Set the expected hostname, parent link, pool mount, image library and file,
and your host and pool budgets. Set `IMAGE_DIGEST` to the trusted SHA-256
digest for that file, including the `sha256:` prefix. Run in that directory.

```zsh
export VAGRANT_DEFAULT_PROVIDER=talos
vagrant status
vagrant talos-plan
```

Status looks up the configured name. An absent runtime status alone cannot
establish that a name is free. Planning also checks the persistent definition.
A matching definition and status return `unchanged`. Drift, an orphaned
status, a retained disk for that name or a failed query stops the plan.
Use `vagrant talos-plan NAME` to select one Vagrant machine in a multi-VM file.

For a new guest, the planner counts all configured VMs, including stopped
guests. CPU and RAM limits apply per host. The disk limit applies to the
selected pool. Choose budgets that leave space for the host and other workloads.
This version expects whole GiB allocations and a local mounted pool.
It checks available RAM and VM cgroup headroom with a 512 MiB allowance,
free space for the disk plus 1 GiB, and the image filename and digest.
The example uses UEFI, one root disk, macvtap and a cloud-init seed without
login credentials.

Planning reads privileged machine configuration and sends a Talos
`--dry-run` patch. The module checks that the diff adds exactly the requested
guest, then discards the temporary file. It prints only a summary. Keep
credentials and real cloud-init data outside Git. A plan reserves no resources.

## Development

Run `ruby -Itests -e 'Dir["tests/*_test.rb"].sort.each { |f| require_relative f }'`
with Minitest installed. Run `sh tests/smoke.sh` with Vagrant installed to
exercise the packaged gem against a simulated Talos host in an isolated home.
Neither suite needs cluster access.

See the [roadmap](docs/roadmap.md), [contribution guide](CONTRIBUTING.md)
and [security policy](SECURITY.md). Licensed under [Apache 2.0](LICENSE).
