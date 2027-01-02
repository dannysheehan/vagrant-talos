# vagrant-talos

[![Provider checks](https://github.com/dannysheehan/vagrant-talos/actions/workflows/ci.yml/badge.svg)](https://github.com/dannysheehan/vagrant-talos/actions/workflows/ci.yml)
Create and manage native Talos Hypervisor VMs from a Vagrantfile.
This community project is independent of HashiCorp and Sidero Labs.

**Beta for Linux lab use.** Tested with Vagrant 2.4.9, talosctl 1.15.0 and
Ubuntu 24.04 cloud guests. The published beta also passed a
[package and reboot test on 16 Linux images](docs/roadmap.md#beta1-guest-matrix).
Extended cache credit remains experimental.
The provider supports one VM per action, cloud-init,
SSH, file and shell provisioning, one-way rsync folders, graceful stop, reload and
removal of stopped VM definitions.
No RubyGems release has been published. Test on a disposable host first.
Other provisioners, resize, forced power-off and disk deletion are unsupported.

## Build and try it

Use Ruby 3.1+, Vagrant 2.4 and a trusted talosctl 1.15 binary on Linux.
Run from the repository root in a new shell. The isolated plugin installation
uses only the locally built gem. No Ansible, Corral or Vagrant box is needed.

```zsh
gem build vagrant-talos.gemspec
export VAGRANT_HOME="$(mktemp -d)"
vagrant plugin install ./vagrant-talos-0.1.0.beta.1.gem --plugin-clean-sources
export TALOS_NODE=192.0.2.10
export TALOSCTL=/opt/talos/bin/talosctl
export TALOSCONFIG=/secure/talosconfig
vagrant talos-list
```

Supply one IPv4 address or DNS name and absolute controller paths.
The [inventory command](examples/README.md) needs VM status read access.

## Select a Talos node per machine

Per-machine node selection starts in pre.4. The pre.3 gem
uses one `TALOS_NODE` for the whole command.

Keep the shared settings from [the example](examples/Vagrantfile).
Add this block inside `Vagrant.configure`, after the common provider block.
Adjust the addresses, hostnames, budgets, network and storage for your hosts.

```ruby
{
  "web" => ["192.0.2.10", "worker-1"],
  "db"  => ["192.0.2.11", "worker-2"]
}.each do |name, (address, hostname)|
  config.vm.define name do |guest|
    guest.vm.provider :talos do |t|
      t.node = address
      t.hostname = hostname
      t.name = name
    end
  end
end
```

`node` selects one Talos IPv4 address or DNS name. `hostname` checks the
identity reported by that host. Omit `node` to inherit `TALOS_NODE`.
Explicit empty values fail validation. All machines share `TALOSCONFIG`
and `TALOSCTL`. Standalone `vagrant talos-list` still uses `TALOS_NODE`.

For an existing VM, use exactly the previous `TALOS_NODE` string when
setting `node`. The address is part of the cloud-init instance ID.
Switching from an IP address to a DNS alias changes that ID. Editing
`node` does not migrate a guest.

```zsh
vagrant validate
vagrant status
vagrant talos-plan web
vagrant talos-plan db
vagrant up --no-parallel
vagrant ssh web
```

Preview each machine before starting either one. Use unique guest names
on each host. Serial startup lets later capacity checks see earlier
allocations. If one machine fails, earlier actions can remain in effect.
Check status before retrying the affected machine by name.

## Upgrade a local gem

Keep the original `VAGRANT_HOME`, project directory, `.vagrant` state,
guest SSH key and `TALOS_NODE`. Download the new gem and its matching
`SHA256SUMS` into an empty directory. Check the release notes for
provisioners or folders that can start running after the upgrade.
RubyGems sorts `0.1.0.beta.1` below `0.1.0.pre.4`. Install the downloaded
gem by its exact path and confirm that `vagrant plugin list` shows
`0.1.0.beta.1` before running any machine actions. Automatic version
selection can prefer pre.4.

```zsh
sha256sum --check SHA256SUMS &&
  vagrant plugin install ./vagrant-talos-0.1.0.beta.1.gem --plugin-clean-sources
vagrant plugin list
```

Back in the project, check `vagrant status NAME`, `vagrant talos-plan NAME`
and `vagrant ssh NAME -c hostname` for each running machine. Expect an
unchanged plan. Stop on unexpected changes or a host-key mismatch.

## Preview a guest

Copy the [example Vagrantfile](examples/Vagrantfile) to a private directory.
Set the guest IPv4 subnet, expected hostname, parent link, pool mount, image library and file,
and your host and pool budgets. Set `IMAGE_DIGEST` to the trusted SHA-256
digest for that file, including the `sha256:` prefix. Use an Ubuntu cloud image with cloud-init,
OpenSSH and a serial console. Supply an absolute path to an existing Ed25519
private key with its corresponding `.pub` file. Only the public key is included
in cloud-init. Run in your private directory.

```zsh
export GUEST_KEY="$HOME/.ssh/talos-demo"
export VAGRANT_DEFAULT_PROVIDER=talos
vagrant status
vagrant talos-plan
```

Status looks up the configured name. An absent runtime status alone cannot
establish that a name is free. Planning reads the machine configuration
in a single Talos list request. When both active and persistent records
exist, their contents must match. Talos 1.15 can [skip publishing the
persistent record](https://github.com/siderolabs/talos/blob/v1.15.0/internal/app/machined/pkg/controllers/config/acquire.go#L220-L229)
when booting from STATE alone. In that case the provider accepts only
the initial active revision (version 1). Stop and inspect pending or
temporary host changes if the check fails.
A matching definition and status return `unchanged`. Drift, an orphaned
status, a retained disk for that name or a failed query stops the plan.
Use `vagrant talos-plan NAME` to select one Vagrant machine in a multi-VM file.
For a new guest, the planner counts all configured VMs, including stopped
guests. CPU and RAM limits apply per host. The disk limit applies to the
selected pool. Choose budgets that leave space for the host and other workloads.
Set either `memory_gib` or `memory_mib` for guest RAM. The provider expects
whole GiB disk allocations and a local mounted pool.
It checks available RAM and VM cgroup headroom with a 512 MiB allowance,
free space for the disk plus 1 GiB, and the image filename and digest.
For a finite VM cgroup limit, the configured RAM of all guests plus
512 MiB must fit under the limit. By default at least 256 MiB must be immediately
free. When checking the requested guest plus 512 MiB, the planner also
credits up to half the estimated clean inactive file cache, capped at 1 GiB.
It discounts dirty, writeback, mapped, shared and unevictable pages.
Reclaim is an estimate, so keep conservative host budgets.
The example uses UEFI, one root disk, macvtap and public-key login as the image default user.

### Optional extra credit for inactive file cache

Starting with pre.4, set `t.allow_extended_cache_credit = true`
inside a machine's Talos provider block. Leave this unset for the usual
preflight. Consider it for a quiet lab worker whose VM group is near
its limit because of inactive disk cache. Preview one machine at a time.

If the normal dynamic check fails, this option can count up to two
thirds of the estimated clean inactive file cache, capped at 1,536 MiB.
It uses the lower free space and lower cache estimate across two samples
at least a second apart. Both the configured RAM budget under the cgroup
limit and estimated available capacity must leave 768 MiB for overhead
and reserve. Operator CPU, RAM and disk budgets still apply.

This fallback requires a stable finite limit, no lower memory throttle,
no recorded VM cgroup OOM events, zero reported memory pressure averages
and unchanged pressure totals and high/max event counts. Missing readings
block the fallback. Inspect the worker before retrying. A successful
preview cannot guarantee reclaim or reserve capacity against other writers.
A busy guest can have a quiet sampling window, as the
[live read workload](docs/roadmap.md#sustained-read-load-with-extended-cache-credit)
demonstrated. Keep the default policy for unattended starts.
The plugin never drops caches or changes memory limits. Check
[Linux cgroup memory controls](https://docs.kernel.org/admin-guide/cgroup-v2.html#memory)
and monitor existing guests during startup.

### Preview safety

Planning reads privileged machine configuration and sends a Talos
`--dry-run` patch. The module checks that the diff adds exactly the requested
guest, then discards the temporary file. It prints only a summary. Keep
credentials and real cloud-init data outside Git. A plan reserves no resources.

## Run the guest

Review the plan and ensure no other operator is modifying the same host.
The plan uses a placeholder for the instance identifier. Creation chooses a
random ownership ID, checks capacity again and previews the exact patch.
The preview and apply are separate Talos calls. There is no distributed lock.

```zsh
vagrant up --provider=talos
vagrant status
vagrant ssh -c 'cloud-init status --wait'
vagrant ssh
vagrant upload ./payload.tar /tmp/payload.tar
vagrant reload
vagrant halt
vagrant up
```

`up` waits for Talos to report running and ready. Cloud-init may need more
time. The example writes the instance ID, guest address and Ed25519 public
host key to the VM serial console at boot. The provider reads that identity
through authenticated Talos logs, checks the instance and subnet, then
pins the address and key under the machine's Vagrant data directory.
Retry SSH after cloud-init starts the per-boot script. A changed address or
key requires independent verification before replacing the saved
`talos_known_hosts` file. Use a trusted guest image and trusted Talos endpoint.
SSH uses the system OpenSSH client with provider settings. Plain mode,
extra SSH options and Vagrant's built-in SSH communicator are unsupported.

Keep the local `.vagrant` directory and the original settings. Ownership is
checked against the complete machine definition, including the instance
marker derived from the local ID, target address, hostname and VM name.
The marker prevents accidental adoption. Anyone with administrative access
to Talos can change the configuration. Never copy another guest's ID.
Restore the original Vagrantfile if a drift check fails.

### Recover after an interrupted create

Vagrant saves the local ownership ID before submitting the change. Talos
may have accepted it even if the command failed. Keep the ID, Vagrantfile
and target unchanged. Stop other writers and run these read-only checks
from the same project and Vagrant home (replace `demo` with the Vagrant
machine name, or omit it for a single default machine).

```zsh
vagrant status demo
vagrant talos-plan demo
```

- If the plan says `unchanged` and the VM is `running (ready)`, run
  `vagrant up demo --provider=talos --no-provision`. This checks ownership
  again without restarting the running VM. Enabled rsync folders still
  sync. Check cloud-init and any partial provisioning before running
  `vagrant provision demo`.
- If status is pending or a query fails, wait or restore connectivity
  and repeat both checks. A stopped VM will start on `up`, so confirm
  that a start is intended first.
- If the VM is missing, the definition differs, or the plan proposes a
  new creation, stop. Verify the target, active and saved configurations,
  runtime inventory and pool disks with the Talos administrator. A rejected
  create can leave a local ID without a VM. The provider refuses to recreate
  a tracked missing VM. Preserve the project for reconciliation and avoid
  deleting local state or reusing a disk name to force a retry.

### Upload and reload

Enable `config.vm.communicator = :talos` as in the example for `vagrant upload`.
The communicator supports a single regular file and a simple remote file path.
It uses the controller's OpenSSH `scp -s` (SFTP) with the same ownership and
host-key checks as SSH. Directory transfers, compression, downloads and
temporary destinations are unsupported.

`vagrant reload` gracefully halts and starts an owned guest. It never creates
an absent guest. Before shutdown it checks the configured budgets, cgroup
limit, mount and root disk. After shutdown it checks available memory and
storage again. If the restart fails, inspect `vagrant status` and resolve the
failure before retrying `vagrant up`. For automation, wait for SSH after both `up` and `reload`
and check `cloud-init status --wait` before running guest tests.

### File provisioning and rsync folders

Keep `config.vm.communicator = :talos`. Put a file named `app.conf` in
`config/` and create a separate `src/` directory beside the Vagrantfile.
Add these lines inside `Vagrant.configure` for an Ubuntu guest.

```ruby
config.vm.synced_folder "src", "/home/ubuntu/src", type: "rsync",
  rsync__exclude: [".env", "build/"]
config.vm.provision "settings", type: "file",
  source: "config/app.conf", destination: "/home/ubuntu/app.conf"
config.vm.provision "configs", type: "file",
  source: "config", destination: "/home/ubuntu/config"
```

```zsh
vagrant up --provider=talos
vagrant talos-rsync                         # Refresh all explicit folders
vagrant provision --provision-with settings # Upload only app.conf
```

Vagrant selects file and shell steps in declaration order. A single file
uses OpenSSH SFTP. Directory transfers require rsync on both machines
before the transfer starts. Use a simple absolute guest path with an
existing parent writable by the SSH user. For a directory provisioner,
`config` to `/home/ubuntu/config` copies the contents there. A trailing
slash on the destination copies the source directory under that path.
Use `config/.` to copy only its contents in either case.

Explicit rsync folders refresh from host to guest on every `up` and
`reload`, before provisioners, even with `--no-provision`. They can
overwrite matching files. Guest-only files remain. For manual refresh use
`vagrant talos-rsync [machine]` to enforce ownership and pinned SSH checks.
The stock `vagrant rsync` and `rsync-auto` commands are unsupported.

The implicit `/vagrant` share stays disabled. Directory transfers skip
symlinks, `.git` and `.vagrant`. Keep private keys and secrets outside
source trees. Other hidden files are included by default. Only explicit
rsync folders accept `rsync__exclude`. Custom rsync arguments, remote
sudo, ownership changes and deletion are unsupported.

### Shell provisioning

Use a trusted Linux guest with cloud-init, OpenSSH, SFTP, `timeout` and an
executable `/tmp`. The key must be usable without an interactive prompt.
Keep `config.vm.communicator = :talos` and add the following inside the
example's `Vagrant.configure` block.

```ruby
config.vm.provision "check", type: "shell", privileged: false,
  inline: 'id -un && uname -r'
config.vm.provision "setup", type: "shell", path: "setup.sh",
  args: ["lab"], env: { "ROLE" => "web" }
```

Save this example as `setup.sh` beside the Vagrantfile. The default
privileged mode requires passwordless sudo. Set `privileged: false` to
run as the SSH user instead.

```sh
#!/bin/sh
set -eu
echo "Configuring $ROLE for $1"
```

```zsh
vagrant up --provider=talos           # Provision on first start
vagrant provision --provision-with check
vagrant provision                    # Rerun on a running guest
vagrant reload --provision           # Restart and rerun
vagrant up --no-provision            # Skip provisioning
```

Vagrant selects scripts by name and run mode. Normal repeat starts skip
completed once-only provisioners. For an existing VM use `vagrant provision`
after adding scripts. The provider checks ownership, waits up to 180 seconds
for verified SSH and runs `timeout 180 cloud-init status --wait`. Any nonzero
cloud-init status stops provisioning, including warnings. Each script gets
a private temporary directory. Cleanup runs even when upload or execution
fails. If SSH disconnects, check for leftover `/tmp/vagrant-talos-*`
directories on that guest.

Treat scripts, arguments and environment values as trusted shell input.
Keep secrets out of commands and output. Vagrant displays both guest
output streams. If a script fails, inspect the guest and rerun the named
provisioner explicitly after fixing it. Vagrant can record its run marker
before a script finishes. There is no rollback of guest changes.

Use inline scripts or local files. Remote URLs, custom upload paths,
provisioner-triggered reboots and communicator resets are unsupported.
Use `vagrant reload` for a graceful restart.

## Retire the guest

```zsh
vagrant halt
vagrant destroy
```

Halt requests graceful shutdown. The declared boot policy remains running,
so a host reboot can restart the VM. Destroy requires a stopped guest even
with `-f`, which skips the confirmation prompt. It checks the removal diff,
verifies disappearance and clears the local Vagrant ID. **Disks remain on
the host.** The provider blocks reuse of a name with retained disks.
Choose a new name or review storage separately.

## Development

Install Rake and Minitest for development. Run `rake` for unit tests and
package verification, then `rake smoke` to exercise the installed plugin
against a simulated Talos host. The smoke test uses a temporary Vagrant
home and SSH key. Neither suite needs cluster access.

See the [roadmap](docs/roadmap.md), [contribution guide](CONTRIBUTING.md)
and [security policy](SECURITY.md). Licensed under [Apache 2.0](LICENSE).

## AI-assisted development

The maintainer used AI tools to help write the plugin, develop tests and
draft documentation. The maintainer decides which changes to merge and
which versions to release.
