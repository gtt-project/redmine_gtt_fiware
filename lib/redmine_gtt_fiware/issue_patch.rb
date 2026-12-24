module RedmineGttFiware
  # Issue lifecycle hooks for emission (#69, step 1). after_commit so the
  # broker only ever sees persisted state; all guards (instance id, project
  # opt-in, privacy, echo suppression) live in the Emitter.
  module IssuePatch
    # A copy keeps the entity it is about, but not the template. The template
    # reference marks the issue that later notifications update, and a newer
    # copy would take that role over from the original.
    module CopyWithoutTemplate
      def copy_from(...)
        super.tap { self.subscription_template_id = nil }
      end
    end

    def self.apply
      Issue.prepend CopyWithoutTemplate
      Issue.class_eval do
        # subscription_template_id has existed since the notification pipeline;
        # the federation panel (#70) is the first reader of the association.
        belongs_to :subscription_template, optional: true

        after_update :remember_fiware_emission_scope
        after_rollback :forget_fiware_emission_scope
        after_commit :emit_fiware_issue_entity, on: [:create, :update]
        after_commit :emit_fiware_issue_deletion, on: :destroy

        private

        # Where the issue was published before this transaction. An issue can
        # be saved several times in one transaction; the first save counts.
        def remember_fiware_emission_scope
          @fiware_emission_scope ||= RedmineGttFiware::Emitter::Scope.new(
            project_id_before_last_save, tracker_id_before_last_save
          )
        end

        def forget_fiware_emission_scope
          @fiware_emission_scope = nil
        end

        def emit_fiware_issue_entity
          previous = forget_and_return_fiware_emission_scope
          # Destroying a subtask saves its parent. When the parent is destroyed
          # in the same transaction, Rails runs this callback on that copy and
          # skips the deletion callback of the parent itself.
          return RedmineGttFiware::Emitter.delete(self) unless Issue.exists?(id)

          RedmineGttFiware::Emitter.withdraw(self, previous: previous) if previous
          RedmineGttFiware::Emitter.upsert(self)
        end

        def forget_and_return_fiware_emission_scope
          @fiware_emission_scope.tap { forget_fiware_emission_scope }
        end

        def emit_fiware_issue_deletion
          RedmineGttFiware::Emitter.delete(self)
        end
      end
    end
  end
end
