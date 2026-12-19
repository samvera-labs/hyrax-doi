# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::WorkLock do
  before { stub_const("#{described_class}::WAIT", 0.01) }

  it 'returns what the block returned' do
    expect(described_class.hold('a-work') { :done }).to eq :done
  end

  it 'keeps a second holder out until the first finishes' do
    described_class.hold('a-work') do
      expect { described_class.hold('a-work') { nil } }.to raise_error(Hyrax::LockManager::UnableToAcquireLockError)
    end

    expect(described_class.hold('a-work') { :free }).to eq :free
  end

  it 'lets different works proceed at once' do
    expect(described_class.hold('one') { described_class.hold('two') { :both } }).to eq :both
  end

  it 'is released when the block raises' do
    expect { described_class.hold('a-work') { raise 'failed' } }.to raise_error('failed')

    expect(described_class.hold('a-work') { :free }).to eq :free
  end

  it 'leaves the only Redis connection free while it is held' do
    original = Hyrax.config.redis_connection
    Hyrax.config.redis_connection = ConnectionPool.new(size: 1, timeout: 0.1) { original.then(&:dup) }

    in_use = described_class.hold('a-work') { Hyrax.config.redis_connection.available }
    expect(in_use).to eq 1
  ensure
    Hyrax.config.redis_connection = original
  end
end
