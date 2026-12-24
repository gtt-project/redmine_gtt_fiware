require File.expand_path('../../test_helper', __FILE__)

class SubscriptionIssuesControllerTest < ActionController::TestCase
  fixtures :projects, :trackers, :projects_trackers, :issue_statuses,
           :users, :email_addresses, :members, :member_roles, :roles,
           :enumerations, :issues, :journals

  SECRET_HEADER = 'X-Gtt-Webhook-Secret'.freeze

  def setup
    @broker_connection = BrokerConnection.create!(
      name: 'Test broker',
      standard: 'NGSIv2',
      url: 'https://broker.example.com',
      auth_mode: 'browser'
    )
    @template = SubscriptionTemplate.create!(
      broker_connection_id: @broker_connection.id,
      status: 'active',
      name: 'Temperature alerts',
      # Since #64 the broker POSTs raw entities and the plugin renders these
      # ${...} expressions itself (see NotificationProcessor / TemplateRenderer).
      subject: 'Sensor ${id}',
      description: 'Temperature is ${attrs.temperature.value}',
      notes: 'Latest reading: ${attrs.temperature.value}',
      threshold_create: 3600,
      entities_string: '[{"idPattern": ".*", "type": "TemperatureSensor"}]',
      project_id: 1,
      tracker_id: 1,
      issue_status_id: 1,
      issue_priority_id: IssuePriority.first.id,
      member_id: 1 # jsmith on project 1 (Manager)
    )
    Project.find(1).enable_module!('gtt_fiware')
  end

  # One raw NGSIv2 entity as the broker sends it inside the notification's
  # data[] array.
  def entity(overrides = {})
    {
      'id' => 'urn:ngsi-ld:TemperatureSensor:001',
      'type' => 'TemperatureSensor',
      'temperature' => { 'type' => 'Number', 'value' => 30 }
    }.merge(overrides)
  end

  # Posts a broker notification (entities under `data`) with the webhook secret
  # in the request header and a raw JSON body, as the broker does.
  def post_notification(entities: [entity], template_id: @template.id, secret: @template.webhook_secret)
    @request.headers[SECRET_HEADER] = secret unless secret.nil?
    @request.headers['CONTENT_TYPE'] = 'application/json'
    post :create, params: { subscription_template_id: template_id }, body: { data: entities }.to_json
  end

  # The notification route must carry format: 'json'. That is what makes
  # Redmine treat it as an api_request? and exempt it from the CSRF token check
  # (core's verify_authenticity_token), instead of the controller skipping
  # forgery protection itself. Forgery protection is disabled in the test
  # environment, so only this routing assertion pins the production behaviour.
  def test_notification_route_is_a_json_api_endpoint
    assert_routing(
      { method: 'post', path: "/fiware/subscription_template/#{@template.id}/notification" },
      { controller: 'subscription_issues', action: 'create',
        subscription_template_id: @template.id.to_s, format: 'json' }
    )
  end

  def test_create_rejects_a_missing_secret
    assert_no_difference 'Issue.count' do
      post_notification(secret: nil)
    end
    assert_response :unauthorized
  end

  def test_create_rejects_a_wrong_secret
    assert_no_difference 'Issue.count' do
      post_notification(secret: 'not-the-secret')
    end
    assert_response :unauthorized
  end

  # A missing template returns the same 401 as a wrong secret, so the endpoint
  # never reveals whether a given template id exists.
  def test_create_does_not_leak_template_existence
    post_notification(template_id: 987_654, secret: 'anything')
    assert_response :unauthorized
    missing_body = @response.body

    post_notification(secret: 'wrong-secret')
    assert_response :unauthorized
    assert_equal missing_body, @response.body
  end

  def test_create_creates_an_issue_and_authors_it_as_the_member
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    issue = Issue.order(id: :desc).first
    assert_equal 'Sensor urn:ngsi-ld:TemperatureSensor:001', issue.subject
    assert_equal 'Temperature is 30', issue.description
    assert_equal 'urn:ngsi-ld:TemperatureSensor:001', issue.fiware_entity
    assert_equal @template.id, issue.subscription_template_id
    assert_equal @template.member.user_id, issue.author_id
  end

  # Custom field templates (#103, phase 2) render against the entity and are
  # applied through safe_attributes, so tracker availability and the acting
  # member's field permissions keep holding.
  def test_create_applies_rendered_custom_field_values
    field = IssueCustomField.create!(
      name: 'Reading', field_format: 'string', is_for_all: true,
      trackers: [Tracker.find(1)]
    )
    @template.reload.update!(issue_custom_field_values: { field.id.to_s => 'reading ${attrs.temperature.value}' })

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    issue = Issue.order(id: :desc).first
    assert_equal 'reading 30', issue.custom_field_value(field)
  end

  def test_create_skips_custom_fields_that_render_blank
    field = IssueCustomField.create!(
      name: 'Missing', field_format: 'string', is_for_all: true,
      trackers: [Tracker.find(1)]
    )
    @template.reload.update!(issue_custom_field_values: { field.id.to_s => '${attrs.nonexistent.value}' })

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    issue = Issue.order(id: :desc).first
    assert issue.custom_field_value(field).to_s.strip.empty?
  end

  def enable_emission
    project = Project.find(1)
    project.enabled_module_names = project.enabled_module_names | ['gtt_fiware_emission']
    ld_connection = BrokerConnection.create!(
      name: 'Echo broker', standard: 'NGSI-LD',
      url: 'https://broker.example.com', auth_mode: 'stored'
    )
    EmissionMapping.create!(broker_connection: ld_connection, tracker: Tracker.find(1), subtype: 'WorkOrder')
  end

  # Issues created from ordinary entities ARE emitted - that is the point of
  # emission: the sensor event becomes a work order other organizations can
  # see. No loop: the emitted type (Issue) differs from what the
  # subscription watches (#70 staging finding).
  def test_notification_created_issues_are_emitted
    enable_emission
    emitted = []
    created = Net::HTTPCreated.new('1.1', '201', 'Created')
    Net::HTTP.any_instance.stubs(:request).with { |req| emitted << req; true }.returns(created)

    with_settings plugin_redmine_gtt_fiware: { 'fiware_instance_id' => 'test-town' } do
      assert_difference 'Issue.count', 1 do
        post_notification
      end
    end
    assert_response :success
    post = emitted.find { |r| r.is_a?(Net::HTTP::Post) && r.path.include?('/entities') }
    assert_not_nil post, 'the created issue must be emitted'
    body = JSON.parse(post.body)
    assert_equal 'urn:ngsi-ld:TemperatureSensor:001', body.dig('refersTo', 'object')
  end

  # The echo loop exists exactly when the notifying entity is itself a work
  # order (a work order creating a work order creating ...): that case is
  # suppressed. The type is compacted with the subscription's context, so a
  # GTT work order (#152) arrives as Issue (redmine subject), Task
  # (datamodels.jp) or the full IRI; all three are work orders.
  def test_work_order_typed_notifications_are_not_emitted_back
    enable_emission
    Net::HTTP.any_instance.expects(:request).never
    types = ['Issue', 'Task', 'https://datamodels.jp/ns/task/Task']
    with_settings plugin_redmine_gtt_fiware: { 'fiware_instance_id' => 'test-town' } do
      types.each_with_index do |type, index|
        assert_difference 'Issue.count', 1, type do
          post_notification(entities: [entity('id' => "urn:ngsi-ld:Issue:redmine:other-org:#{index}", 'type' => type)])
        end
        assert_response :success
      end
    end
  end

  # --- federation awareness (#70, 4a) ----------------------------------------

  def sibling(status: 'open')
    RedmineGttFiware::FederationSiblings::Sibling.new(
      urn: 'urn:ngsi-ld:Issue:redmine:nexco-east:7', org: 'nexco-east',
      subtype: 'WorkOrder', status: status, status_label: 'In Progress',
      title: 'Container full', source: 'https://other.example/issues/7'
    )
  end

  # The sibling query is NGSI-LD only, so the policy tests need an LD
  # connection (the default test connection is NGSIv2).
  def use_ld_connection
    ld = BrokerConnection.create!(
      name: 'Federation LD broker', standard: 'NGSI-LD',
      url: 'https://broker.example.com', auth_mode: 'browser',
      context: 'https://uri.etsi.org/ngsi-ld/v1/ngsi-ld-core-context.jsonld'
    )
    @template.update_column(:broker_connection_id, ld.id)
  end

  def test_annotate_policy_notes_siblings_on_the_new_issue
    use_ld_connection
    @template.update_column(:federation_policy, 'annotate')
    RedmineGttFiware::FederationSiblings.any_instance.stubs(:for_entity).returns([sibling])

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    issue = Issue.order(id: :desc).first
    note = issue.journals.last.notes
    assert_includes note, 'nexco-east'
    assert_includes note, 'https://other.example/issues/7'
  end

  # Creates an issue with the annotate policy. The block gets the new issue
  # before or after the given step of adding the note.
  def annotate_while(step, after: false, once: true)
    use_ld_connection
    @template.update_column(:federation_policy, 'annotate')
    RedmineGttFiware::FederationSiblings.any_instance.stubs(:for_entity).returns([sibling])
    processor = RedmineGttFiware::NotificationProcessor.new(@template, logger: Rails.logger)
    called = false
    processor.define_singleton_method(step) do |issue, *args|
      run = !(called && once)
      called = true
      yield issue if run && !after
      super(issue, *args).tap { yield issue if run && after }
    end
    RedmineGttFiware::NotificationProcessor.stubs(:new).returns(processor)
    assert_difference('Issue.count', 1) { post_notification }
    assert_response :success
    Issue.order(id: :desc).first
  end

  def move_out_of_reach(issue)
    target = Project.generate!(is_public: false)
    Issue.where(id: issue.id).update_all(['project_id = ?, lock_version = lock_version + 1', target.id])
  end

  def test_no_sibling_note_on_an_issue_moved_right_after_its_creation
    issue = annotate_while(:annotate_with_siblings) { |created| move_out_of_reach(created) }
    assert_not_equal @template.project_id, issue.project_id
    assert_empty issue.journals
  end

  # In the same second Rails does not notice the move by itself.
  def test_no_sibling_note_on_an_issue_moved_after_the_check
    freeze_time
    issue = annotate_while(:updatable?, after: true) { |created| move_out_of_reach(created) }
    assert_not_equal @template.project_id, issue.project_id
    assert_empty issue.journals
  end

  def test_sibling_note_is_tried_again_on_an_edited_issue
    issue = annotate_while(:updatable?, after: true) do |created|
      Issue.where(id: created.id).update_all("subject = 'Edited', lock_version = lock_version + 1")
    end
    assert_equal 'Edited', issue.subject
    assert_equal 1, issue.journals.count
    assert_includes issue.journals.last.notes, 'nexco-east'
    assert_empty issue.journals.last.details
  end

  # The issue is saved, so the broker must not send the notification again.
  def test_an_issue_that_keeps_changing_gets_no_sibling_note
    changes = 0
    issue = annotate_while(:updatable?, after: true, once: false) do |created|
      changes += 1
      Issue.where(id: created.id).update_all('lock_version = lock_version + 1')
    end
    assert_equal 2, changes
    assert_empty issue.journals
  end

  # A member without the permission to view issues still annotates its own.
  def test_sibling_note_without_the_permission_to_view_issues
    Role.all.each { |role| role.remove_permission!(:view_issues) }
    issue = annotate_while(:annotate_with_siblings) { |_created| nil }
    assert_includes issue.journals.last.notes, 'nexco-east'
  end

  # Suppression is deliberate, successful handling: a batch of only
  # suppressed entities must be a 200, or the broker retries forever.
  def test_suppress_policy_skips_creation_and_answers_200
    use_ld_connection
    @template.update_column(:federation_policy, 'suppress')
    RedmineGttFiware::FederationSiblings.any_instance.stubs(:for_entity).returns([sibling])

    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['suppressed']
    assert_equal 0, body['created']
  end

  def test_suppress_policy_creates_when_all_siblings_are_closed
    use_ld_connection
    @template.update_column(:federation_policy, 'suppress')
    RedmineGttFiware::FederationSiblings.any_instance.stubs(:for_entity).returns([sibling(status: 'closed')])

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
  end

  def test_off_policy_never_queries_the_broker
    RedmineGttFiware::FederationSiblings.any_instance.expects(:for_entity).never
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
  end

  # A v2 connection has no /ngsi-ld/v1/entities to ask.
  def test_ngsi_v2_connections_are_never_queried
    @template.update_column(:federation_policy, 'annotate')
    RedmineGttFiware::FederationSiblings.any_instance.expects(:for_entity).never
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
  end

  # --- federation watch (#70, 4c) --------------------------------------------

  def watch_setup
    use_ld_connection
    @template.update_column(:federation_watch, true)
    @local_issue = Issue.find(1)
    @local_issue.update_columns(fiware_entity: 'urn:ngsi-ld:RoadDamage:001',
                                project_id: @template.project_id)
  end

  def foreign_work_order(progress: 'completed', id: 'urn:ngsi-ld:Issue:redmine:nexco-east:7')
    {
      'id' => id, 'type' => 'Task',
      'progress' => { 'type' => 'Property', 'value' => progress },
      'statusLabel' => { 'type' => 'Property', 'value' => 'Closed' },
      'refersTo' => { 'type' => 'Relationship', 'object' => 'urn:ngsi-ld:RoadDamage:001' }
    }
  end

  def test_watch_journals_foreign_status_onto_correlated_issues
    watch_setup
    assert_no_difference 'Issue.count' do
      post_notification(entities: [foreign_work_order])
    end
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['federated']
    note = @local_issue.journals.last.notes
    assert_includes note, 'nexco-east'
    assert_includes note, 'Closed'
  end

  # The Task's progress (#152) reads as open/closed next to its own status
  # label.
  def test_watch_journals_the_progress_of_a_foreign_task
    watch_setup
    task = foreign_work_order.merge(
      'statusLabel' => { 'type' => 'Property', 'value' => 'Done' }
    )
    post_notification(entities: [task])
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['federated']
    note = @local_issue.journals.last.notes
    assert_includes note, 'nexco-east'
    assert_includes note, 'Done / closed'
  end

  # One note per state: the same status arriving again adds nothing.
  def test_watch_does_not_repeat_unchanged_status
    watch_setup
    post_notification(entities: [foreign_work_order])
    assert_no_difference 'Journal.count' do
      post_notification(entities: [foreign_work_order])
    end
    assert_response :success
    assert_equal 0, JSON.parse(response.body)['federated']
  end

  # Runs the block before the first save of an update.
  def before_the_first_save
    done = false
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:updatable?).with do |issue|
      yield issue unless done
      done = true
    end.returns(true)
  end

  def test_watch_goes_on_when_an_issue_changes_meanwhile
    watch_setup
    other = Issue.find(2)
    other.update_columns(fiware_entity: 'urn:ngsi-ld:RoadDamage:001', project_id: @template.project_id)
    changed = nil
    before_the_first_save do |issue|
      changed = issue.id
      Issue.where(id: issue.id).update_all(['project_id = 2, lock_version = lock_version + 1'])
    end
    post_notification(entities: [foreign_work_order])
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['federated']
    assert_equal 0, Issue.find(changed).journals.where('notes LIKE ?', '%nexco-east%').count
    left = ([@local_issue.id, other.id] - [changed]).first
    assert_equal 1, Issue.find(left).journals.where('notes LIKE ?', '%nexco-east%').count
  end

  def test_watch_tries_an_edited_issue_again
    watch_setup
    before_the_first_save { |issue| Issue.where(id: issue.id).update_all('lock_version = lock_version + 1') }
    post_notification(entities: [foreign_work_order])
    assert_equal 1, JSON.parse(response.body)['federated']
    assert_includes @local_issue.journals.reload.last.notes, 'nexco-east'
  end

  def test_watch_leaves_issues_alone_that_the_member_cannot_see
    watch_setup
    @local_issue.update_columns(is_private: true, author_id: 3, assigned_to_id: nil)
    Role.find(1).update!(issues_visibility: 'default')
    assert_no_difference 'Journal.count' do
      post_notification(entities: [foreign_work_order])
    end
    assert_response :success
    assert_equal 0, JSON.parse(response.body)['federated']
  end

  # The 4c echo guard: our own emitted work orders come back through a watch
  # subscription on the same tenant and must be ignored.
  def test_watch_ignores_own_emissions
    watch_setup
    with_settings plugin_redmine_gtt_fiware: { 'fiware_instance_id' => 'city-shibuya' } do
      assert_no_difference 'Journal.count' do
        post_notification(entities: [foreign_work_order(id: 'urn:ngsi-ld:Issue:redmine:city-shibuya:9')])
      end
    end
    assert_response :success
    assert_equal 0, JSON.parse(response.body)['federated']
  end

  # The one-note-per-state dedup matches journals by the foreign entity's id.
  # That id is untrusted payload data: a % in it must be a literal, not a SQL
  # LIKE wildcard that matches every journal and suppresses legitimate notes.
  def test_watch_dedup_treats_percent_in_the_entity_id_as_a_literal
    watch_setup
    @local_issue.init_journal(User.find(2), 'unrelated note mentioning nothing')
    @local_issue.save!

    assert_difference 'Journal.count', 1 do
      post_notification(entities: [foreign_work_order(id: 'urn:ngsi-ld:Issue:redmine:nexco-east:%')])
    end
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['federated']
  end

  # An entity without an id is dropped at the door: both standards require
  # one, an id-less entity cannot be deduplicated (a broker redelivery would
  # duplicate issues forever), and it cannot be attributed to a work order.
  # A batch with nothing else usable is a permanent 422.
  def test_entities_without_an_id_are_dropped
    watch_setup
    assert_no_difference 'Journal.count' do
      post_notification(entities: [foreign_work_order.except('id')])
    end
    assert_response :unprocessable_entity
  end

  def test_entities_without_an_id_do_not_fail_the_rest_of_the_batch
    watch_setup
    assert_difference 'Journal.count', 1 do
      post_notification(entities: [foreign_work_order.except('id'), foreign_work_order])
    end
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['federated']
  end

  # A watch-only batch with nothing to annotate is still successful handling.
  def test_watch_without_correlated_issues_is_a_200
    watch_setup
    @local_issue.update_columns(fiware_entity: nil)
    assert_no_difference 'Issue.count' do
      post_notification(entities: [foreign_work_order])
    end
    assert_response :success
    assert_equal 0, JSON.parse(response.body)['federated']
  end

  # Two notifications for the same entity within the threshold_create window
  # update the first issue instead of creating a duplicate (#47).
  def test_create_updates_a_recent_issue_instead_of_duplicating
    post_notification
    assert_response :success
    issue = Issue.order(id: :desc).first

    assert_no_difference 'Issue.count' do
      post_notification(entities: [entity('temperature' => { 'type' => 'Number', 'value' => 42 })])
    end
    assert_response :success
    issue.reload
    assert_equal 'Latest reading: 42', issue.journals.order(:id).last.notes
  end

  # #47: value updates must be applied even when the template has no notes
  # configured. A geometry change within the threshold window updates the
  # issue's geom and records a journal detail, notes or not.
  def test_update_applies_geometry_change_without_notes_configured
    skip 'redmine_gtt not installed' unless Redmine::Plugin.installed?(:redmine_gtt)
    Project.find(1).enabled_module_names |= ['gtt']
    @template.update_columns(notes: nil, geometry: '${location}')

    location = { 'type' => 'geo:json', 'value' => { 'type' => 'Point', 'coordinates' => [135.0, 35.0] } }
    post_notification(entities: [entity('location' => location)])
    assert_response :success
    issue = Issue.order(id: :desc).first
    assert_not_nil issue.geom

    moved = { 'type' => 'geo:json', 'value' => { 'type' => 'Point', 'coordinates' => [136.0, 36.0] } }
    original_geom = issue.geom
    assert_no_difference 'Issue.count' do
      post_notification(entities: [entity('location' => moved)])
    end
    assert_response :success
    issue.reload
    assert_not_equal original_geom, issue.geom, 'the geometry must actually change'
    journal = issue.journals.order(:id).last
    assert_not_nil journal
    assert journal.notes.blank?, 'no notes template configured, so the journal has no notes'
    assert journal.details.any? { |d| d.prop_key == 'geom' },
           'geometry change must be recorded as a journal detail'
  end

  # --- boundary crossing notes (#87) ---------------------------------------

  def geo_point(lon, lat)
    { 'type' => 'geo:json', 'value' => { 'type' => 'Point', 'coordinates' => [lon, lat] } }
  end

  # A polygon fence around [0..10, 0..10] as the project boundary.
  def with_fence
    skip 'redmine_gtt not installed' unless Redmine::Plugin.installed?(:redmine_gtt)
    project = Project.find(1)
    project.enabled_module_names |= ['gtt']
    # The gtt geometry columns carry a Z dimension.
    factory = RGeo::Geos.factory(srid: 4326, has_z_coordinate: true)
    fence = factory.polygon(factory.linear_ring(
      [factory.point(0, 0, 0), factory.point(0, 10, 0), factory.point(10, 10, 0),
       factory.point(10, 0, 0), factory.point(0, 0, 0)]
    ))
    project.update_columns(geom: fence)
    @template.update_columns(notes: nil, geometry: '${location}', geofence_notes: true)
  end

  def test_update_journals_a_leave_transition
    with_fence
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    assert_no_difference 'Issue.count' do
      post_notification(entities: [entity('location' => geo_point(20, 20))])
    end
    assert_response :success
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert_equal I18n.t(:text_geofence_left), journal.notes
  end

  def test_update_journals_an_enter_transition
    with_fence
    post_notification(entities: [entity('location' => geo_point(20, 20))])
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert_equal I18n.t(:text_geofence_entered), journal.notes
  end

  def test_update_stays_quiet_without_a_transition
    with_fence
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    post_notification(entities: [entity('location' => geo_point(6, 6))])
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert journal.notes.blank?, 'movement inside the fence must not produce a note'
  end

  # A position exactly on the boundary counts as inside (the Area filter's
  # coveredBy is boundary-inclusive), so an entity resting on the edge does
  # not flap between enter and leave.
  def test_update_treats_the_boundary_itself_as_inside
    with_fence
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    post_notification(entities: [entity('location' => geo_point(10, 5))]) # on the edge
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert journal.notes.blank?, 'the boundary itself must not read as a leave'

    post_notification(entities: [entity('location' => geo_point(20, 20))])
    assert_equal I18n.t(:text_geofence_left), Issue.order(id: :desc).first.journals.order(:id).last.notes
  end

  def test_update_stays_quiet_when_the_flag_is_off
    with_fence
    @template.update_columns(geofence_notes: false)
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    post_notification(entities: [entity('location' => geo_point(20, 20))])
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert journal.notes.blank?
  end

  def test_geofence_note_appends_to_configured_notes
    with_fence
    @template.update_columns(notes: 'Reading: ${attrs.temperature.value}')
    post_notification(entities: [entity('location' => geo_point(5, 5))])
    post_notification(entities: [entity('location' => geo_point(20, 20))])
    journal = Issue.order(id: :desc).first.journals.order(:id).last
    assert_includes journal.notes, 'Reading: 30'
    assert_includes journal.notes, I18n.t(:text_geofence_left)
  end

  # #47: new attachments (e.g. new photos) are added on update even when the
  # template has no notes configured; already-attached filenames are skipped.
  def test_update_adds_new_attachments_without_notes_configured
    set_tmp_attachments_directory
    tempfile = Tempfile.new(['fetched', '.png'])
    tempfile.binmode
    tempfile.write('PNGDATA')
    tempfile.rewind
    result = RedmineGttFiware::AttachmentFetcher::Result.new(
      tempfile: tempfile, content_type: 'image/png'
    )
    RedmineGttFiware::AttachmentFetcher.stubs(:for_template).returns(FakeFetcher.new(result))
    @template.update_columns(
      notes: nil,
      attachments: [{ 'url' => 'https://broker.example.com/photo.png', 'filename' => 'reading-${attrs.temperature.value}.png' }]
    )

    post_notification
    assert_response :success
    issue = Issue.order(id: :desc).first
    assert_equal ['reading-30.png'], issue.attachments.map(&:filename)

    # Same filename again: skipped. New reading -> new filename: attached.
    assert_no_difference 'Issue.count' do
      post_notification(entities: [entity, entity('temperature' => { 'type' => 'Number', 'value' => 31 })])
    end
    assert_response :success
    issue.reload
    assert_equal ['reading-30.png', 'reading-31.png'], issue.attachments.map(&:filename).sort
    # No notes template configured: the update journals must carry no notes.
    assert issue.journals.all? { |j| j.notes.blank? },
           'no notes template configured, so update journals have no notes'
  ensure
    tempfile&.close!
  end

  # Outside the threshold_create window a new notification creates a new issue.
  def test_create_makes_a_new_issue_outside_the_threshold_window
    post_notification
    Issue.order(id: :desc).first.update_column(:created_on, 2.hours.ago)

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
  end

  # Every entity in a multi-entity notification is processed.
  def test_create_processes_every_entity_in_the_notification
    entities = [
      entity('id' => 'urn:ngsi-ld:TemperatureSensor:001'),
      entity('id' => 'urn:ngsi-ld:TemperatureSensor:002')
    ]
    assert_difference 'Issue.count', 2 do
      post_notification(entities: entities)
    end
    assert_response :success
    fiware_entities = Issue.order(id: :desc).limit(2).map(&:fiware_entity)
    assert_includes fiware_entities, 'urn:ngsi-ld:TemperatureSensor:001'
    assert_includes fiware_entities, 'urn:ngsi-ld:TemperatureSensor:002'
  end

  def test_create_rejects_a_notification_without_entities
    assert_no_difference 'Issue.count' do
      post_notification(entities: [])
    end
    assert_response :unprocessable_entity
  end

  # 422 when the whole batch failed validation: a permanent error the broker
  # should not retry, carrying the validation messages.
  def test_create_answers_422_with_errors_when_the_whole_batch_fails_validation
    # A subject template resolving to nothing renders a blank subject, which
    # Issue validation rejects.
    @template.update_columns(subject: '${attrs.nonexistent.value}')
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert body['errors'].any?, 'the response must carry the validation messages'
  end

  # One bad geometry never fails the whole notification: the conversion
  # degrades to no geometry with a warning, and the issue is still created.
  def test_an_unconvertible_geometry_does_not_fail_the_notification
    project = Project.find(1)
    project.enabled_module_names = project.enabled_module_names | ['gtt']
    @template.update!(geometry_string: '"${location}"')

    broken_location = { 'type' => 'geo:json', 'value' => { 'type' => 'Point' } } # no coordinates
    assert_difference 'Issue.count', 1 do
      post_notification(entities: [entity('location' => broken_location)])
    end
    assert_response :success
  end

  # A mixed batch is a 200: at least one issue persisted, and a retry would
  # duplicate it. The failures are visible in the counts.
  def test_create_answers_200_for_a_mixed_batch
    @template.update_columns(subject: '${attrs.subject_source.value}')
    good = entity('id' => 'urn:ngsi-ld:TemperatureSensor:good',
                  'subject_source' => { 'type' => 'Text', 'value' => 'Renders fine' })
    bad = entity('id' => 'urn:ngsi-ld:TemperatureSensor:bad')

    assert_difference 'Issue.count', 1 do
      post_notification(entities: [good, bad])
    end
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body['processed']
    assert_equal 1, body['created']
  end

  # A malformed body is a 400 (bad request), distinct from a well-formed
  # notification that simply carries no entities (422). Sent without a JSON
  # content type so the controller's own parse (not Rails' params middleware,
  # which would 400 in the middleware layer) handles it.
  def test_create_rejects_a_malformed_json_body
    @request.headers[SECRET_HEADER] = @template.webhook_secret
    @request.headers['CONTENT_TYPE'] = 'text/plain'
    assert_no_difference 'Issue.count' do
      post :create, params: { subscription_template_id: @template.id }, body: '{ not json'
    end
    assert_response :bad_request
  end

  def test_create_rejects_when_the_member_cannot_add_issues
    Role.all.each { |role| role.remove_permission!(:add_issues) }
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :forbidden
  end

  # A valid secret whose member's user no longer exists must yield a controlled
  # 403, not a 500 (#81 follow-up).
  def test_create_handles_a_member_without_a_user
    member = @template.member
    member.stubs(:user).returns(nil)
    # The controller loads its own template instance, so stub member there too.
    SubscriptionTemplate.any_instance.stubs(:member).returns(member)
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :forbidden
  end

  # Attachments are configured on the template (not carried in the notification)
  # and rendered/fetched plugin-side. The SSRF protections in AttachmentFetcher
  # still apply on every download.
  def test_create_skips_attachments_with_non_https_urls
    @template.update_column(:attachments, [{ 'url' => 'http://169.254.169.254/latest/meta-data', 'filename' => 'meta.txt' }])
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    assert_equal 0, Issue.order(id: :desc).first.attachments.count
  end

  def test_create_skips_attachments_from_hosts_not_on_the_allowlist
    @template.update_column(:attachments, [{ 'url' => 'https://evil.example.org/file.png', 'filename' => 'file.png' }])
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    assert_equal 0, Issue.order(id: :desc).first.attachments.count
  end

  def test_create_skips_attachments_resolving_to_non_public_addresses
    @broker_connection.update_column(:url, 'https://localhost')
    @template.update_column(:attachments, [{ 'url' => 'https://localhost/file.png', 'filename' => 'file.png' }])
    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    assert_equal 0, Issue.order(id: :desc).first.attachments.count
  end

  # Fake fetcher returning a canned result without any network access, stubbed
  # in via the AttachmentFetcher.for_template factory (Mocha, loaded by
  # Redmine's test harness).
  class FakeFetcher
    def initialize(result)
      @result = result
    end

    def fetch(_url)
      @result
    end
  end

  def test_create_attaches_allowed_attachments_and_renders_their_templates
    set_tmp_attachments_directory
    tempfile = Tempfile.new(['fetched', '.png'])
    tempfile.binmode
    tempfile.write('PNGDATA')
    tempfile.rewind
    result = RedmineGttFiware::AttachmentFetcher::Result.new(
      tempfile: tempfile, content_type: 'image/png'
    )
    RedmineGttFiware::AttachmentFetcher.stubs(:for_template).returns(FakeFetcher.new(result))
    # The filename is templated against the entity to prove plugin-side rendering.
    @template.update_column(:attachments, [{ 'url' => 'https://broker.example.com/photo.png', 'filename' => 'reading-${attrs.temperature.value}.png' }])

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    issue = Issue.order(id: :desc).first
    assert_equal 1, issue.attachments.count
    assert_equal 'reading-30.png', issue.attachments.first.filename
    assert_equal 'image/png', issue.attachments.first.content_type
  ensure
    tempfile&.close!
  end

  def test_one_failing_entity_does_not_lose_the_others
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:build_attachments).with do |_issue, entity|
      raise 'internal detail' if entity.id == 'urn:bad'

      true
    end
    assert_difference 'Issue.count', 1 do
      post_notification(entities: [entity('id' => 'urn:bad'), entity])
    end
    assert_response :success
    assert_equal 1, JSON.parse(response.body)['created']
  end

  def test_create_answers_500_without_details_when_every_entity_raises
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:build_issue).raises('internal detail')
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :internal_server_error
    assert_not_includes response.body, 'internal detail'
  end

  def test_create_ignores_an_entity_without_a_usable_id
    assert_difference 'Issue.count', 1 do
      post_notification(entities: [entity('id' => { 'a' => 1 }), entity('id' => "urn:x\u0000y"), entity])
    end
    assert_response :success
  end

  # A broker would send the notes again if one broken entity made this a 500.
  def test_a_watch_that_wrote_a_note_is_a_success_despite_a_broken_entity
    result = RedmineGttFiware::NotificationProcessor::Result
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:process)
                                           .returns(result.new(federated: 1)).then.raises(StandardError, 'broken')
    post_notification(entities: [entity, entity('id' => 'urn:x:2')])
    assert_response :success
  end

  def test_create_accepts_nul_characters_in_values
    post_notification(entities: [entity('temperature' => { 'value' => "3\u00000" })])
    assert_response :success
    assert_equal 'Temperature is 30', Issue.order(id: :desc).first.description
  end

  def test_create_cuts_a_subject_that_is_too_long
    @template.update_column(:subject, '${temperature}')
    post_notification(entities: [entity('temperature' => { 'value' => 'x' * 300 })])
    assert_response :success
    assert_equal 255, Issue.order(id: :desc).first.subject.length
  end

  def test_update_is_applied_again_when_the_issue_was_edited_meanwhile
    post_notification
    issue = Issue.order(id: :desc).first
    edited = false
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:build_attachments).with do |_issue, _entity|
      Issue.find(issue.id).update!(subject: 'Edited by a person') unless edited
      edited = true
    end

    assert_no_difference 'Issue.count' do
      post_notification(entities: [entity('temperature' => { 'value' => 31 })])
    end
    assert_response :success
    issue.reload
    assert_equal 'Edited by a person', issue.subject
    assert_equal ['Latest reading: 31'], issue.journals.map(&:notes).compact_blank
  end

  def test_a_copied_issue_does_not_take_over_the_updates
    post_notification
    original = Issue.order(id: :desc).first
    copy = Issue.new.copy_from(original)
    copy.save!
    copy.update_columns(created_on: original.created_on + 1)
    assert_equal original.fiware_entity, copy.fiware_entity

    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_equal 1, original.reload.journals.count
    assert_equal 0, copy.reload.journals.where.not(notes: [nil, '']).count
  end

  def test_create_rejects_a_locked_member
    User.find(2).update_columns(status: User::STATUS_LOCKED)
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :forbidden
  end

  def test_create_rejects_when_the_module_is_disabled
    Project.find(1).disable_module!('gtt_fiware')
    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :forbidden
  end

  # Moving an issue out of the member's reach ends the updates.
  def test_an_issue_moved_out_of_reach_is_not_updated
    @template.update_columns(threshold_create: 3600)
    post_notification
    issue = Issue.order(:id).last
    issue.update_columns(project_id: Project.generate!(is_public: false).id)

    assert_no_difference -> { issue.journals.count } do
      assert_difference 'Issue.count', 1 do
        post_notification
      end
    end
  end

  # Runs the block once, while the next notification is processed.
  def during_the_next_update
    done = false
    RedmineGttFiware::NotificationProcessor.any_instance.stubs(:build_attachments).with do |_issue, _entity|
      yield unless done
      done = true
    end
  end

  # The same when the move happens while the notification is processed.
  def test_an_issue_moved_out_of_reach_meanwhile_is_not_updated
    @template.update_columns(threshold_create: 3600)
    post_notification
    issue = Issue.order(:id).last
    target = Project.generate!(is_public: false)
    during_the_next_update do
      Issue.where(id: issue.id).update_all(['project_id = ?, lock_version = lock_version + 1', target.id])
    end

    assert_no_difference -> { issue.journals.count } do
      assert_difference 'Issue.count', 1 do
        post_notification
      end
    end
    assert_response :success
  end

  # Without a note the issue row is not written, so Rails does not notice the
  # change by itself.
  def test_an_attachment_is_not_added_to_an_issue_moved_meanwhile
    set_tmp_attachments_directory
    @template.update_columns(threshold_create: 3600)
    post_notification
    issue = Issue.order(:id).last
    @template.update!(notes: '', attachments_string: '[{"url": "https://files.example.com/a.txt", "filename": "a.txt"}]')
    target = Project.generate!(is_public: false)
    moved = false
    fetcher = Object.new
    fetcher.define_singleton_method(:fetch) do |_url|
      Issue.where(id: issue.id).update_all(['project_id = ?, lock_version = lock_version + 1', target.id]) unless moved
      moved = true
      file = Tempfile.new('fiware')
      file.write('x')
      file.rewind
      RedmineGttFiware::AttachmentFetcher::Result.new(tempfile: file, content_type: 'text/plain')
    end
    RedmineGttFiware::AttachmentFetcher.stubs(:for_template).returns(fetcher)

    assert_difference 'Issue.count', 1 do
      post_notification
    end
    assert_response :success
    assert_equal 0, Attachment.where(container_type: 'Issue', container_id: issue.id).count
    assert_equal ['a.txt'], Issue.order(:id).last.attachments.map(&:filename)
  end

  def test_an_issue_deleted_meanwhile_is_created_again
    @template.update_columns(threshold_create: 3600)
    post_notification
    issue = Issue.order(:id).last
    during_the_next_update { Issue.find(issue.id).destroy }

    assert_no_difference 'Issue.count' do
      post_notification
    end
    assert_response :success
    assert_not Issue.exists?(issue.id)
    assert_equal issue.fiware_entity, Issue.order(:id).last.fiware_entity
  end

  # The member of a subscription can be changed later. A private issue that the
  # new one cannot see is left alone.
  def test_a_private_issue_the_member_cannot_see_is_not_updated
    post_notification
    issue = Issue.order(:id).last
    issue.update_columns(is_private: true, author_id: 3)
    Role.find(1).update!(issues_visibility: 'default')

    assert_no_difference -> { issue.journals.count } do
      assert_difference 'Issue.count', 1 do
        post_notification
      end
    end
  end

  # A role made for incoming data may have no permission to view issues.
  def test_a_member_without_view_permission_updates_its_own_issues
    Role.find(1).remove_permission!(:view_issues)
    @template.update_columns(is_private: true)
    post_notification
    issue = Issue.order(:id).last
    assert_equal 2, issue.author_id

    assert_no_difference 'Issue.count' do
      assert_difference -> { issue.journals.count }, 1 do
        post_notification
      end
    end
  end
end
