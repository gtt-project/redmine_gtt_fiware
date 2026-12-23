module RedmineGttFiware
  module ProjectPatch

    def self.apply
      Project.class_eval do
        has_many :subscription_templates, dependent: :delete_all

        # prepend: the issues and modules are deleted by callbacks that were
        # declared earlier.
        before_destroy :remember_published_fiware_issues, prepend: true
        after_commit :withdraw_published_fiware_issues, on: :destroy

        private

        def remember_published_fiware_issues
          @published_fiware_issues = RedmineGttFiware::Emitter.published_issues(self)
        end

        def withdraw_published_fiware_issues
          RedmineGttFiware::Emitter.withdraw_all(@published_fiware_issues || [])
        end
      end
    end

  end
end

