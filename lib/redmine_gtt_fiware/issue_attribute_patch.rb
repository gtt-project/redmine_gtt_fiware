module RedmineGttFiware
  # Optional issue attributes a subscription template can preset. Deleting one
  # of these records clears it on the templates, like core clears it on
  # issues. Without this, the foreign keys made the deletion fail.
  module IssueAttributePatch
    def self.apply
      {
        Version => 'version_id',
        IssueCategory => 'issue_category_id',
        IssuePriority => 'issue_priority_id'
      }.each do |model, foreign_key|
        model.has_many :subscription_templates, foreign_key: foreign_key, dependent: :nullify
      end
    end
  end
end
