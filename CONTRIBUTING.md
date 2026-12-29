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
