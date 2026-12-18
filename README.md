# messhy

A Ruby gem that configures a WireGuard mesh across hosts you control. Every node
connects directly to every other node.

## How it works

Messhy generates WireGuard keys and peer configuration, installs it over SSH,
and gives each node a stable private address. It is intended for small fleets
whose operators control every host and can explicitly allow WireGuard traffic
between peers.

## Installation

```bash
gem install messhy
```

Or add to your Gemfile:

```ruby
gem 'messhy'
```

## Quick Start

1. **Create config file**:

```yaml
# config/mesh.yml
production:
  network: 10.8.0.0/24
  user: ubuntu
  ssh_key: ~/.ssh/id_rsa
  verify_host_key: true
  
  nodes:
    db-primary:
      host: 34.12.234.81
      mesh_ip: 10.8.0.10
      lan:
        network: aws-virginia
        ip: 10.70.1.10

    db-standby:
      host: 52.23.45.67
      mesh_ip: 10.8.0.11
      lan:
        network: aws-virginia
        ip: 10.70.1.11

    app-1:
      host: 18.156.78.90
      mesh_ip: 10.8.0.20
```

2. **Setup mesh**:

```bash
messhy setup --environment=production
```

3. **Verify**:

```bash
messhy status
```

When mesh DNS is enabled, `messhy status` also prints DNS server health and record counts.

## Mesh DNS (optional)

Messhy can set up a lightweight internal DNS (dnsmasq) for the mesh so you can
use stable hostnames instead of raw IPs. It installs dnsmasq on designated nodes
and configures all mesh nodes to resolve a private domain over `wg0`.

Example config:

```yaml
production:
  <<: *shared
  dns:
    enabled: true
    provider: dnsmasq
    domain: mesh.internal
    interface: wg0
    servers:
      - app-us-1
      - app-eu-1
    auto_records: true
    records:
      db-primary.mesh.internal:
        - db-primary
        - db-standby-1
      db-replica.mesh.internal:
        - db-standby-1
```

Apply DNS without touching WireGuard:

```bash
messhy dns --environment=production
```

Use `messhy reconcile --environment=production` to update active peers without
restarting their WireGuard interfaces. Reconciliation uploads configuration
inside a private temporary directory and passes a separate owner-only file to
`wg syncconf`. Both temporary files are removed after a successful update or
a failed update with rollback. The installed and previous configurations remain
root-owned with mode `0600`.

## Secret Management

`messhy setup` stores generated WireGuard key pairs inside `.secrets/wireguard/*.yml` with `0600` permissions. Each node gets its own YAML file (`.secrets/wireguard/<node>.yml`) and all peer pre‑shared keys live in `.secrets/wireguard/psks.yml`. The directory is gitignored by default, and the Rails generator ensures the ignore rules are present in your application. After provisioning, copy the YAML files into 1Password (or another vault) and remove them from disk if you do not want long‑lived local copies.

If you want to pre-generate keys before rolling out configs, run:

```bash
messhy keygen --environment=production
```

## Trusting SSH Host Keys

Before running `messhy setup`, fetch each server's SSH fingerprint and add it to your local `known_hosts` file:

```bash
# Adds Ed25519/ECDSA/RSA host keys for every node defined in config/mesh.yml
bundle exec messhy trust-hosts --environment=production
```

If a server rotated keys or you resized an instance, clear the old entry as part of the same command:

```bash
bundle exec messhy trust-hosts --environment=production --force
```

This command uses `ssh-keyscan` under the hood and skips entries that already exist. If a host cannot be scanned (firewall / DNS issue), it will be listed at the end so you can add it manually. You can also call the Rails task `rails messhy:trust_hosts`.

## Rails Integration

1. Add the gem to your Rails application and run `bundle install`.
2. Generate the config stub and gitignore entries:

   ```bash
   rails generate messhy:install
   ```

3. Use the provided rake tasks from your app (they automatically use `RAILS_ENV`/`MESSHY_ENVIRONMENT`):

   ```bash
   rails messhy:trust_hosts   # ssh-keyscan every node
   rails messhy:setup         # deploy WireGuard configs
   rails messhy:status        # show current mesh status
   rails messhy:keygen        # pre-generate keys only
   ```

This keeps Rails + SSHKit conventions intact: tasks shell out to the Thor CLI, SSH host key verification is enforced by default, and WireGuard secrets stay outside of Git.

## CLI Commands

### Setup

```bash
# Initial setup (all nodes)
messhy setup
messhy setup --environment=production

# Setup with options
messhy setup --dry-run                    # Show what would be done
messhy setup --skip-node=app-1            # Skip specific node
messhy setup --only-node=db-primary       # Setup single node
```

For an existing mesh, import its live key material once through trusted SSH,
then reconcile additions or peer changes without restarting active WireGuard
interfaces:

```bash
messhy import-keys --environment=production
messhy reconcile --environment=production --dry-run
messhy reconcile --environment=production
```

`import-keys` writes the same mode-`0600` local secret files as initial setup
and never prints key material. `reconcile` validates each candidate config,
applies active peer changes with `wg syncconf`, and restores the previous config
if a live sync fails. Existing peers outside the source configuration are
preserved by default so another system can own adjacent mesh members. Pass
`--prune` only when the source configuration should remove those peers. Set
`ssh_known_hosts_file` to a reviewed file when the mesh should not depend on
the operator's global SSH configuration.

### Status & Monitoring

```bash
# Show all connections
messhy status

# Ping specific node
messhy ping app-1
messhy ping 10.8.0.20

# Test connectivity
messhy test-connectivity

# Show traffic statistics
messhy stats
messhy stats --node=db-primary
```

### Key & Access Management

```bash
# Generate WireGuard keys without touching configs
messhy keygen --environment=production
messhy keygen --skip-node=app-1

# Trust SSH host keys (uses ssh-keyscan)
messhy trust-hosts
messhy trust-hosts --force        # replace existing entries
messhy trust-hosts --known-hosts=/tmp/known_hosts
```

### Info

```bash
# List all nodes
messhy list

# Show node details
messhy show db-primary
```

## Configuration

See `config/mesh.example.yml` for a complete example.

### Basic Options

- `network`: CIDR network for VPN (default: `10.8.0.0/24`)
- `user`: SSH user (default: `ubuntu`)
- `ssh_key`: Path to SSH private key
- `mtu`: MTU size (default: `1280` for reliability)
- `listen_port`: WireGuard port (default: `51820`)
- `keepalive`: Keepalive interval in seconds (default: `25`)
- `dns`: Optional mesh DNS configuration (see below)

### DNS Options

When `dns.enabled: true`, messhy installs dnsmasq on the specified `dns.servers`
and configures all mesh nodes to resolve the `dns.domain` over the WireGuard
interface.

- `dns.enabled`: Enable mesh DNS
- `dns.provider`: `dnsmasq` (only provider today)
- `dns.domain`: Internal DNS domain (default: `mesh`)
- `dns.interface`: WireGuard interface (default: `wg0`)
- `dns.servers`: Node names that will run dnsmasq
- `dns.auto_records`: Auto-create `<node>.<domain>` for every node (default: `true`)
- `dns.records`: Extra records (values can be IPs or node names)
- `dns.ttl`: Local DNS TTL seconds (default: `30`)

### Node Configuration

Each node requires:

- `host`: Public IP or hostname used for SSH and as the WireGuard endpoint fallback
- `mesh_ip`: Stable IP inside the WireGuard network

Optional per-node overrides:

- `lan`: A shared private transport with `network` and `ip`. Peers on the same
  named network use the LAN IP as their WireGuard endpoint; all other peers use
  `host`.
- `ssh_user` / `ssh_port`: Override SSH access details (defaults to top-level `user` and port 22)
- `ssh_key`: Override SSH key for a specific node
- `jump_host`: Reach the node over SSH through another node or a `jump_hosts`
  entry (see below)
- `listen_port`: WireGuard UDP port (defaults to top-level `listen_port`)
- `region`: Documentation / metadata field

### Jump Hosts

A node that accepts SSH only from another machine names it in `jump_host`. That
can be another node, or an entry in `jump_hosts` for a machine outside the mesh.
Messhy only connects through a `jump_hosts` entry: it never installs WireGuard
there or adds it as a peer. Give each entry a `host`, and optionally a `user`,
`port` and `ssh_key`; unset values fall back to the top-level `user` and
`ssh_key`. The jump hop offers only the jump's key and checks its host key
against the same known-hosts settings. A `jump_hosts` name must not match a node
name.

```yaml
production:
  jump_hosts:
    bastion:
      host: 203.0.113.5
      user: ubuntu
      ssh_key: ~/.ssh/bastion

  nodes:
    app-1:
      host: 18.156.78.90
      mesh_ip: 10.8.0.20
      jump_host: bastion
```

## Firewall Requirements

Only one port needs to be opened on each node:

```bash
# UFW
ufw allow 51820/udp

# iptables
iptables -A INPUT -p udp --dport 51820 -j ACCEPT
```

## Architecture

### Full Mesh Topology

```
         Node A
        /   |   \
       /    |    \
      /     |     \
   Node B - + - Node C
      \     |     /
       \    |    /
        \   |   /
         Node D
```

**Every node connects directly to every other node:**
- No central point of failure
- Optimal routing (direct connections)
- Scales to ~50 nodes

## Capacity and performance

A full mesh creates one peer relationship between every pair of nodes, so the
configuration grows quadratically. Messhy is designed for small fleets (about
50 nodes or fewer), not large or frequently changing membership. Throughput,
latency, and CPU overhead depend on the hosts, network path, MTU, and workload;
benchmark the actual topology before relying on a capacity estimate.

## Security boundaries

- `trust-hosts` collects host keys with `ssh-keyscan`; verify fingerprints over
  a separate trusted channel before relying on them.
- Anyone with a generated node private key can impersonate that node. Store
  `.secrets/wireguard` in an encrypted vault and rotate keys after suspected
  disclosure or membership changes.
- Messhy configures WireGuard, but it does not replace host firewalls, patching,
  SSH hardening, or application-level authentication.
- Full-mesh membership grants direct network reachability. Only enroll hosts
  that should be able to reach one another.

## Troubleshooting

### Node can't connect

```bash
# Check WireGuard is running
systemctl status wg-quick@wg0

# Check interface
wg show wg0

# Check firewall
ufw status | grep 51820

# Test connectivity
ping 10.8.0.x

# Check logs
journalctl -u wg-quick@wg0 -f
```

### High latency

```bash
# Try lower MTU (in mesh.yml)
mtu: 1280  # instead of 1420

# Redeploy
messhy setup
```

## Requirements

- Ruby 4.0+
- WireGuard tools (`wg` command)
- Target servers with Linux kernel 5.6+ (WireGuard built-in)
- SSH key-based authentication

## Contributing

Bug reports and pull requests are welcome on GitHub.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

---

Maintained by [BoringCache](https://github.com/boringcache).
