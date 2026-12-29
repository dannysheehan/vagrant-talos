# Contributing

Start with the local checks in the README. Use a branch and open a pull
request with the behavior change, test results and any compatibility limits.

Use synthetic fixtures and documentation addresses such as 192.0.2.10.
Never attach a real machine configuration, talosconfig, cloud-init seed,
private key, console output or production inventory. CI must work without
a hypervisor or access to a private network.

Add tests for missing resources and failed requests as well as success.
A transport or authorization failure must never be treated as proof that
a VM is absent. Keep removal of a VM separate from deletion of its disks.

## Packaging

Keep the version in `lib/vagrant_talos/version.rb`. Run `rake` from a clean
checkout to build and inspect the gem under `pkg/`. Use `rake smoke` with
Vagrant 2.4.9 and OpenSSH on Linux before proposing a release.
The runtime uses Vagrant's plugin API and Ruby libraries bundled with
Vagrant. Keep development tools out of runtime dependencies.

## Release checklist

1. Review the changelog, version, tested platforms and migration notes.
2. Check CI, review the gem file list and repeat the hardware checks in
   [the roadmap](docs/roadmap.md) for lifecycle changes.
3. After maintainer approval, tag the reviewed commit with its version,
   build from a clean checkout and record the SHA-256 checksum.
4. Verify ownership of the gem name before a separate publishing decision.
   CI has no publishing credentials or release step.
