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
4. Publish a GitHub release with the verified gem and SHA256SUMS. Keep the
   original checksum independently. Publishing on GitHub does not push the gem
   to RubyGems.
5. Once the maintainer approves distribution on RubyGems, use the manual
   [publishing workflow](.github/workflows/publish.yml) on `main`. Enter the
   version without a leading `v` and the tested gem's SHA-256. The workflow
   verifies the published asset and uploads those exact bytes. Never supply
   a long-lived gem token.

### Trusted publisher setup

Register a [pending trusted publisher](https://rubygems.org/profile/oidc/pending_trusted_publishers)
for `vagrant-talos` with owner `dannysheehan`, repository `vagrant-talos`,
workflow filename `publish.yml` and environment `rubygems`. Set the numeric
RubyGems account ID shown on that page as the GitHub environment variable
`RUBYGEMS_OWNER_ID` for the first push. Restrict that environment to the
`main` branch. After the first push, confirm ownership on RubyGems and
remove the variable. Existing gems need a trusted publisher configured in
the gem's settings.

Review changes to the workflow and the environment carefully. Only the
publishing job requests an OIDC token. It uses no source checkout or build
scripts. See [RubyGems trusted publishing](https://guides.rubygems.org/trusted-publishing/).

## Security checks

Pull requests run dependency review for newly introduced advisories of
moderate severity or higher. The security job runs on pull requests,
main pushes and weekly. It scans reachable commit history with Gitleaks
and checks GitHub workflows with actionlint. GitHub CodeQL runs separately.

Renovate proposes routine dependency changes on Mondays before 06:00
in Brisbane. It requires a release timestamp and seven days of age,
groups minor and patch changes, and leaves merging to a maintainer.
Dependabot handles vulnerability alerts and security-only updates
independently of this routine schedule. Keep actions pinned to full commit
SHAs and verify checksums when updating standalone downloads.

Use Bundler 2.6.9 with the checked-in lockfile. Run `bundle install`,
`bundle exec rubocop` and `bundle exec bundle-audit check --update`.
Run Vagrant smoke checks outside Bundler in the isolated test home.
Refresh the lock with `bundle lock --add-checksums` after dependency or
plugin version changes and review the resulting checksums.
