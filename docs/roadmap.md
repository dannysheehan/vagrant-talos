# Roadmap

The first milestone is safe management of one native VM on one Talos host.

1. [x] Read VM status and distinguish absence from errors.
2. [x] Validate a requested VM against available memory, storage and image identity.
3. [x] Preview a single VirtualMachineConfig addition before applying it.
4. [x] Add explicit creation, ownership checks, graceful power operations, first-boot settings and verified SSH access.
5. [x] Retire a stopped machine while preserving its volumes. Require a separate
   explicit operation for permanent disk deletion.

## Hardware validation

A disposable Ubuntu 24.04 cloud guest on a local pool passed the following
checks on Linux with Vagrant 2.4.9 and talosctl 1.15.0.

- Preview and create a guest with 1 vCPU, 1 GiB RAM and a 4 GiB root disk.
- Repeat up and verify the plan reports an unchanged definition.
- Connect with both SSH command paths and verify cloud-init completes.
- Halt gracefully and restart. Verify a new boot ID and the same pinned key.
- Halt again, destroy the definition, verify disk retention and confirm
  planning the same name fails.

A separate Ubuntu 24.04.5 guest with 768 MiB RAM exercised single-file
upload, Debian package installation and nftables persistence. Initial reload
stopped at the memory check after the guest populated the file cache. After
the bounded cache accounting change, the same guest passed 26 pre-reboot
checks, a graceful reload with a new Linux boot ID and six restore checks.

An earlier local build of 0.1.0.pre.2 passed the Linux x86-64 package
test matrix on 16 guests (512 checks). The matrix predates the reload
checks that now run before shutdown. It exercised Ubuntu 22.04, 24.04 and
26.04, Debian 12, 13 and Forky daily, Rocky Linux 9 and 10, AlmaLinux
8, 9 and 10, Fedora 44 and 45, Amazon Linux 2023, and openSUSE Leap
15.6 and 16.1. Each guest used 1 vCPU and 768 MiB of RAM. Each completed
26 fixture checks before reload and six checks after a verified boot ID
change. These results include retries.

- Amazon Linux needed temporary guest swap for DNF metadata at this RAM size.
- Forky needed an explicit DHCP fallback for the virtio interface.
- Fedora 44 reported a cloud-init hostname warning. The runner verified
  the expected hostname and rejected any other warning.
- The conditional firewalld coexistence check did not run on these images.

A separate Ubuntu 24.04 hardware test used the packaged shell provisioner
on a previously rebooted Talos 1.15 worker with a 1 GiB guest. First boot ran
an unprivileged inline script and a local script as root with arguments
and an environment variable. Repeat up skipped both. A named failure
reported exit 17 and left no script directory. A named reload changed the
boot ID and repeated only the selected script. After halt and destroy,
the host configuration matched its original contents. The disposable disk
was removed separately. The 16-guest matrix did not exercise this feature.

A disposable Ubuntu 24.04 guest with 1 GiB RAM passed the packaged file
and folder tests on Linux. A shell step verified the single file, nested
directory and exclusions after first boot. Manual sync and reload with
`--no-provision` refreshed the source tree and preserved a guest-only
file. Named file reprovisioning left the directory copy unchanged.
The VM and its test disk were removed separately. These checks cover
one guest image.

Other network topologies and controller platforms still need validation.
The packaged smoke test exercises these actions against a simulated host.
No Kubernetes controller or Corral service is required by this design.

## Multi-machine upgrade

On Linux with Vagrant 2.4.9, two Ubuntu 24.04 guests shared a Vagrantfile
and a Talos worker. Each had one vCPU, 704 MiB RAM and an 8 GiB disk.
Installed the published pre.3 gem over pre.2 in the same isolated Vagrant
home while both guests were running. Both release checksums matched.

- Both plans stayed unchanged. Local ownership IDs, pinned SSH entries,
  provisioning markers, guest machine IDs, boot IDs and test files matched.
- A serial repeat start skipped completed shell steps. Named file provisioning
  and rsync delivered the correct files to each guest. The second guest
  remained untouched during the first transfer.
- Removing the second guest left the first accessible with the same boot ID.
  Removed the retained test disks separately and verified both workers'
  original configurations and unchanged VM out-of-memory kill counts.

Cross-host validation was partial during this upgrade test. With one target per invocation, a
wrong-host preview failed safely. The second worker rejected creation
because its VM memory group lacked immediately available headroom.
No simultaneous two-worker upgrade was exercised.

## Per-machine node selection

The development gem passed validation and status across two live workers
with `TALOS_NODE` unset. A disposable Ubuntu guest on the first worker
passed creation, shell provisioning, SSH, graceful shutdown and removal.
A conflicting environment address did not override the configured node.
Switching to the identical address via the environment preserved the plan.
Both original host configurations were restored and the test disk removed.

The second worker still lacked VM memory headroom. The packaged smoke test
covers simultaneous guests on two simulated workers, including identical
guest names, target mismatch rejection and independent power and removal.

## Two-worker startup with extended cache credit

A Linux controller running Vagrant 2.4.9 used one Vagrantfile to start
two disposable Ubuntu 24.04 guests serially on separate Talos workers.
Each guest had one vCPU, 704 MiB RAM and an 8 GiB disk. Each worker
retained its 5 GiB VM limit. The second worker already hosted two guests
with 3 GiB configured RAM. The default preview rejected a third guest
with about 1 MiB free. Only this guest opted into extended cache credit.

Both guests ran concurrently. SSH, shell provisioning, repeat plans,
named file provisioning and rsync passed on both hosts. The second
worker reclaimed about 693 MiB of inactive file cache during startup.
Its memory limit event count increased and pressure totals rose by about
19 ms. Neither VM group recorded an OOM kill. This was a short functional
test with idle workloads. A busy guest can have different reclaim costs.

Removing the second guest left the first guest's boot ID unchanged.
Both original host configuration hashes matched after retirement.
Both disposable disks were removed and the original guests stayed ready.

## Live pre.3 to pre.4 upgrade

A Linux x86-64 controller used Vagrant 2.4.9, talosctl 1.15.0 and the
checksum-verified GitHub gems. Two disposable Ubuntu 24.04 guests shared
one Vagrantfile on separate Talos workers. Each guest had one vCPU,
704 MiB RAM and an 8 GiB local disk. Both passed default preflight.
Extended cache credit was disabled throughout this test.

1. With pre.3, select each worker with `TALOS_NODE` and start its named
   guest. Verify a shell marker, uploaded file and rsync copy. Record
   hashes of the local ID, pinned SSH entry, provisioning marker, host
   configuration and guest identity including the boot ID.
2. Install pre.4 into the same isolated Vagrant home with both guests
   running. Keep the original project and keys. Each named plan returned
   `unchanged`. SSH worked and all hashes matched.
3. Move the exact same addresses to per-machine `node` settings and unset
   `TALOS_NODE`. Both plans remained unchanged. Serial repeat `up` synced
   files and skipped completed provisioners. All hashes still matched.
4. A deliberately mismatched target failed the hostname check during
   preview. Restore the correct setting before continuing.
5. Reload just the first guest with `--no-provision`. Its boot ID changed,
   its files and SSH pin survived, and its shell marker still had one
   line. The second guest retained its original boot ID and files.
6. Retire the guests separately. After the first removal the second
   guest still matched its baseline. Both original host configuration
   hashes matched after retirement. Removed the two retained test disks
   separately. Neither worker recorded a VM cgroup OOM kill.

## Beta scope

Recommend a GitHub beta for Linux lab users on the tested versions above.
Use local disks, trusted cloud-init images, serial changes and one writer
per host. Keep disk retention on destroy and the current conservative
memory policy. Treat extended cache credit as experimental.

For the beta candidate, rerun the package checks and repeat the live
upgrade from pre.4 before tagging. Check both a fresh install and an
existing project against the exact candidate gem. Stop on an unexpected
plan, changed SSH pin, lost ownership or unrequested guest restart.

Before recommending wider use, exercise recovery after a lost apply
response, sustained contention with extended cache credit, and a broader
guest image matrix on the current code. The earlier 16-image run predates
file provisioning and per-machine targets. Other controller operating
systems and concurrent writers remain outside the tested scope.
