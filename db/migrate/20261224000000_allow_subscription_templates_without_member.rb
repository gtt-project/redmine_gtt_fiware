# Removing a member from a project keeps the member's subscription templates
# (MemberPatch nullifies the reference), but the column did not accept NULL,
# so the removal itself failed. A template without a member creates no issues
# until somebody picks a new one in the form.
class AllowSubscriptionTemplatesWithoutMember < ActiveRecord::Migration[7.2]
  def up
    change_column_null :fiware_subscription_templates, :member_id, true
  end

  # Restoring NOT NULL would fail as soon as one template lost its member, and
  # with it the whole uninstall. A nullable column does no harm.
  def down; end
end
