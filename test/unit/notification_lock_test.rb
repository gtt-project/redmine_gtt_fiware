require File.expand_path('../../test_helper', __FILE__)

# Uses two real database connections, so it cannot run inside the usual test
# transaction and removes its own records.
class NotificationLockTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  fixtures :projects, :trackers, :projects_trackers, :issue_statuses,
           :users, :email_addresses, :members, :member_roles, :roles,
           :enumerations, :issues, :journals, :workflows

  ENTITY = { 'id' => 'urn:lock:1', 'type' => 'Sensor' }.freeze

  # Widens the gap between looking for a recent issue and saving a new one.
  class SlowProcessor < RedmineGttFiware::NotificationProcessor
    private

    def build_issue(entity)
      super.tap { sleep 0.5 }
    end
  end

  def setup
    @connection = BrokerConnection.create!(
      name: 'Lock test', standard: 'NGSIv2', url: 'https://broker.example.com', auth_mode: 'browser'
    )
    @template = SubscriptionTemplate.create!(
      broker_connection_id: @connection.id, status: 'active', name: 'Lock test', subject: 'S',
      description: 'D',
      entities_string: '[{"type": "Sensor"}]', threshold_create: 3600, project_id: 1, tracker_id: 1,
      issue_status_id: 1, issue_priority_id: IssuePriority.first.id, member_id: 1
    )
  end

  def teardown
    Issue.where(subscription_template_id: @template.id).destroy_all if @template
    @template&.destroy
    @connection&.destroy
  end

  def process_twice_at_once
    threads = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          User.current = User.find(2)
          SlowProcessor.new(SubscriptionTemplate.find(@template.id)).process(ENTITY)
        end
      end
    end
    threads.map(&:value)
  end

  def test_simultaneous_notifications_for_one_entity_create_one_issue
    results = process_twice_at_once
    assert results.all?(&:saved?)
    assert_equal 1, results.count(&:created?)
    assert_equal 1, Issue.where(subscription_template_id: @template.id).count
    assert_equal 0, held_locks
  end

  def test_the_lock_is_released_after_an_error
    processor = RedmineGttFiware::NotificationProcessor.new(@template)
    processor.stubs(:build_issue).raises('broken')
    assert_raises(RuntimeError) { processor.process(ENTITY) }
    assert_equal 0, held_locks
  end

  def held_locks
    Issue.connection.select_value(<<~SQL.squish).to_i
      SELECT count(*) FROM pg_locks
      WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())
    SQL
  end
end
