require 'net/http'

module RedmineGttFiware
  # Synchronous v1 of the issue emission pipeline (#69, step 1): pushes task
  # vocabulary entities (IssueEntity) to every NGSI-LD connection with an
  # emission mapping for the issue's tracker. Failures are logged, never
  # raised - an unreachable broker must never block saving an issue. This
  # class is the seam for a later job-based backend.
  class Emitter
    # URN-safe slug; anything else counts as unset so a stray value cannot
    # produce malformed entity ids.
    INSTANCE_ID_PATTERN = /\A[A-Za-z0-9_-]+\z/

    # What decides, together with the private flag, where an issue goes.
    Scope = Struct.new(:project_id, :tracker_id) do
      def self.of(issue)
        new(issue.project_id, issue.tracker_id)
      end
    end

    # The part of an issue that is still needed once its row is gone.
    DeletedIssue = Struct.new(:id, :tracker_id)

    class << self
      # Wraps NotificationProcessor issue writes: issues created or updated
      # from broker notifications must not be emitted back (echo loop).
      # Restores the previous value so nested suppress blocks cannot
      # re-enable emission for an outer one.
      #
      # INVARIANT: emission fires from after_commit (IssuePatch), so the
      # commit must happen inside the block. That holds because each save in
      # the block commits its own transaction. Wrapping a whole notification
      # batch in one ActiveRecord::Base.transaction would defer the commits
      # (and the emission callbacks) past the ensure below and silently
      # disable this echo-loop protection - do not add such a transaction.
      def suppress
        previous = Thread.current[:gtt_fiware_suppress_emission]
        Thread.current[:gtt_fiware_suppress_emission] = true
        yield
      ensure
        Thread.current[:gtt_fiware_suppress_emission] = previous
      end

      def suppressed?
        Thread.current[:gtt_fiware_suppress_emission] == true
      end

      # The instance identifier baked into every emitted URN. Emission is off
      # until the admin sets it (and it must stay stable once set - changing
      # it re-identifies every emitted entity).
      def instance_id
        value = RedmineGttFiware.settings['fiware_instance_id'].to_s.strip
        value.match?(INSTANCE_ID_PATTERN) ? value : ''
      end

      def upsert(issue)
        each_emission(issue) do |mapping, connection|
          entity = IssueEntity.new(issue, mapping).to_h
          response = request(connection, :post, 'entities', entity)
          # 409: the entity exists - EmissionRefresh updates its attributes
          # and deletes the ones the current representation no longer
          # carries (#146), or recreates it when it still has the type of
          # the retired GTT core vocabulary.
          if response.is_a?(Net::HTTPConflict)
            response = EmissionRefresh.new(connection, entity).call
          end
          log_failure(issue, connection, response) unless response.is_a?(Net::HTTPSuccess)
        end
      end

      # Also for a private issue: it may have been published before.
      def delete(issue)
        each_connection(issue, connections_for(Scope.of(issue))) do |connection|
          delete_entity(issue, connection)
        end
      end

      # Removes the issue from the brokers it must not (or no longer) be
      # published to: all of them when it is private, otherwise those that only
      # applied to its previous project or tracker. A private issue is
      # withdrawn on every update, so a withdrawal that failed is repeated.
      # Can also be called by hand to clean up an issue.
      def withdraw(issue, previous: nil)
        current = connections_for(Scope.of(issue))
        targets = (current + (previous ? connections_for(previous) : [])).uniq
        targets -= current unless issue.is_private?
        each_connection(issue, targets) { |connection| delete_entity(issue, connection) }
      end

      # What has to be withdrawn when a project is deleted. Asked before the
      # deletion, because the project's modules are gone when its issues are
      # destroyed. Empty for a project that does not publish issues.
      def published_issues(project)
        return [] if instance_id.blank? || !project.module_enabled?(:gtt_fiware_emission)

        project.issues.reorder(:id).pluck(:id, :tracker_id).map { |row| DeletedIssue.new(*row) }
      end

      # Withdraws the issues of a deleted project. A broker that cannot be
      # reached is given up after the first attempt, so it does not cost one
      # timeout per issue.
      def withdraw_all(issues)
        by_connection = Hash.new { |hash, connection| hash[connection] = [] }
        issues.group_by(&:tracker_id).each do |tracker_id, group|
          connections_for_tracker(tracker_id).each { |connection| by_connection[connection].concat(group) }
        end
        by_connection.each { |connection, group| withdraw_from(connection, group) }
      end

      private

      def withdraw_from(connection, issues)
        issues.each_with_index do |issue, index|
          delete_entity(issue, connection)
        rescue StandardError => e
          left = issues.drop(index).map(&:id)
          Rails.logger.error "[FIWARE] #{connection.name} failed: #{e.class}: #{e.message}. " \
                             "Not withdrawn, issues #{left.join(', ')}"
          break
        end
      end

      def delete_entity(issue, connection)
        response = request(connection, :delete, "entities/#{IssueEntity.urn(issue)}")
        # 404 = never emitted or already gone; not a failure.
        return if response.is_a?(Net::HTTPSuccess) || response.is_a?(Net::HTTPNotFound)

        log_failure(issue, connection, response)
      end

      # None for a project that no longer exists: ProjectPatch withdraws the
      # issues of a deleted project.
      def mappings_for(scope)
        project = Project.find_by(id: scope.project_id)
        return [] unless project&.module_enabled?(:gtt_fiware_emission)

        mappings_for_tracker(scope.tracker_id)
      end

      def mappings_for_tracker(tracker_id)
        EmissionMapping.where(tracker_id: tracker_id).includes(:broker_connection)
                       .order(:id).select { |mapping| mapping.broker_connection&.ngsi_ld? }
      end

      def connections_for(scope)
        return [] if instance_id.blank? || suppressed?

        mappings_for(scope).map(&:broker_connection)
      end

      def connections_for_tracker(tracker_id)
        return [] if instance_id.blank? || suppressed?

        mappings_for_tracker(tracker_id).map(&:broker_connection)
      end

      # Yields each applicable (mapping, connection) pair, cheapest checks
      # first.
      def each_emission(issue)
        return if instance_id.blank?
        return if suppressed?
        return if issue.is_private?

        mappings = mappings_for(Scope.of(issue)).index_by(&:broker_connection)
        each_connection(issue, mappings.keys) { |connection| yield mappings[connection], connection }
      end

      # Every broker call is isolated, so one failing connection neither
      # raises nor blocks the others.
      def each_connection(issue, connections)
        connections.each do |connection|
          yield connection
        rescue StandardError => e
          Rails.logger.error "[FIWARE] Emission for issue ##{issue.id} to " \
                             "#{connection.name} failed: #{e.class}: #{e.message}"
        end
      end

      # The payload embeds @context (PATCH bodies inherit the entity's), so
      # bodies are declared as JSON-LD. Server-side emission can only use a
      # stored token; a token-less or browser-mode connection emits
      # unauthenticated (fine for open brokers, 401s are logged otherwise).
      def request(connection, method, resource, body = nil)
        BrokerHttp.request(method, "#{connection.api_base}/#{resource}",
                           connection: connection, token: connection.auth_token,
                           body: body, content_type: body ? 'application/ld+json' : nil)
      end

      def log_failure(issue, connection, response)
        Rails.logger.error "[FIWARE] Emission for issue ##{issue.id} to " \
                           "#{connection.name} answered #{response.code}: #{response.body.to_s[0, 200]}"
      end
    end
  end
end
