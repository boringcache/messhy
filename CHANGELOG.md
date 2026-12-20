# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- Reconcile active WireGuard interfaces on Ubuntu 26.04 with its default
  AppArmor policy.

## [0.10.0] - 2026-12-18

### Added

- Reach a node over SSH through a jump host outside the mesh. A node's
  `jump_host` can name an entry in `jump_hosts`, with its own `host`, `user`,
  `port` and `ssh_key`. Messhy only connects through that entry: it never
  installs WireGuard there or adds it as a peer.

## [0.9.4] - 2026-12-03

### Security

- Require Net::SSH 8.1.2 or newer for SSH connections.

## [0.9.3] - 2026-10-05

### Fixed

- Keep temporary WireGuard configurations private during reconciliation and
  remove them after successful updates or failed updates with rollback.

## [0.9.2] - 2026-10-02

### Changed

- Update development dependencies.
- Link gem source metadata to the matching release tag.

## [0.9.1] - 2026-09-02

### Fixed

- Preserve live peers outside the source-owned mesh during reconciliation.
  Exact-source pruning is available only through the explicit `--prune` option.

## [0.9.0] - 2026-09-02

### Added

- Per-node `jump_host` routing for SSH bootstrap without copying private keys to the jump host.
- Strict known-hosts file configuration, live key import, and sequential
  `wg syncconf` reconciliation for adding nodes without restarting active interfaces.
- Optional `lan` transports that route WireGuard directly over a shared named
  private network and fall back to each peer's public `host` otherwise.

### Changed

- Rename the WireGuard identity from `private_ip` to `mesh_ip`. Existing
  `private_ip` configuration is normalized at load time for compatibility.

## [0.8.3] - 2026-08-20

### Changed

- Require Ruby 4.0 or newer.
- Align runtime and development dependencies with the maintained toolchain.
- Add blocking test, lint, dependency-audit, and package-build CI checks.
- Add automated Bundler and GitHub Actions dependency updates.
- Document key custody, SSH trust, and full-mesh security boundaries.

## [0.1.0] - 2025-01-21

### Added
- Initial release of Messhy
- Full WireGuard VPN mesh network setup across any VMs
- Every node connects directly to every other node (full mesh topology)
- Automated WireGuard installation and configuration
- Dynamic key generation and distribution
- Automatic peer configuration across all nodes
- Rails integration with generators and rake tasks
- Standalone Ruby support (no Rails dependency required)
- SSH-based deployment (no Python, Ansible, or Kubernetes)
- Health checking and status monitoring
- WireGuard status parsing and connection verification
- Host trust management for SSH connections
- Support for both public and private IP addresses
- YAML-based configuration with ERB support
- Secret management via environment variables or command execution

### Technical Details
- Uses SSHKit for SSH operations
- Thor-based CLI interface with `messhy` command
- Automatic IP allocation for VPN network (10.8.0.0/24 by default)
- UDP port configuration (default: 51820)
- Compatible with Ubuntu 20.04+ servers (Debian-based distributions)
- Ruby >= 3.4.0 required

### Commands
- `messhy setup` - Deploy WireGuard mesh network
- `messhy status` - Check mesh network health and connectivity
- `messhy add_node` - Add new node to existing mesh
- `messhy remove_node` - Remove node from mesh
