require 'test_helper'

class ConfigurationTest < Minitest::Test
  def test_initialization_with_defaults
    config_hash = {
      'development' => {
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'development')

    assert_equal 'development', config.environment
    assert_equal '10.8.0.0/24', config.network
    assert_equal 'ubuntu', config.user
    assert_equal 1280, config.mtu
    assert_equal 51_820, config.listen_port
    assert_equal 25, config.keepalive
    assert_equal true, config.verify_host_key
    refute config.dns_enabled?
  end

  def test_initialization_with_custom_values
    config_hash = {
      'production' => {
        'network' => '10.9.0.0/16',
        'user' => 'deploy',
        'mtu' => 1420,
        'listen_port' => 55_555,
        'keepalive' => 30,
        'verify_host_key' => false,
        'nodes' => {
          'server1' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.9.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'production')

    assert_equal 'production', config.environment
    assert_equal '10.9.0.0/16', config.network
    assert_equal 'deploy', config.user
    assert_equal 1420, config.mtu
    assert_equal 55_555, config.listen_port
    assert_equal 30, config.keepalive
    assert_equal false, config.verify_host_key
  end

  def test_dns_defaults
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    refute config.dns_enabled?
    assert_equal 'dnsmasq', config.dns_provider
    assert_equal 'mesh', config.dns_domain
    assert_equal 'wg0', config.dns_interface
    assert_equal 30, config.dns_ttl
    assert config.dns_auto_records?
    assert_equal({}, config.dns_records)
  end

  def test_dns_validation_requires_servers
    config_hash = {
      'test' => {
        'dns' => {
          'enabled' => true,
          'domain' => 'mesh.internal'
        },
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/DNS servers are required/, error.message)
  end

  def test_dns_validation_requires_domain
    config_hash = {
      'test' => {
        'dns' => {
          'enabled' => true,
          'domain' => '',
          'servers' => ['node1']
        },
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/DNS domain is required/, error.message)
  end

  def test_dns_validation_requires_valid_server_nodes
    config_hash = {
      'test' => {
        'dns' => {
          'enabled' => true,
          'domain' => 'mesh.internal',
          'servers' => ['missing-node']
        },
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/DNS server node not found/, error.message)
  end

  def test_node_names
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' },
          'beta' => { 'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert_equal %w[alpha beta], config.node_names
  end

  def test_node_config
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => { 'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    node = config.node_config('alpha')
    assert_equal '1.1.1.1', node['host']
    assert_equal '10.8.0.1', node['mesh_ip']
  end

  def test_normalizes_the_deprecated_private_ip
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => { 'host' => '1.1.1.1', 'private_ip' => '10.8.0.1' }
        }
      }
    }

    node = Messhy::Configuration.new(config_hash, 'test').node_config('alpha')

    assert_equal '10.8.0.1', node['mesh_ip']
    refute node.key?('private_ip')
  end

  def test_rejects_conflicting_mesh_ip_names
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => {
            'host' => '1.1.1.1',
            'mesh_ip' => '10.8.0.1',
            'private_ip' => '10.8.0.2'
          }
        }
      }
    }

    error = assert_raises(Messhy::Error) { Messhy::Configuration.new(config_hash, 'test') }

    assert_match(/conflicting 'mesh_ip' and deprecated 'private_ip'/, error.message)
  end

  def test_uses_the_peer_lan_ip_on_a_shared_network
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => {
            'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1',
            'lan' => { 'network' => 'gcp-virginia', 'ip' => '10.100.0.4' }
          },
          'beta' => {
            'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2',
            'lan' => { 'network' => 'gcp-virginia', 'ip' => '10.100.0.5' }
          }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert_equal '10.100.0.5', config.peer_endpoint_for('alpha', 'beta')
  end

  def test_uses_the_peer_host_across_different_networks
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => {
            'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1',
            'lan' => { 'network' => 'gcp-virginia', 'ip' => '10.100.0.4' }
          },
          'beta' => {
            'host' => '2.2.2.2', 'mesh_ip' => '10.8.0.2',
            'lan' => { 'network' => 'aws-virginia', 'ip' => '10.70.1.10' }
          }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert_equal '2.2.2.2', config.peer_endpoint_for('alpha', 'beta')
  end

  def test_validate_requires_a_complete_lan
    config_hash = {
      'test' => {
        'nodes' => {
          'alpha' => {
            'host' => '1.1.1.1', 'mesh_ip' => '10.8.0.1',
            'lan' => { 'network' => 'gcp-virginia' }
          }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }

    assert_match(/lan missing 'ip'/, error.message)
  end

  def test_network_prefix_length
    config_hash = {
      'test' => {
        'network' => '10.10.0.0/16',
        'nodes' => {}
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert_equal 16, config.network_prefix_length
  end

  def test_network_prefix_length_defaults_to_twenty_four
    config_hash = {
      'test' => {
        'network' => '10.10.0.0',
        'nodes' => {}
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert_equal 24, config.network_prefix_length
  end

  def test_validate_raises_when_no_nodes
    config_hash = {
      'test' => {
        'nodes' => {}
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/No nodes defined/, error.message)
  end

  def test_validate_raises_when_node_missing_host
    config_hash = {
      'test' => {
        'nodes' => {
          'bad_node' => { 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/missing 'host'/, error.message)
  end

  def test_validate_raises_when_node_missing_mesh_ip
    config_hash = {
      'test' => {
        'nodes' => {
          'bad_node' => { 'host' => '1.2.3.4' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/missing 'mesh_ip'/, error.message)
  end

  def test_validate_returns_true_when_valid
    config_hash = {
      'test' => {
        'nodes' => {
          'node1' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert config.validate!
  end

  def test_validate_accepts_a_known_jump_host
    config_hash = {
      'test' => {
        'nodes' => {
          'jump' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' },
          'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'jump' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert config.validate!
    assert_equal '1.2.3.4', config.jump_host_config('target').fetch('host')
  end

  def test_validate_rejects_an_unknown_jump_host
    config_hash = {
      'test' => {
        'nodes' => {
          'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'missing' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/jump_host not found: missing/, error.message)
  end

  def test_validate_rejects_a_self_referencing_jump_host
    config_hash = {
      'test' => {
        'nodes' => {
          'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'target' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/cannot use itself as jump_host/, error.message)
  end

  def test_validate_accepts_an_outside_jump_host_that_never_joins_the_mesh
    config_hash = {
      'test' => {
        'jump_hosts' => { 'bastion' => { 'host' => '203.0.113.5', 'user' => 'bastion-user' } },
        'nodes' => {
          'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'bastion' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    assert config.validate!
    assert_equal '203.0.113.5', config.jump_host_config('target').fetch('host')
    assert_equal ['target'], config.node_names
    assert_nil config.node_config('bastion')
  end

  def test_validate_rejects_an_outside_jump_host_without_a_host
    config_hash = {
      'test' => {
        'jump_hosts' => { 'bastion' => { 'user' => 'ubuntu' } },
        'nodes' => { 'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'bastion' } }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/Jump host bastion missing 'host'/, error.message)
  end

  def test_validate_rejects_an_outside_jump_host_named_like_a_node
    config_hash = {
      'test' => {
        'jump_hosts' => { 'web' => { 'host' => '203.0.113.5' } },
        'nodes' => {
          'web' => { 'host' => '1.2.3.4', 'mesh_ip' => '10.8.0.1' },
          'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'web' }
        }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(/Jump host web has the same name as a node/, error.message)
  end

  def test_validate_rejects_an_outside_jump_host_key_that_does_not_exist
    config_hash = {
      'test' => {
        'jump_hosts' => { 'bastion' => { 'host' => '203.0.113.5', 'ssh_key' => '/nonexistent/jump-key' } },
        'nodes' => { 'target' => { 'host' => '5.6.7.8', 'mesh_ip' => '10.8.0.2', 'jump_host' => 'bastion' } }
      }
    }
    config = Messhy::Configuration.new(config_hash, 'test')

    error = assert_raises(Messhy::Error) { config.validate! }
    assert_match(%r{Jump host bastion ssh_key not found: /nonexistent/jump-key}, error.message)
  end

  def test_verify_host_key_mode_always
    config_hash = { 'test' => { 'verify_host_key' => true, 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    assert_equal :always, config.verify_host_key_mode

    config_hash = { 'test' => { 'verify_host_key' => 'always', 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    assert_equal :always, config.verify_host_key_mode
  end

  def test_verify_host_key_mode_accept_new
    config_hash = { 'test' => { 'verify_host_key' => 'accept_new', 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    assert_equal :accept_new, config.verify_host_key_mode
  end

  def test_verify_host_key_mode_never
    config_hash = { 'test' => { 'verify_host_key' => false, 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    assert_equal :never, config.verify_host_key_mode

    config_hash = { 'test' => { 'verify_host_key' => 'never', 'nodes' => {} } }
    config = Messhy::Configuration.new(config_hash, 'test')
    assert_equal :never, config.verify_host_key_mode
  end
end
