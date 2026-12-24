module RedmineGttFiware
  module ProjectPatch

    def self.apply
      Project.class_eval do
        has_many :subscription_templates

        # Prepended, so it runs before core's own callbacks: those delete the
        # project's members, versions and issue categories, which the
        # templates reference by foreign key. A plain dependent: :delete_all
        # would run after them, too late.
        before_destroy :delete_fiware_subscription_templates, prepend: true

        # prepend: the issues and modules are deleted by callbacks that were
        # declared earlier.
        before_destroy :remember_published_fiware_issues, prepend: true
        after_commit :withdraw_published_fiware_issues, on: :destroy

        private

        def delete_fiware_subscription_templates
          SubscriptionTemplate.where(project_id: id).delete_all
        end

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
