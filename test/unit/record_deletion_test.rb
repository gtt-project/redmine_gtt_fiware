require File.expand_path('../../test_helper', __FILE__)

# Records a subscription template points at must stay deletable: a template
# may lose a preset or its member, but never block Redmine's own cleanup.
class RecordDeletionTest < ActiveSupport::TestCase
  fixtures :all

  def setup
    @connection = BrokerConnection.create!(
      name: 'Deletion broker', standard: 'NGSIv2',
      url: 'https://broker.example.com', auth_mode: 'browser'
    )
    @template = SubscriptionTemplate.create!(
      broker_connection: @connection, name: 'Deletion', status: 'active',
      subject: 'S', description: 'D', entities_string: '[{"type": "Sensor"}]',
      project_id: 1, tracker_id: 1, issue_status_id: 1, member_id: 1,
      issue_priority: IssuePriority.first, issue_category_id: 1, version_id: 3
    )
  end

  def test_removing_a_member_keeps_the_template_without_a_member
    Member.find(1).destroy
    assert_nil @template.reload.member_id
  end

  def test_deleting_a_user_keeps_the_template_without_a_member
    User.find(2).destroy
    assert_nil @template.reload.member_id
  end

  def test_deleting_a_category_clears_it_on_the_template
    IssueCategory.find(1).destroy
    assert_nil @template.reload.issue_category_id
  end

  def test_deleting_a_version_clears_it_on_the_template
    Issue.where(fixed_version_id: 3).update_all(fixed_version_id: nil)
    Version.find(3).destroy
    assert_nil @template.reload.version_id
  end

  def test_deleting_a_priority_clears_it_on_the_template
    priority = IssuePriority.first
    priority.destroy(IssuePriority.where.not(id: priority.id).first)
    assert_nil @template.reload.issue_priority_id
  end

  def test_deleting_a_project_deletes_its_templates
    Project.find(1).destroy
    assert_not Project.exists?(1)
    assert_not SubscriptionTemplate.exists?(@template.id)
    assert BrokerConnection.exists?(@connection.id), 'connections are instance-wide and stay'
  end

  def test_deleting_a_tracker_deletes_its_templates
    tracker = Tracker.create!(name: 'Short-lived', default_status_id: 1)
    @template.update_columns(tracker_id: tracker.id)
    tracker.destroy
    assert_not SubscriptionTemplate.exists?(@template.id)
  end
end
