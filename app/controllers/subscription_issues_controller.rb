require 'json'

# Receives broker notifications and turns their entities into Redmine issues.
#
# Since #64 the broker does pub/sub only: it POSTs the raw NGSIv2/NGSI-LD
# notification (entities under `data`) and this controller runs each entity
# through NotificationProcessor, which applies the template's field mapping and
# the create-vs-update dedup rule. All templating happens plugin-side.
class SubscriptionIssuesController < ApplicationController

  # Redmine's ApplicationController inherits Rails' default forgery protection
  # rather than calling protect_from_forgery itself, so static analysis cannot
  # see it. Declaring it here changes no behaviour and keeps the protection
  # visible (CodeQL rb/csrf-protection-not-enabled).
  protect_from_forgery with: :exception

  # The notification endpoint is a machine callback authenticated solely by the
  # template's webhook secret (see #58), not by a Redmine session or API key.
  #
  # It is routed as a JSON API endpoint (defaults: { format: 'json' }), and
  # Redmine's own verify_authenticity_token exempts api_request? (json/xml)
  # requests, so no CSRF skip is needed here. The global login requirement is
  # still skipped: the request carries no session.
  skip_before_action :check_if_login_required, only: [:create]
  before_action :authenticate_webhook, only: [:create]

  # The header name is protocol shared with the broker: subscriptions embed it
  # (SubscriptionRequest), notifications carry it back here. One definition,
  # or the two sides drift and every new subscription fails authentication.
  WEBHOOK_SECRET_HEADER = RedmineGttFiware::SubscriptionRequest::WEBHOOK_SECRET_HEADER

  # Processes every entity in the notification. Returns 200 with a summary when
  # at least one issue was persisted, 422 when the whole batch failed
  # validation (a permanent error the broker should not retry), and 500 when
  # nothing was persisted and at least one entity raised an unexpected error.
  def create
    entities = notification_entities
    if entities == :invalid_json
      render json: { error: 'Malformed JSON' }, status: :bad_request
      return
    end
    if entities.empty?
      render json: { error: 'No entities in notification' }, status: :unprocessable_entity
      return
    end

    processor = RedmineGttFiware::NotificationProcessor.new(@subscription_template)
    results = entities.map { |entity| process_entity(processor, entity) }
    saved = results.select(&:saved?)
    suppressed = results.count(&:suppressed?)
    federated = results.select(&:federated?).sum(&:federated)
    raised, failed = results.reject { |r| r.saved? || r.suppressed? || r.federated? }.partition(&:error)

    # Federation suppression and watch handling (#70) are deliberate,
    # successful outcomes: a batch of only those must be a 200, or the
    # broker retries.
    if saved.empty? && federated.zero? && raised.any?
      render json: { processed: results.size, error: 'Internal error' }, status: :internal_server_error
    elsif saved.empty? && failed.any?
      render json: {
        processed: results.size,
        suppressed: suppressed,
        errors: failed.flat_map { |r| r.issue.errors.full_messages }.uniq
      }, status: :unprocessable_entity
    else
      render json: {
        processed: results.size,
        created: saved.count(&:created?),
        updated: saved.count { |r| !r.created? },
        suppressed: suppressed,
        federated: federated,
        issues: saved.map { |r| r.issue.as_json(only: [:id, :subject, :fiware_entity]) }
      }, status: :ok
    end
  end

  private

  # One broken entity must not lose the others in the same notification. The
  # details go to the log only.
  def process_entity(processor, entity)
    processor.process(entity)
  rescue StandardError => e
    logger.error "[FIWARE] Processing #{entity['id'].inspect} for subscription template " \
                 "#{@subscription_template.id} failed: #{e.class}: #{e.message}"
    RedmineGttFiware::NotificationProcessor::Result.new(error: e)
  end

  # Parses the broker notification body and returns the entity hashes to
  # process. Reads the raw JSON body directly (not filtered params) so
  # arbitrary entity attribute names survive untouched. Accepts the NGSIv2
  # notification shape `{ "data": [ {entity}, ... ] }`, a bare entity array, or
  # a single entity object; a well-formed body with none of these yields an
  # empty list. Returns the :invalid_json sentinel for a malformed body so
  # #create can answer 400 (bad request) rather than 422 (well-formed but
  # unprocessable).
  #
  # Entities without a usable string id are dropped: both standards require one, and an
  # id-less entity cannot be deduplicated, so a broker redelivery would
  # create a fresh duplicate issue on every attempt.
  def notification_entities
    body = JSON.parse(request.raw_post)

    entities =
      if body.is_a?(Hash) && body['data'].is_a?(Array)
        body['data']
      elsif body.is_a?(Array)
        body
      elsif body.is_a?(Hash) && body['id'].present?
        [body]
      else
        []
      end

    entities.select { |entity| entity.is_a?(Hash) && usable_id?(entity['id']) }
  rescue JSON::ParserError
    :invalid_json
  end

  # PostgreSQL cannot store a NUL character, and no valid id contains one.
  def usable_id?(id)
    id.is_a?(String) && id.present? && !id.include?("\0")
  end

  # Authenticates the notification on the template's webhook secret, then acts
  # as the template's configured member for the rest of the request.
  #
  # A missing template and a wrong/absent secret both return an identical 401
  # so the endpoint never reveals whether a given template id exists. The
  # secret is compared in constant time (SubscriptionTemplate#valid_webhook_secret?).
  def authenticate_webhook
    @subscription_template = SubscriptionTemplate.find_by(id: params[:subscription_template_id])
    provided_secret = request.headers[WEBHOOK_SECRET_HEADER].to_s

    unless @subscription_template && @subscription_template.valid_webhook_secret?(provided_secret)
      render json: { error: 'Unauthorized' }, status: :unauthorized
      return
    end

    # Act as the configured member. The issue is authored by this user and all
    # downstream permission checks (visibility, custom fields) use it. The
    # member or its user may have been removed since the template was created,
    # so guard against a nil user instead of raising a 500.
    # Permission checks alone do not notice a locked user or a project that
    # no longer uses this module.
    member_user = @subscription_template.member&.user
    unless member_user&.active? && @subscription_template.project.module_enabled?(:gtt_fiware)
      render json: { error: 'Not authorized to create issues' }, status: :forbidden
      return
    end
    User.current = member_user

    unless User.current.allowed_to?(:add_issues, @subscription_template.project)
      render json: { error: 'Not authorized to create issues' }, status: :forbidden
      return
    end
  end
end
