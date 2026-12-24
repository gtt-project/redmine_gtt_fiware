require File.expand_path('../../test_helper', __FILE__)

class SubscriptionTemplatesControllerTest < ActionController::TestCase
  fixtures :projects, :trackers, :projects_trackers, :issue_statuses, :users,
           :email_addresses, :members, :member_roles, :roles, :enumerations,
           :enabled_modules

  # A value that would break out of a single-quoted JavaScript string if
  # rendered unescaped.
  INJECTION = "'};alert('xss');//".freeze
  ESCAPED_INJECTION = "\\'};alert(\\'xss\\');//".freeze

  def setup
    @project = Project.find(1)
    @project.enabled_module_names = @project.enabled_module_names | ['gtt_fiware']
    Role.find(1).add_permission!(:manage_subscription_templates)

    # Browser auth mode: publish/unpublish render the JS flow (the pre-#67
    # behaviour) that these escaping tests exercise. The service value with a
    # quote exercises header escaping; BrokerConnection#fiware_service is
    # normally format-validated (#37), so it is written directly.
    @broker_connection = BrokerConnection.create!(
      name: 'Escaping broker',
      standard: 'NGSIv2',
      url: 'https://broker.example.com',
      auth_mode: 'browser'
    )
    @broker_connection.update_column(:fiware_service, "smart'city")

    @template = SubscriptionTemplate.create!(
      broker_connection_id: @broker_connection.id,
      status: 'active',
      name: 'Escaping test',
      subject: 'Sensor ${id}',
      description: 'A monitored value changed',
      notes: 'Latest reading: ${attrs.temperature.value}',
      # Since #64 the mapped fields (subject/description/notes/geometry/
      # attachments) are rendered plugin-side and never leave Redmine. The
      # entities selector still travels to the broker in the payload, so the
      # payload-escaping tests inject through it.
      entities_string: %([{"idPattern": "#{INJECTION}", "type": "TemperatureSensor"}]),
      project_id: 1,
      tracker_id: 1,
      issue_status_id: 1,
      issue_priority_id: IssuePriority.first.id,
      member_id: 1
    )
    @request.session[:user_id] = 2 # jsmith, manager of project 1
  end

  def test_publish_escapes_the_json_payload
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_not_includes response.body, INJECTION
    assert_includes response.body, ESCAPED_INJECTION
  end

  # The broker payload must carry the per-template webhook secret and must never
  # embed a Redmine API key.
  def test_publish_embeds_the_webhook_secret_and_no_api_key
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_includes response.body, 'X-Gtt-Webhook-Secret'
    assert_includes response.body, @template.reload.webhook_secret
    assert_not_includes response.body, 'X-Redmine-API-Key'
  end

  # The secret is stable across publishes: it must not change while a
  # subscription may be live on the broker (see the #81 follow-up).
  def test_publish_keeps_the_webhook_secret_stable
    original = @template.webhook_secret
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_equal original, @template.reload.webhook_secret
  end

  def test_publish_escapes_the_fiware_service_header
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_not_includes response.body, "'smart'city'"
    assert_includes response.body, "smart\\'city"
  end

  def test_unpublish_escapes_the_fiware_service_header
    @template.update_column(:subscription_id, 'sub-1')
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_not_includes response.body, "'smart'city'"
    assert_includes response.body, "smart\\'city"
  end

  # #35: the browser unpublish flow must only clear the local subscription id
  # when the broker actually removed the subscription. The clear
  # (clearSubscriptionId) must be gated behind a broker-success check, not run
  # unconditionally, and a broker failure must notify the user.
  def test_unpublish_clears_locally_only_on_broker_success
    @template.update_column(:subscription_id, 'sub-1')
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    body = response.body

    # The clear is defined once and gated behind a broker-success check.
    assert_includes body, 'function clearSubscriptionId()'
    assert_includes body, 'if (response.ok || response.status === 404)'
    # It is invoked exactly once (inside the success guard), never
    # unconditionally in the failure or catch branches.
    assert_equal 1, body.scan(/return clearSubscriptionId\(\);/).length
    # Both the HTTP-failure branch and the network-error catch warn the user
    # that the subscription is still active (the rendered en warning text).
    assert_equal 2, body.scan(/could not be removed from the/).length
  end

  def test_copy_escapes_the_json_payload
    get :copy, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_not_includes response.body, INJECTION
    assert_includes response.body, ESCAPED_INJECTION
  end

  # The command is pasted into a shell, so every argument with data goes
  # through shellQuote.
  def test_copy_quotes_every_argument_for_the_shell
    get :copy, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_includes response.body, %q{"--data-binary " + shellQuote(prettifiedJson)}
    assert_no_match(/(-H|POST|--data-binary) '/, response.body)
  end

  # For a stored connection there is no browser token box: the copied curl
  # command carries a <token> placeholder in the connection's token header,
  # and the decrypted token itself never reaches the browser.
  def test_copy_with_stored_connection_uses_a_placeholder_not_the_token
    stored_connection = BrokerConnection.create!(
      name: 'Stored copy broker',
      standard: 'NGSIv2',
      url: 'https://broker.example.com',
      auth_mode: 'stored',
      auth_token: 'server-secret-token',
      token_header: 'X-Api-Key'
    )
    @template.update_column(:broker_connection_id, stored_connection.id)

    get :copy, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_includes response.body, 'X-Api-Key'
    assert_includes response.body, '<token>'
    assert_not_includes response.body, 'server-secret-token'
    # The null-guard: the script must not assume the token box exists.
    assert_includes response.body, "tokenBox ? tokenBox.value : ''"
  end

  # Publishing an NGSI-LD template builds the LD subscription (#63): the broker
  # URL uses the /ngsi-ld/v1/ prefix and the payload carries the LD shape
  # (@context, notification.endpoint.receiverInfo, notificationTrigger).
  def test_publish_builds_an_ngsi_ld_subscription
    ld_connection = BrokerConnection.create!(
      name: 'LD broker',
      standard: 'NGSI-LD',
      url: 'https://broker.example.com',
      auth_mode: 'browser'
    )
    ld_template = SubscriptionTemplate.create!(
      broker_connection_id: ld_connection.id,
      status: 'active',
      name: 'LD alerts',
      subject: 'Sensor ${id}',
      description: 'A monitored value changed',
      context: 'https://uri.etsi.org/ngsi-ld/v1/ngsi-ld-core-context.jsonld',
      entities_string: '[{"idPattern": ".*", "type": "TemperatureSensor"}]',
      project_id: 1,
      tracker_id: 1,
      issue_status_id: 1,
      issue_priority_id: IssuePriority.first.id,
      member_id: 1
    )
    post :publish, params: { project_id: @project.id, id: ld_template.id }, xhr: true, format: :js
    assert_response :success
    assert_includes response.body, 'https://broker.example.com/ngsi-ld/v1/subscriptions'
    assert_includes response.body, 'receiverInfo'
    assert_includes response.body, 'notificationTrigger'
    assert_includes response.body, '@context'
    # The webhook secret rides in receiverInfo, and no NGSIv2 httpCustom shape.
    assert_includes response.body, ld_template.reload.webhook_secret
    assert_not_includes response.body, 'httpCustom'
    # LD subscriptions embed @context, so they are declared as JSON-LD.
    assert_includes response.body, 'application/ld+json'
  end

  # A stored-auth connection publishes server-side (#67): the encrypted token
  # is used as a Bearer header on the server and never reaches the browser.
  def test_publish_with_stored_auth_runs_server_side_and_hides_the_token
    stored_connection = BrokerConnection.create!(
      name: 'Stored broker',
      standard: 'NGSIv2',
      url: 'https://broker.example.com',
      auth_mode: 'stored',
      auth_token: 'server-secret-token'
    )
    @template.update_column(:broker_connection_id, stored_connection.id)

    captured_request = nil
    response_stub = Net::HTTPCreated.new('1.1', '201', 'Created')
    response_stub['Location'] = '/v2/subscriptions/sub-777'
    Net::HTTP.any_instance.stubs(:request).with { |req| captured_request = req }.returns(response_stub)

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success

    assert_not_nil captured_request, 'the broker call must run server-side'
    assert_equal 'Bearer server-secret-token', captured_request['Authorization']
    # The token must never be rendered into the response for the browser.
    assert_not_includes response.body, 'server-secret-token'
    assert_equal 'sub-777', @template.reload.subscription_id
  end

  # --- server-side publish/unpublish failure matrix -------------------------
  # The sync action has one of these for every failure shape; publish and
  # unpublish get the same treatment. In every case the local subscription_id
  # must not change and the response must carry the error message header.

  def stored_template
    connection = BrokerConnection.create!(
      name: "Failure broker #{SecureRandom.hex(2)}", standard: 'NGSIv2',
      url: 'https://broker.example.com', auth_mode: 'stored', auth_token: 'tok'
    )
    @template.update_column(:broker_connection_id, connection.id)
    @template
  end

  # What a broker answers for a subscription that the given template published.
  def remote_subscription(template = @template, attributes = {})
    base_url = "#{Setting.protocol}://#{Setting.host_name}"
    payload = JSON.parse(RedmineGttFiware::SubscriptionRequest.build(template, base_url: base_url).to_json)
    payload.merge('id' => template.subscription_id, 'status' => 'active').merge(attributes)
  end

  # Answers GET with the subscription and DELETE with the given response, and
  # returns the list of the requests that were sent.
  def stub_unpublish(delete_response, subscription: remote_subscription)
    sent = []
    http = Net::HTTP.any_instance
    record = ->(req) { sent << req unless sent.include?(req) }
    http.stubs(:request).with { |req| req.is_a?(Net::HTTP::Get) && record.(req).then { true } }
        .returns(broker_json_response(subscription))
    http.stubs(:request).with { |req| req.is_a?(Net::HTTP::Delete) && record.(req).then { true } }
        .returns(delete_response)
    sent
  end

  def error_message_header
    response.headers['X-Redmine-Message']
  end

  def test_publish_reports_a_broker_error_and_stores_no_id
    stored_template
    error = Net::HTTPBadRequest.new('1.1', '400', 'Bad Request')
    error.stubs(:body).returns('{"error":"BadRequest"}')
    Net::HTTP.any_instance.stubs(:request).returns(error)

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal I18n.t(:general_action_error), error_message_header
    assert_nil @template.reload.subscription_id
  end

  def test_publish_reports_a_missing_location_header_and_stores_no_id
    stored_template
    created = Net::HTTPCreated.new('1.1', '201', 'Created')
    Net::HTTP.any_instance.stubs(:request).returns(created)

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal I18n.t(:general_action_error), error_message_header
    assert_nil @template.reload.subscription_id
  end

  def test_publish_reports_a_network_failure_and_stores_no_id
    stored_template
    Net::HTTP.any_instance.stubs(:request).raises(Errno::ECONNREFUSED)

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal I18n.t(:general_action_error), error_message_header
    assert_nil @template.reload.subscription_id
  end

  def test_unpublish_server_side_clears_the_id_on_204
    stored_template.update_column(:subscription_id, 'sub-gone')
    sent = stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'))

    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal %w[GET DELETE], sent.map(&:method)
    assert_equal I18n.t(:subscription_unpublished), error_message_header
    assert_nil @template.reload.subscription_id
  end

  def test_unpublish_keeps_the_id_when_the_broker_errors
    stored_template.update_column(:subscription_id, 'sub-stays')
    error = Net::HTTPInternalServerError.new('1.1', '500', 'Internal Server Error')
    error.stubs(:body).returns('boom')
    stub_unpublish(error)

    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal I18n.t(:general_action_error), error_message_header
    assert_equal 'sub-stays', @template.reload.subscription_id
  end

  def test_a_redirect_is_not_a_successful_publish_or_unpublish
    stored_template
    Net::HTTP.any_instance.stubs(:request).returns(Net::HTTPMovedPermanently.new('1.1', '301', 'Moved'))

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:general_action_error), error_message_header

    @template.update_column(:subscription_id, 'sub-stays')
    stub_unpublish(Net::HTTPMovedPermanently.new('1.1', '301', 'Moved'))
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:general_action_error), error_message_header
    assert_equal 'sub-stays', @template.reload.subscription_id
  end

  def test_unpublish_clears_the_id_on_any_success_and_when_already_gone
    stored_template
    [Net::HTTPOK.new('1.1', '200', 'OK'), Net::HTTPNotFound.new('1.1', '404', 'Not Found')].each do |answer|
      @template.update_column(:subscription_id, 'sub-gone')
      stub_unpublish(answer)
      post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_equal I18n.t(:subscription_unpublished), error_message_header
      assert_nil @template.reload.subscription_id
    end
  end

  # The id can be entered by hand. The stored token must not remove a
  # subscription of somebody else.
  def test_unpublish_with_the_stored_token_leaves_foreign_subscriptions_alone
    stored_template.update_column(:subscription_id, 'sub-foreign')
    foreign = remote_subscription
    foreign['notification']['httpCustom'] = {
      'url' => 'https://other.example.com/notify',
      'headers' => { 'X-Gtt-Webhook-Secret' => 'a' * 64 }
    }
    same_url = remote_subscription
    same_url['notification']['httpCustom']['headers']['X-Gtt-Webhook-Secret'] = 'b' * 64
    [foreign, same_url, {}, [], nil, { 'notification' => 'x' }, { 'notification' => { 'http' => { 'url' => 'https://x.test' } } }].each do |answer|
      sent = stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'), subscription: answer)
      post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_equal I18n.t(:subscription_not_created_here), error_message_header
      assert_equal ['GET'], sent.map(&:method)
      assert_equal 'sub-foreign', @template.reload.subscription_id
    end
  end

  # After a change of the host name the secret still proves the origin.
  def test_unpublish_accepts_the_secret_or_the_callback_url
    stored_template
    renamed = remote_subscription
    renamed['notification']['httpCustom']['url'] = 'https://old-name.example.com/notification'
    renamed['notification']['httpCustom']['headers'].transform_keys!(&:downcase)
    masked = remote_subscription
    masked['notification']['httpCustom'].delete('headers')
    starred = remote_subscription
    starred['notification']['httpCustom']['headers']['X-Gtt-Webhook-Secret'] = '*****'
    [renamed, masked, starred].each do |answer|
      @template.update_column(:subscription_id, 'sub-own')
      stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'), subscription: answer)
      post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_equal I18n.t(:subscription_unpublished), error_message_header
      assert_nil @template.reload.subscription_id
    end
  end

  # Without a configured host name the callback URL follows the request, so the
  # user could choose it. Only the secret counts then.
  def test_unpublish_does_not_compare_the_url_without_a_host_name
    stored_template.update_column(:subscription_id, 'sub-foreign')
    own = remote_subscription
    foreign = remote_subscription
    foreign['notification']['httpCustom'].delete('headers')
    foreign['notification']['httpCustom']['url'] =
      "http://other.example.com/fiware/subscription_template/#{@template.id}/notification"
    @request.host = 'other.example.com'

    with_settings host_name: ' ' do
      sent = stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'), subscription: foreign)
      post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_equal I18n.t(:subscription_not_created_here), error_message_header
      assert_equal ['GET'], sent.map(&:method)
      assert_equal 'sub-foreign', @template.reload.subscription_id

      stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'), subscription: own)
      post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_equal I18n.t(:subscription_unpublished), error_message_header
      assert_nil @template.reload.subscription_id
    end
  end

  def test_unpublish_of_a_missing_subscription_sends_no_delete
    stored_template.update_column(:subscription_id, 'sub-gone')
    sent = []
    Net::HTTP.any_instance.stubs(:request).with { |req| sent |= [req] }
             .returns(Net::HTTPNotFound.new('1.1', '404', 'Not Found'))
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:subscription_unpublished), error_message_header
    assert_equal ['GET'], sent.map(&:method)
    assert_nil @template.reload.subscription_id
  end

  def test_unpublish_reports_a_token_that_may_not_read
    stored_template.update_column(:subscription_id, 'sub-stays')
    sent = []
    Net::HTTP.any_instance.stubs(:request).with { |req| sent |= [req] }
             .returns(Net::HTTPForbidden.new('1.1', '403', 'Forbidden'))
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:subscription_sync_error), error_message_header
    assert_equal ['GET'], sent.map(&:method)
    assert_equal 'sub-stays', @template.reload.subscription_id
  end

  # In this mode the token belongs to the user, so the broker decides.
  def test_unpublish_with_the_token_of_the_user_does_not_ask_first
    stored_template.update_column(:subscription_id, 'sub-1')
    @template.broker_connection.update!(auth_mode: 'proxied')
    sent = stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'))
    @request.headers['HTTP_FIWARE_BROKER_AUTH_TOKEN'] = 'user-token'
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal ['DELETE'], sent.map(&:method)
    assert_nil @template.reload.subscription_id
  end

  def test_unpublish_without_a_subscription_does_not_call_the_broker
    stored_template
    Net::HTTP.any_instance.expects(:request).never
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:subscription_sync_no_subscription), error_message_header
  end

  # A template can become invalid after it was saved. Its subscription must
  # still be removable, but no new one may be created.
  def test_an_invalid_template_can_be_unpublished_but_not_published
    stored_template.update_columns(subscription_id: 'sub-gone', description: '')
    stub_unpublish(Net::HTTPNoContent.new('1.1', '204', 'No Content'))
    post :unpublish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_equal I18n.t(:subscription_unpublished), error_message_header
    assert_nil @template.reload.subscription_id

    Net::HTTP.any_instance.expects(:request).never
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_includes error_message_header, 'Description'
    assert_nil @template.reload.subscription_id
  end

  def test_an_invalid_template_is_not_published_from_the_browser
    @template.update_columns(description: "")
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_match(/\AshowNotification\(".*Description.*"\);\z/, response.body)
    assert_not_includes response.body, 'fetch('
  end

  def test_an_empty_id_clears_the_subscription_of_an_invalid_template
    @template.update_columns(subscription_id: 'sub-gone', description: '')
    patch :update_subscription_id, params: { project_id: @project.id, id: @template.id, subscription_id: '' },
                                   xhr: true, format: :js
    assert_response :success
    assert_nil @template.reload.subscription_id
  end

  # Proxied mode relays a browser-supplied token; without the header token
  # the broker is never called.
  def test_proxied_publish_without_a_header_token_is_an_error
    connection = BrokerConnection.create!(
      name: 'Proxied broker', standard: 'NGSIv2',
      url: 'https://broker.example.com', auth_mode: 'proxied'
    )
    @template.update_column(:broker_connection_id, connection.id)
    Net::HTTP.any_instance.expects(:request).never

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success
    assert_equal I18n.t(:subscription_unauthorized_error), error_message_header
    assert_nil @template.reload.subscription_id
  end

  # A connection with a custom token header (#99) sends the raw token in that
  # header instead of Authorization: Bearer (API-key brokers like GeonicDB).
  def test_publish_uses_the_connection_token_header
    api_key_connection = BrokerConnection.create!(
      name: 'API key broker',
      standard: 'NGSI-LD',
      url: 'https://broker.example.com',
      auth_mode: 'stored',
      auth_token: 'the-api-key',
      token_header: 'X-Api-Key',
      context: 'https://example.com/context.jsonld'
    )
    @template.update_column(:broker_connection_id, api_key_connection.id)

    captured_request = nil
    response_stub = Net::HTTPCreated.new('1.1', '201', 'Created')
    response_stub['Location'] = '/ngsi-ld/v1/subscriptions/sub-key-1'
    Net::HTTP.any_instance.stubs(:request).with { |req| captured_request = req }.returns(response_stub)

    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :success

    assert_not_nil captured_request
    assert_equal 'the-api-key', captured_request['X-Api-Key']
    assert_nil captured_request['Authorization']
  end

  # --- form redesign (#66) ---------------------------------------------------

  # The new-template form renders the happy path plus three collapsed sections
  # and prefills defaults so the template is publishable without opening them.
  # Categories are project-local in core; the select must not offer (or leak
  # the names of) other projects' categories.
  def test_new_offers_only_the_projects_issue_categories
    foreign = IssueCategory.where.not(project_id: @project.id).first
    get :new, params: { project_id: @project.id }
    assert_response :success
    assert_select 'select[name=?]', 'subscription_template[issue_category_id]' do
      assert_select 'option', text: foreign.name, count: 0
    end
  end

  def test_new_renders_progressive_disclosure_form_with_defaults
    get :new, params: { project_id: @project.id }
    assert_response :success
    assert_select 'fieldset#gtt-fiware-section-filters.collapsible.collapsed'
    assert_select 'fieldset#gtt-fiware-section-issue_details.collapsible.collapsed'
    assert_select 'fieldset#gtt-fiware-section-subscription_options.collapsible.collapsed'
    assert_select 'select#gtt-fiware-connection-select option[data-standard=?]', 'NGSIv2'
    assert_select 'input[name=?][value=?]', 'subscription_template[subject]', '${type} ${id}'
    assert_select 'textarea[name=?]', 'subscription_template[description]', text: /changed/
    assert_select 'input[name=?]', 'publish_after_create'
    # The status select must carry this id or the LD oneshot toggle in
    # _form_script silently no-ops (id/required belong in html_options).
    assert_select 'select#gtt-fiware-status-select'
    # One blank starter row each, plus one row inside each picker's inert
    # <template> prototype -- the add link clones the prototype, so adding
    # must keep working after every visible row has been removed.
    assert_select 'span.gtt-fiware-entity-row', 2
    assert_select 'span.gtt-fiware-attachment-row', 2
    assert_select 'template#gtt-fiware-entity-prototype span.gtt-fiware-entity-row', 1
    assert_select 'template#gtt-fiware-attachment-prototype span.gtt-fiware-attachment-row', 1
    # Redmine 6 icons are SVG sprites; a bare icon-del anchor renders 0x0.
    assert_select 'a.js-entity-remove svg'
    assert_select 'a.js-attachment-remove svg'
  end

  # --- tracker-driven issue details (#103) --------------------------------

  # The form carries the hooks the JS drives: the per-tracker disabled-fields
  # map, the statuses endpoint, and the hideable core-field wrappers.
  def test_new_form_carries_tracker_driven_issue_details_hooks
    tracker = Tracker.find(1)
    tracker.core_fields = Tracker::CORE_FIELDS - ['category_id']
    tracker.save!

    get :new, params: { project_id: @project.id }
    assert_response :success
    assert_select 'select#subscription_template_tracker_id[data-disabled-fields*=?]', 'category_id'
    assert_select 'select#subscription_template_issue_status_id[data-statuses-url=?]',
                  "/projects/#{@project.identifier}/subscription_templates/allowed_statuses"
    %w[priority_id category_id fixed_version_id].each do |field|
      assert_select "p.js-issue-core-field[data-field=?]", field
    end
  end

  # Custom field templates (#103, phase 2): every tracker's fields render in
  # their own group; only the selected tracker's group is enabled.
  def test_form_renders_custom_field_groups_per_tracker
    mine = IssueCustomField.create!(name: 'Reading', field_format: 'string',
                                    is_for_all: true, trackers: [Tracker.find(1)])
    other = IssueCustomField.create!(name: 'Other', field_format: 'string',
                                     is_for_all: true, trackers: [Tracker.find(2)])
    @template.reload.update!(issue_custom_field_values: { mine.id.to_s => '${severity}' })

    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select 'fieldset.js-tracker-custom-fields[data-tracker-id="1"]:not([disabled])' do
      assert_select "input[name=?][value=?]", "subscription_template[issue_custom_field_values][#{mine.id}]", '${severity}'
    end
    assert_select 'fieldset.js-tracker-custom-fields[data-tracker-id="2"][disabled]' do
      assert_select "input[name=?]", "subscription_template[issue_custom_field_values][#{other.id}]"
    end
  end

  def test_create_stores_custom_field_values
    field = IssueCustomField.create!(name: 'Reading', field_format: 'string',
                                     is_for_all: true, trackers: [Tracker.find(1)])
    post :create, params: create_params(issue_custom_field_values: { field.id.to_s => '${temperature}' })
    template = SubscriptionTemplate.order(id: :desc).first
    assert_equal({ field.id.to_s => '${temperature}' }, template.issue_custom_field_values)
  end

  def test_allowed_statuses_returns_the_workflow_statuses_for_the_pair
    WorkflowTransition.create!(tracker_id: 1, role_id: 1, old_status_id: 0, new_status_id: 2)

    get :allowed_statuses, params: { project_id: @project.id, tracker_id: 1, member_id: 1 }
    assert_response :success
    ids = JSON.parse(response.body).map { |s| s['id'] }
    # The new-issue transition target plus the tracker's default status.
    assert_equal [Tracker.find(1).default_status_id, 2].sort, ids.sort
  end

  def test_allowed_statuses_falls_back_to_all_statuses_for_an_unknown_pair
    get :allowed_statuses, params: { project_id: @project.id, tracker_id: '', member_id: '' }
    assert_response :success
    assert_equal IssueStatus.count, JSON.parse(response.body).size
  end

  def test_allowed_statuses_requires_login
    @request.session[:user_id] = nil
    get :allowed_statuses, params: { project_id: @project.id, tracker_id: 1, member_id: 1 }
    assert_response :redirect
  end

  # The initially rendered status select is already reduced, and a stored
  # status the workflow would no longer offer stays in the list instead of
  # being silently dropped.
  def test_edit_reduces_the_status_select_and_keeps_the_stored_status
    WorkflowTransition.create!(tracker_id: 1, role_id: 1, old_status_id: 0, new_status_id: 2)
    @template.update_columns(issue_status_id: 5)

    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    values = css_select('select#subscription_template_issue_status_id option').map { |o| o['value'].to_i }
    assert_equal [Tracker.find(1).default_status_id, 2, 5].sort, values.sort
  end

  # Boundary crossing notes (#87): the checkbox renders in the filters
  # section and is disabled while the project has no boundary to cross.
  def test_form_renders_the_geofence_checkbox_disabled_without_a_boundary
    get :new, params: { project_id: @project.id }
    assert_response :success
    assert_select 'input[name=?][disabled]', 'subscription_template[geofence_notes]'
  end

  # --- guided creation (#102) ----------------------------------------------

  # The wizard is a presentation layer over the single form: the new page
  # carries the nav, the step tagging and the escape hatch; without JS the
  # classic form renders unchanged (the nav starts hidden).
  def test_new_carries_the_wizard_contract
    get :new, params: { project_id: @project.id }
    assert_response :success
    assert_select 'form[data-wizard]'
    assert_select '#gtt-fiware-wizard ol.gtt-fiware-wizard-steps li', 4
    assert_select '#gtt-fiware-wizard-buttons #gtt-fiware-wizard-back'
    assert_select '#gtt-fiware-wizard-buttons #gtt-fiware-wizard-next'
    assert_select 'a#gtt-fiware-wizard-all'
    assert_select 'fieldset#gtt-fiware-section-filters[data-wizard-step="2"]'
    assert_select 'fieldset#gtt-fiware-section-issue_details[data-wizard-step="3"]'
    assert_select 'fieldset#gtt-fiware-section-subscription_options[data-wizard-step="4"]'
    assert_select 'p[data-wizard-step="4"] input[type=submit]'
    # New templates default the issue geometry to the entity location (#102).
    assert_select 'input[name="gtt_fiware_geometry_mode"][value="location"][checked]'
  end

  def test_edit_stays_on_the_classic_form
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select 'form[data-wizard]', 0
    assert_select '#gtt-fiware-wizard', 0
  end

  # A removed member must not be replaced by whoever is first in the list.
  def test_edit_offers_a_blank_member_when_the_user_is_locked
    @template.member.user.update_columns(status: User::STATUS_LOCKED)
    @request.session[:user_id] = 1
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select '#subscription_template_member_id option[value=""]', 1
    assert_select '#subscription_template_member_id option[selected]', 0
  end

  def test_edit_offers_a_blank_priority_when_the_priority_was_deleted
    @template.update_columns(issue_priority_id: nil)
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select '#subscription_template_issue_priority_id option[value=""]', 1
  end

  def test_edit_offers_a_blank_member_when_the_member_was_removed
    @template.update_columns(member_id: nil)
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select '#subscription_template_member_id option[value=""]', 1
    assert_select '#subscription_template_member_id option[selected]', 0

    @template.update_columns(member_id: 1)
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_select '#subscription_template_member_id option[value=""]', 0
  end

  # Sections with stored values are expanded on edit so nothing is hidden.
  def test_edit_expands_sections_that_contain_values
    @template.update_column(:expression_query, 'temperature>30')
    get :edit, params: { project_id: @project.id, id: @template.id }
    assert_response :success
    assert_select 'fieldset#gtt-fiware-section-filters.collapsible:not(.collapsed)'
    assert_select 'fieldset#gtt-fiware-section-issue_details.collapsible:not(.collapsed)'
    assert_select 'fieldset#gtt-fiware-section-subscription_options.collapsible.collapsed'
  end

  def create_params(overrides = {})
    {
      project_id: @project.id,
      subscription_template: {
        broker_connection_id: @broker_connection.id,
        status: 'active',
        name: 'Created via form',
        subject: '${type} ${id}',
        description: 'Entity ${id} changed.',
        entities_string: '[{"idPattern": ".*", "type": "TemperatureSensor"}]',
        tracker_id: 1,
        issue_status_id: 1,
        issue_priority_id: IssuePriority.first.id,
        member_id: 1
      }.merge(overrides)
    }
  end

  def test_create_saves_a_template
    assert_difference 'SubscriptionTemplate.count', 1 do
      post :create, params: create_params
    end
    assert_redirected_to settings_project_path(@project, tab: 'subscription_templates')
    assert_equal 'Created via form', SubscriptionTemplate.order(id: :desc).first.name
  end

  # Create-and-publish (#66): with a stored-auth connection the subscription is
  # published server-side right after the create.
  def test_create_and_publish_publishes_with_a_stored_connection
    stored_connection = BrokerConnection.create!(
      name: 'Stored create broker', standard: 'NGSIv2', url: 'https://broker.example.com',
      auth_mode: 'stored', auth_token: 'create-secret'
    )
    response_stub = Net::HTTPCreated.new('1.1', '201', 'Created')
    response_stub['Location'] = '/v2/subscriptions/sub-created-1'
    Net::HTTP.any_instance.stubs(:request).returns(response_stub)

    assert_difference 'SubscriptionTemplate.count', 1 do
      post :create, params: create_params(broker_connection_id: stored_connection.id).merge(publish_after_create: '1')
    end
    template = SubscriptionTemplate.order(id: :desc).first
    assert_equal 'sub-created-1', template.subscription_id
    assert_equal I18n.t(:subscription_published), flash[:notice]
  end

  # The form hides the button for browser-mode connections; a direct POST with
  # the flag must not attempt a broker call.
  def test_create_and_publish_refuses_a_browser_mode_connection
    assert_difference 'SubscriptionTemplate.count', 1 do
      post :create, params: create_params.merge(publish_after_create: '1')
    end
    template = SubscriptionTemplate.order(id: :desc).first
    assert_nil template.subscription_id
    assert_equal I18n.t(:subscription_unauthorized_error), flash[:error]
  end

  # The broker calls back on the configured canonical host (#101): the
  # publishing admin's request host (localhost, an internal proxy name) is
  # frequently not broker-reachable, so Setting.host_name + Setting.protocol
  # win, exactly like core's notification email links.
  def test_publish_builds_callback_urls_from_the_configured_host_name
    with_settings host_name: 'redmine.public.example', protocol: 'https' do
      post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_response :success
      assert_includes response.body,
                      "https://redmine.public.example/fiware/subscription_template/#{@template.id}/notification"
      assert_not_includes response.body, 'test.host'
    end
  end

  # An unconfigured host name keeps the previous request-based behaviour.
  def test_publish_falls_back_to_the_request_host_without_a_host_name
    with_settings host_name: '' do
      post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
      assert_response :success
      assert_includes response.body,
                      "http://test.host/fiware/subscription_template/#{@template.id}/notification"
    end
  end

  # Browser-mode publish/unpublish report the broker-assigned id back through
  # this action; an empty value (unpublish) must store nil, not '', so a
  # cleared subscription looks the same regardless of which mode cleared it.
  def test_update_subscription_id_sets_and_clears
    patch :update_subscription_id, params: { project_id: @project.id, id: @template.id, subscription_id: 'sub-42' }, xhr: true
    assert_response :success
    assert_equal 'sub-42', @template.reload.subscription_id

    patch :update_subscription_id, params: { project_id: @project.id, id: @template.id, subscription_id: '' }, xhr: true
    assert_response :success
    assert_nil @template.reload.subscription_id
  end

  # --- transport modes and throttling (#95) ----------------------------------

  # 'proxied': the token is typed in the browser and sent as a header, but the
  # server makes the broker call (previously the global connect_via_proxy).
  def test_publish_proxied_relays_the_browser_token_server_side
    proxied = BrokerConnection.create!(
      name: 'Proxied broker', standard: 'NGSIv2', url: 'https://broker.example.com',
      auth_mode: 'proxied'
    )
    @template.update_column(:broker_connection_id, proxied.id)

    captured = nil
    created = Net::HTTPCreated.new('1.1', '201', 'Created')
    created['Location'] = '/v2/subscriptions/sub-proxied'
    Net::HTTP.any_instance.stubs(:request).with { |req| captured = req }.returns(created)

    @request.headers['FIWARE-Broker-Auth-Token'] = 'typed-in-the-browser'
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true

    assert_response :success
    assert_not_nil captured, 'proxied mode must call the broker from the server'
    assert_equal 'Bearer typed-in-the-browser', captured['Authorization']
    assert_equal 'sub-proxied', @template.reload.subscription_id
  end

  # 'browser' keeps the client-side flow: the server renders JS, no server-side
  # broker call.
  def test_publish_browser_mode_renders_the_js_flow
    Net::HTTP.any_instance.stubs(:request).raises('the server must not call the broker in browser mode')
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_includes response.body, 'fetch('
  end

  # Throttling comes from the template, else the connection, else the default.
  def test_publish_payload_uses_the_effective_throttling
    @broker_connection.update_column(:throttling, 42)
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_includes response.body, '\"throttling\":42'

    @template.update_column(:throttling, 7)
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_includes response.body, '\"throttling\":7'
  end

  # --- live preview (#68) ----------------------------------------------------

  def preview_params(overrides = {})
    {
      project_id: @project.id,
      broker_connection_id: @broker_connection.id,
      entity_type: 'TemperatureSensor',
      subject: 'Sensor ${id}',
      description: 'Temperature is ${attrs.temperature.value}',
      notes: ''
    }.merge(overrides)
  end

  def stub_entities_response(payload)
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.stubs(:body).returns(payload.to_json)
    Net::HTTP.any_instance.stubs(:request).returns(response)
  end

  # The preview renders through the same pipeline notifications use, so it
  # shows exactly what a notification would produce.
  def test_preview_renders_templates_against_a_sample_entity
    stub_entities_response([
      { 'id' => 'urn:ngsi-ld:TemperatureSensor:001', 'type' => 'TemperatureSensor',
        'temperature' => { 'type' => 'Number', 'value' => 30 },
        'location' => { 'type' => 'geo:json', 'value' => { 'type' => 'Point', 'coordinates' => [135, 35] } } }
    ])
    post :preview, params: preview_params
    assert_response :success
    json = JSON.parse(response.body)
    assert_equal 'Sensor urn:ngsi-ld:TemperatureSensor:001', json['subject']
    assert_equal 'Temperature is 30', json['description']
    assert_nil json['notes']
    assert_equal 'urn:ngsi-ld:TemperatureSensor:001', json['entity_id']
    assert json['has_geometry']
  end

  # Without the context an NGSI-LD broker does not recognize a short type.
  def test_preview_sends_the_context_the_subscription_would_use
    connection = BrokerConnection.create!(
      name: 'LD', standard: 'NGSI-LD', url: 'https://ld.example.com',
      auth_mode: 'browser', context: 'https://example.com/connection.jsonld'
    )
    {
      {} => 'https://example.com/connection.jsonld',
      { context: 'https://example.com/own.jsonld' } => 'https://example.com/own.jsonld',
      { federation_watch: true } => RedmineGttFiware::EmissionVocabulary::TASK_CONTEXT,
      { context: "https://example.com/a>\r\nX-Evil: 1" } => nil,
      { context: '{"a": "b"}' } => nil
    }.each do |overrides, expected|
      links = []
      answer = Net::HTTPOK.new('1.1', '200', 'OK')
      answer.stubs(:body).returns('[{"id": "urn:x:1", "type": "X"}]')
      Net::HTTP.any_instance.stubs(:request).with { |request| links << request['Link']; true }.returns(answer)

      post :preview, params: preview_params({ broker_connection_id: connection.id }.merge(overrides))
      assert_response :success
      expected ? assert_includes(links.last, "<#{expected}>;") : assert_nil(links.last)
    end
  end

  def test_preview_reports_when_no_entity_matches
    stub_entities_response([])
    post :preview, params: preview_params
    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'TemperatureSensor'
  end

  def test_preview_reports_broker_errors
    Net::HTTP.any_instance.stubs(:request).returns(Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized'))
    post :preview, params: preview_params
    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], '401'
  end

  # A broker answering 200 with a body that is not JSON is an error, not a
  # 500 from the parse.
  def test_preview_reports_an_unparsable_broker_body
    response_stub = Net::HTTPOK.new('1.1', '200', 'OK')
    response_stub.stubs(:body).returns('<html>gateway error page</html>')
    Net::HTTP.any_instance.stubs(:request).returns(response_stub)

    post :preview, params: preview_params
    assert_response :unprocessable_entity
    assert JSON.parse(response.body)['error'].present?
  end

  # authorize guards every action here; preview matters most because it
  # makes outbound broker calls with stored tokens.
  def test_actions_are_denied_without_the_permission
    Role.find(1).remove_permission!(:manage_subscription_templates)

    post :preview, params: preview_params
    assert_response :forbidden

    Net::HTTP.any_instance.expects(:request).never
    post :publish, params: { project_id: @project.id, id: @template.id }, xhr: true
    assert_response :forbidden
  end

  def test_preview_requires_a_connection_and_an_entity_type
    post :preview, params: preview_params(broker_connection_id: 987_654)
    assert_response :unprocessable_entity

    post :preview, params: preview_params(entity_type: '')
    assert_response :unprocessable_entity
  end

  def test_preview_uses_the_stored_token
    stored_connection = BrokerConnection.create!(
      name: 'Preview broker', standard: 'NGSIv2', url: 'https://broker.example.com',
      auth_mode: 'stored', auth_token: 'preview-secret'
    )
    captured_request = nil
    broker_response = Net::HTTPOK.new('1.1', '200', 'OK')
    broker_response.stubs(:body).returns([{ 'id' => 'x', 'type' => 'T' }].to_json)
    Net::HTTP.any_instance.stubs(:request).with { |req| captured_request = req }.returns(broker_response)

    post :preview, params: preview_params(broker_connection_id: stored_connection.id)
    assert_response :success
    assert_equal 'Bearer preview-secret', captured_request['Authorization']
    # The controller response (not the stubbed broker body) must not leak the token.
    assert_not_includes @response.body, 'preview-secret'
  end

  # --- sync (#13) -----------------------------------------------------------

  def stub_broker_get(response)
    Net::HTTP.any_instance.stubs(:request).returns(response)
  end

  def broker_json_response(body)
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.stubs(:body).returns(body.to_json)
    response
  end

  # The subscription is gone on the broker (e.g. a oneshot fired): sync clears
  # the stored subscription id so the template shows as unpublished again.
  def test_sync_clears_the_subscription_id_when_the_broker_returns_404
    @template.update_column(:subscription_id, 'sub-1')
    stub_broker_get(Net::HTTPNotFound.new('1.1', '404', 'Not Found'))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_nil @template.reload.subscription_id
  end

  def test_sync_updates_the_local_status_from_the_broker
    @template.update_columns(subscription_id: 'sub-1', status: 'active')
    stub_broker_get(broker_json_response('status' => 'inactive'))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_equal 'inactive', @template.reload.status
  end

  # NGSIv2 'failed' means the last notification failed but the subscription is
  # still active; 'expired' means it is no longer firing.
  def test_sync_maps_broker_statuses
    @template.update_columns(subscription_id: 'sub-1', status: 'inactive')
    stub_broker_get(broker_json_response('status' => 'failed'))
    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_equal 'active', @template.reload.status

    stub_broker_get(broker_json_response('status' => 'expired'))
    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_equal 'inactive', @template.reload.status
  end

  # An NGSI-LD broker without a status field reports isActive.
  def test_sync_uses_is_active_for_ngsi_ld
    ld_connection = BrokerConnection.create!(
      name: 'LD sync broker', standard: 'NGSI-LD', url: 'https://broker.example.com',
      context: 'https://broker.example.com/ctx.jsonld', auth_mode: 'browser'
    )
    @template.update_columns(broker_connection_id: ld_connection.id, subscription_id: 'urn:sub:1', status: 'active')
    stub_broker_get(broker_json_response('isActive' => false))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_equal 'inactive', @template.reload.status
  end

  # A 200 whose status the plugin cannot interpret must be reported as an
  # error, not a successful sync.
  def test_sync_reports_an_error_for_an_unrecognized_status
    @template.update_columns(subscription_id: 'sub-1', status: 'active')
    stub_broker_get(broker_json_response('status' => 'hibernating'))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_equal 'active', @template.reload.status
    assert_includes response.body, 'Could not query the broker'
  end

  def test_sync_keeps_state_and_reports_an_error_when_the_broker_fails
    @template.update_columns(subscription_id: 'sub-1', status: 'active')
    stub_broker_get(Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized'))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_equal 'sub-1', @template.reload.subscription_id
    assert_equal 'active', @template.status
    assert_includes response.body, 'Could not query the broker'
  end

  def test_sync_uses_the_stored_token_server_side
    stored_connection = BrokerConnection.create!(
      name: 'Stored sync broker', standard: 'NGSIv2', url: 'https://broker.example.com',
      auth_mode: 'stored', auth_token: 'sync-secret'
    )
    @template.update_columns(broker_connection_id: stored_connection.id, subscription_id: 'sub-1')

    captured_request = nil
    answer = broker_json_response(remote_subscription(@template.reload))
    Net::HTTP.any_instance.stubs(:request).with { |req| captured_request = req }.returns(answer)

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_response :success
    assert_equal 'Bearer sync-secret', captured_request['Authorization']
    assert_not_includes response.body, 'sync-secret'
    assert_includes response.body, I18n.t(:subscription_synced)
  end

  def test_sync_with_the_stored_token_ignores_foreign_subscriptions
    stored_template.update_columns(subscription_id: 'sub-foreign', status: 'active')
    stub_broker_get(broker_json_response('status' => 'inactive'))

    post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
    assert_equal 'active', @template.reload.status
    assert_equal 'sub-foreign', @template.subscription_id
    assert_includes response.body, I18n.t(:subscription_not_created_here)
  end

  def test_sync_does_not_compare_the_url_without_a_host_name
    stored_template.update_columns(subscription_id: 'sub-foreign', status: 'active')
    own = remote_subscription(@template, 'status' => 'inactive')
    foreign = remote_subscription(@template, 'status' => 'inactive')
    foreign['notification']['httpCustom'].delete('headers')
    foreign['notification']['httpCustom']['url'] =
      "http://other.example.com/fiware/subscription_template/#{@template.id}/notification"
    @request.host = 'other.example.com'

    with_settings host_name: ' ' do
      stub_broker_get(broker_json_response(foreign))
      post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
      assert_includes response.body, I18n.t(:subscription_not_created_here)
      assert_equal 'active', @template.reload.status

      stub_broker_get(broker_json_response(own))
      post :sync, params: { project_id: @project.id, id: @template.id }, xhr: true, format: :js
      assert_equal 'inactive', @template.reload.status
    end
  end

  # State-changing endpoints must not be reachable via GET.
  def test_publish_unpublish_and_sync_are_post_only
    %w[publish unpublish sync].each do |action|
      assert_routing(
        { method: 'post', path: "/projects/#{@project.id}/subscription_templates/#{@template.id}/#{action}" },
        { controller: 'subscription_templates', action: action, project_id: @project.id.to_s, id: @template.id.to_s }
      )
      assert_raises(ActionController::RoutingError, "#{action} must not be reachable via GET") do
        Rails.application.routes.recognize_path(
          "/projects/#{@project.id}/subscription_templates/#{@template.id}/#{action}", method: :get
        )
      end
    end
  end

  def test_registration_callback_is_post_only
    assert_routing(
      { method: 'post', path: "/fiware/subscription_template/#{@template.id}/registration/sub-42" },
      { controller: 'subscription_templates', action: 'set_subscription_id',
        subscription_template_id: @template.id.to_s, subscription_id: 'sub-42', format: 'json' }
    )
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path(
        "/fiware/subscription_template/#{@template.id}/registration/sub-42", method: :get
      )
    end
  end

  # The registration callback stores the broker-assigned subscription id.
  # It is API-key authenticated (no browser session / CSRF token), so a POST
  # from tooling must be accepted and must persist the id.
  def test_set_subscription_id_via_post_updates_the_template
    @request.session[:user_id] = nil
    jsmith = User.find(2)
    with_settings rest_api_enabled: '1' do
      post :set_subscription_id, params: {
        subscription_template_id: @template.id, subscription_id: 'urn:sub:123',
        key: jsmith.api_key, format: :json
      }
    end
    assert_response :success
    assert_equal 'urn:sub:123', @template.reload.subscription_id
  end

  # An unknown template id answers a JSON 404, not an unrescued
  # RecordNotFound (the caller is broker-side tooling expecting JSON).
  def test_set_subscription_id_for_an_unknown_template_is_a_json_404
    @request.session[:user_id] = nil
    with_settings rest_api_enabled: '1' do
      post :set_subscription_id, params: {
        subscription_template_id: 987_654, subscription_id: 'urn:sub:123',
        key: User.find(2).api_key, format: :json
      }
    end
    assert_response :not_found
    assert JSON.parse(response.body).key?('error')
  end
end
