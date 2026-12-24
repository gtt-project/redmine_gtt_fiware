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

        private

        def delete_fiware_subscription_templates
          SubscriptionTemplate.where(project_id: id).delete_all
        end
      end
    end

  end
end
