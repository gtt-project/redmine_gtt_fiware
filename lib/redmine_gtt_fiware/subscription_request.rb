require 'json'

module RedmineGttFiware
  # Builds the broker subscription request (endpoints + JSON body) for a
  # subscription template. NgsiV2 and NgsiLd subclass this with the standard's
  # payload shape and API path; SubscriptionRequest.build picks the right one.
  #
  # The broker is pub/sub only (#64): the notification block carries only the
  # callback endpoint and the webhook-auth headers (webhook secret +
  # registration URL). All entity-to-issue mapping happens plugin-side in
  # NotificationProcessor, so no field templating is sent to the broker.
  class SubscriptionRequest
    WEBHOOK_SECRET_HEADER = 'X-Gtt-Webhook-Secret'.freeze
    REGISTRATION_URL_HEADER = 'X-Redmine-GTT-Subscription-Template-URL'.freeze

    # base_url: the Redmine base URL (request.base_url) for callback endpoints.
    def self.build(template, base_url:, throttling: 1)
      klass = template.ngsi_ld? ? NgsiLd : NgsiV2
      klass.new(template, base_url: base_url, throttling: throttling)
    end

    def initialize(template, base_url:, throttling: 1)
      @template = template
      @base_url = base_url
      @throttling = throttling
    end

    # POST target that creates a subscription.
    def subscriptions_url
      "#{api_base}/subscriptions"
    end

    # DELETE target that removes the template's current subscription.
    def subscription_url
      "#{api_base}/subscriptions/#{subscription_id_segment}"
    end

    # Broker entities collection (used by the copy-as-curl helper).
    def entities_url
      "#{api_base}/entities"
    end

    # Whether a subscription read from the broker was created for this template.
    # The webhook secret decides. Only when the broker leaves it out of its
    # answer or masks it, the callback URL is compared instead. That URL alone is
    # weaker: two Redmine instances may use the same host name setting. Without
    # that setting the URL follows the request, so the user could choose it, and
    # it proves nothing.
    def created_for_template?(subscription)
      url, secret = remote_endpoint(hash_or_empty(hash_or_empty(subscription)['notification']))
      return @template.valid_webhook_secret?(secret) if secret.to_s.match?(SubscriptionTemplate::WEBHOOK_SECRET_PATTERN)

      Setting.host_name.present? && url == callback_url
    end

    def to_json(*_args)
      JSON.generate(payload)
    end

    # Content type for the subscription POST. NGSI-LD overrides this with
    # application/ld+json because the payload embeds @context.
    def content_type
      'application/json'
    end

    # Tenant headers for broker requests, defined by the connection.
    def tenant_headers
      @template.broker_connection&.tenant_headers || {}
    end

    private

    # Ids are validated when they are stored. One stored before that check
    # existed may still be percent-encoded, as some brokers send it, so it is
    # decoded first. Anything unusual is escaped, dots included, so it cannot
    # leave the collection.
    def subscription_id_segment
      id = SubscriptionTemplate.decode_subscription_id(@template.subscription_id.to_s)
      return id if id.match?(SubscriptionTemplate::SUBSCRIPTION_ID_PATTERN)

      ERB::Util.url_encode(id).gsub('.', '%2E')
    end

    # The connection URL with the standard's version prefix
    # (BrokerConnection#api_base handles preserving explicit versioned paths).
    def api_base
      @template.broker_connection.api_base
    end

    # Subclasses implement this.
    def payload
      raise NotImplementedError
    end

    # The callback URL and the webhook secret in the notification part of a
    # subscription read from the broker. Subclasses implement this.
    def remote_endpoint(_notification)
      raise NotImplementedError
    end

    # The answer of a broker may have any structure.
    def hash_or_empty(value)
      value.is_a?(Hash) ? value : {}
    end

    # Header names are not case sensitive, so a broker may change their case.
    def secret_header?(name)
      name.to_s.casecmp?(WEBHOOK_SECRET_HEADER)
    end

    # Both standards want subscription expiry as an ISO 8601 UTC timestamp
    # ("YYYY-MM-DDThh:mm:ssZ", CIM 009 clause 4.6.3; Orion: "in ISO8601
    # format"). A raw TimeWithZone in the payload would be serialized by
    # JSON.generate as its to_s ("2026-08-05 12:00:00 UTC"), which brokers
    # reject; an offset-local iso8601 deviates from the mandated UTC form.
    def expires_utc
      return nil if @template.expires.blank?

      time = @template.expires
      time.respond_to?(:utc) ? time.utc.iso8601 : time.to_s
    end

    # Plain appends, not URI.join with an absolute path: joining "/fiware/..."
    # discards any path in the base, which breaks sub-URI deployments
    # (Setting.host_name may legitimately be "example.com/redmine", #101).
    def callback_url
      "#{@base_url.to_s.chomp('/')}/fiware/subscription_template/#{@template.id}/notification"
    end

    def registration_url
      "#{@base_url.to_s.chomp('/')}/fiware/subscription_template/#{@template.id}/registration/"
    end
  end
end
