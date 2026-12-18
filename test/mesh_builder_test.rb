require 'test_helper'

class MeshBuilderTest < Minitest::Test
  def test_initialization
    config_hash = { 'test' => { 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = { 'node1' => { private_key: 'key1', public_key: 'pub1' } }
    psk_map = { 'node1-node2' => 'psk123' }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)

    assert_equal config, builder.config
    assert_equal node_keys, builder.node_keys
    assert_equal psk_map, builder.psk_map
  end

  def test_an_outside_jump_host_is_never_a_wireguard_peer
    config_hash = {
      'test' => {
        'jump_hosts' => { 'bastion' => { 'host' => '203.0.113.5' } },
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1', 'jump_host' => 'bastion' },
          'node2' => { 'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'bastion' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = %w[node1 node2].to_h { |name| [name, { private_key: "#{name}-key", public_key: "#{name}-pub" }] }

    configs = Messhy::MeshBuilder.new(config, node_keys, { 'node1-node2' => 'psk123' }).build_all_configs

    assert_equal %w[node1 node2], configs.keys.sort
    configs.each_value { |wireguard_config| refute_includes wireguard_config, '203.0.113.5' }
  end

  def test_build_all_configs_returns_hash
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'node2' => { 'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'node2' => { private_key: 'key2', public_key: 'pub2' }
    }
    psk_map = { 'node1-node2' => 'psk123' }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)
    configs = builder.build_all_configs

    assert_kind_of Hash, configs
    assert configs.key?('node1')
    assert configs.key?('node2')
  end

  def test_build_config_for_node_raises_for_unknown_node
    config_hash = { 'test' => { 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    builder = Messhy::MeshBuilder.new(config, {}, {})

    error = assert_raises(Messhy::Error) do
      builder.build_config_for_node('nonexistent')
    end
    assert_match(/Node not found/, error.message)
  end

  def test_build_config_includes_dns_postup_when_dns_enabled
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'node2' => { 'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2' },
          'dns-server' => { 'host' => '3.3.3.3', 'mesh_ip' => '10.8.0.3' }
        },
        'dns' => {
          'enabled' => true,
          'provider' => 'dnsmasq',
          'domain' => 'mesh.internal',
          'interface' => 'wg0',
          'servers' => ['dns-server']
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'node2' => { private_key: 'key2', public_key: 'pub2' },
      'dns-server' => { private_key: 'key3', public_key: 'pub3' }
    }
    psk_map = {
      'dns-server-node1' => 'psk1',
      'dns-server-node2' => 'psk2',
      'node1-node2' => 'psk3'
    }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)
    wg_config = builder.build_config_for_node('node1')

    assert_includes wg_config, 'PostUp = resolvectl dns wg0 10.8.0.3'
    assert_includes wg_config, 'PostUp = resolvectl domain wg0 ~mesh.internal'
  end

  def test_build_config_omits_dns_postup_when_dns_disabled
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'node2' => { 'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'node2' => { private_key: 'key2', public_key: 'pub2' }
    }
    psk_map = { 'node1-node2' => 'psk123' }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)
    wg_config = builder.build_config_for_node('node1')

    refute_includes wg_config, 'resolvectl'
  end

  def test_build_config_uses_lan_endpoint_for_a_peer_on_the_same_network
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => {
            'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1',
            'lan' => { 'network' => 'gcp-virginia', 'ip' => '10.100.0.4' }
          },
          'node2' => {
            'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2',
            'lan' => { 'network' => 'gcp-virginia', 'ip' => '10.100.0.5' }
          }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'node2' => { private_key: 'key2', public_key: 'pub2' }
    }
    builder = Messhy::MeshBuilder.new(config, node_keys, 'node1-node2' => 'psk123')

    wg_config = builder.build_config_for_node('node1')

    assert_includes wg_config, 'AllowedIPs = 10.8.0.2/32'
    assert_includes wg_config, 'Endpoint = 10.100.0.5:51820'
  end

  def test_build_config_for_node_raises_for_missing_keys
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    builder = Messhy::MeshBuilder.new(config, {}, {})

    error = assert_raises(Messhy::Error) do
      builder.build_config_for_node('node1')
    end
    assert_match(/Keys not found/, error.message)
  end

  def test_build_config_includes_dnsmasq_restart_for_dns_server_node
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'dns-server' => { 'host' => '3.3.3.3', 'mesh_ip' => '10.8.0.3' }
        },
        'dns' => {
          'enabled' => true,
          'provider' => 'dnsmasq',
          'domain' => 'mesh.internal',
          'interface' => 'wg0',
          'servers' => ['dns-server']
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'dns-server' => { private_key: 'key3', public_key: 'pub3' }
    }
    psk_map = { 'dns-server-node1' => 'psk1' }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)
    wg_config = builder.build_config_for_node('dns-server')

    assert_includes wg_config, 'PostUp = sleep 1 && systemctl restart dnsmasq || true'
  end

  def test_build_config_omits_dnsmasq_restart_for_non_dns_node
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'dns-server' => { 'host' => '3.3.3.3', 'mesh_ip' => '10.8.0.3' }
        },
        'dns' => {
          'enabled' => true,
          'provider' => 'dnsmasq',
          'domain' => 'mesh.internal',
          'interface' => 'wg0',
          'servers' => ['dns-server']
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')
    node_keys = {
      'node1' => { private_key: 'key1', public_key: 'pub1' },
      'dns-server' => { private_key: 'key3', public_key: 'pub3' }
    }
    psk_map = { 'dns-server-node1' => 'psk1' }

    builder = Messhy::MeshBuilder.new(config, node_keys, psk_map)
    wg_config = builder.build_config_for_node('node1')

    refute_includes wg_config, 'systemctl restart dnsmasq'
  end
end
