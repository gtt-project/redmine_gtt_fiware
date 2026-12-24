# Threat model: redmine_gtt_fiware

## 1.1 Header

- **Project**: redmine_gtt_fiware, version 4.0.2,
  repository <https://github.com/gtt-project/redmine_gtt_fiware>. A Redmine
  plugin.
- **Version binding**: commit `7b86e3d98d7ec00d22bc0a4a5818abc9f809f71c`,
  tag `v4.0.2`. A report against version *N* is triaged against the model as it
  stood at *N*. Unmerged branches are not modeled. The files in the tag
  itself still describe 4.0.1; this version replaces them.
- **Date**: 2026-12-24.
- **Authors**: first draft written for the maintainer (Daniel Kastl) with AI
  assistance; confirmed by the maintainer in 2026-12. The two properties
  added for version 4.0.1 rest on the documentation, not on an answer. Updated
  to version 4.0.2.
- **Generation metadata**:
  - Model/agent: Claude Opus 5.6 (`claude-opus-5-6`), run inside Claude Code.
  - Effort level: session default (not pinned by the run).
  - Plugins/skills: the Alpha-Omega `threat-model` plugin, version 1.2.1 at
    commit `192fd60cd0afe8851128ce4c68ed68c174c11948`, in draft-first mode,
    with an additional question list for hosted and multi-tenant services. Its validator and exporter ran from
    the same checkout.
- **Published advisories**: `GHSA-wjfm-6vx7-7c84`, for version 3.4.0 and
  earlier, `GHSA-jx7p-rc3h-jf6r`, for version 4.0.0 and earlier, and
  `GHSA-r4vf-vcxp-785f`, for version 4.0.1 and earlier. Their fixes are part
  of the properties in §1.11.
- **Reporting cross-reference**: findings against §1.11 go to the maintainers
  privately, as `SECURITY.md` describes. Findings under §1.3 and §1.12 are
  answered by citing this document.
- **Status**: accepted, 2026-12, after the maintainer accepted the proposed
  answers to all 12 questions. A disposition that closes a report must rest
  on a **documented** or **maintainer** claim.
- **Triage policy**: `strict`. An **assumption** behaves like an **inferred**
  claim: it escalates and never closes.
- **Provenance legend**: *(documented, source)* means stated in the named
  document or source comment; *(maintainer, YYYY-MM)* means confirmed by a
  maintainer; *(assumption, QN)* and *(inferred, QN)* would mark a claim that
  waits for question `QN`. None is left in this version.
- **Glossary**: at the end of this document.
- **Confidence**: 140 documented / 111 maintainer / 0 inferred / 0 assumption. One tag per provenance marker from §1.2 onward.
- **Backtest note**: routed a 31-item corpus by hand (18 items with a real historical outcome, taken from this repository's security fix commits and its published advisories, 13 synthesized) across all 7 in-scope component families. Dispositions: 22 `VALID`, 0 `VALID-HARDENING`, 1 `OUT-OF-MODEL: trusted-input`, 1 `OUT-OF-MODEL: adversary-not-in-scope`, 2 `OUT-OF-MODEL: unsupported-component`, 0 `OUT-OF-MODEL: non-default-build`, 1 `OUT-OF-MODEL: dependency-contract`, 2 `BY-DESIGN: property-disclaimed`, 2 `KNOWN-NON-FINDING`, 0 `MODEL-GAP`. Fail-safe figure: 0 of the 18 historically-fixed items routed to a closing disposition (all 18 `VALID`). All 9 synthesized items on a closing route close under `strict`; 3 of them were escalated in the draft and close now on maintainer claims.
- **Sibling models**: none in this repository. `redmine_gtt` is a dependency
  (§1.9) and not covered here.

redmine_gtt_fiware is a Redmine plugin that connects Redmine to FIWARE context
brokers (NGSIv2 and NGSI-LD). A project subscribes to entities on a broker,
and the broker's notifications become issues or update them. A project can also
publish its own issues to a broker as NGSI-LD entities, and can see which other
organizations work on the same entity.

> **Triager quick-start.** Given an inbound finding:
>
> 1. Read the triage policy above (`strict`). It decides what an
>    **assumption** may do in step 9.
> 2. Locate the sink: look up its row in the §1.7 input-trust table, or the
>    §1.8 output table for "downstream may assume X" findings.
> 3. Locate the contract dimension (numeric domain, failure atomicity,
>    topology, callback execution, serialization, lifecycle, concurrency,
>    resource complexity, and this model's `x-` dimensions) and follow the
>    component's matrix row in §1.7 to the owning claim.
> 4. Check the attacker capability and the control kind against §1.7 and
>    §1.10. Distinguish data from size, rate, identity and resource name.
> 5. Check the affected component against §1.2 and §1.3, and any required
>    configuration against §1.6. A finding in sign-in, wiki rendering or
>    geometry conversion is usually Redmine core or `redmine_gtt` (§1.3).
> 6. If the root cause is in a dependency, apply §1.9.
> 7. Apply the §1.17 precedence order, beginning with an exact §1.15 match.
> 8. Assign exactly one §1.17 disposition and cite the licensing section. If
>    none fits, assign `MODEL-GAP` and trigger §1.16; do not improvise.
> 9. **Before closing, check the provenance of the licensing claim.** This
>    applies to every `OUT-OF-MODEL: *`, `BY-DESIGN: *` and
>    `KNOWN-NON-FINDING` route; `VALID` and `MODEL-GAP` are unaffected.
>    - **documented** or **maintainer**: close.
>    - **inferred**: escalate, never close, under either policy.
>    - **assumption**: escalate under `strict` (this model). Under `relaxed`
>      it could provisionally close a low-blast-radius route, never
>      `KNOWN-NON-FINDING`, a security-critical `property-disclaimed`, or
>      `dependency-contract`.
>    - A disclaimer resting only on the docs being **silent** never closes a
>      security-critical report (the silence floor in §1.17).
>
> Record the outcome as `closed`, `provisional` or `escalated`. An escalated
> finding keeps its disposition; it is not a `MODEL-GAP`.

## 1.2 Scope and intended use

The plugin runs inside a Redmine process, version 6.0 or higher, with
PostgreSQL, PostGIS and the `redmine_gtt` plugin *(documented, README.md, Requirements)*.
It is meant for one Redmine instance run by one operator, connected to
brokers that the operator chose *(maintainer, 2026-12)*.

Roles:

- **Redmine operator and administrators**: install the plugin, create the
  connections, decide which trackers and fields may be published
  *(documented, doc/issue_emission.md, Enabling emission)*.
- **Subscription managers**: decide in their project which entities become
  issues, what the issues look like and who their author is
  *(documented, doc/subscription_template.md, opening section)*.
- **Entity authors**: whoever writes entities on the broker. They have no
  Redmine account, and their text reaches Redmine *(maintainer, 2026-12)*.

| Component family | Entry points | Touches outside | Reachable | In model? | Provenance |
| --- | --- | --- | --- | --- | --- |
| `notification-endpoint` | `POST /fiware/subscription_template/:id/notification` | database reads; no outbound call | reachable from any HTTP request that knows or guesses a subscription number; the webhook secret is checked first | **yes** | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| `notification-processing` | each entity in an authenticated notification: field mapping, create or update, geometry, boundary notes, federation watch | database writes (issues, journals); calls `attachment-download` and `federation-view` | reachable only after the webhook secret was accepted | **yes** | *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` class comment)* |
| `attachment-download` | attachment URLs rendered from the subscription and the entity | DNS lookups; outbound `https` to allowlisted hosts; temporary files | reachable from entity data when the subscription defines attachments | **yes** | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| `subscription-management` | the FIWARE tab, the subscription form and its preview, publish, unpublish, synchronize and copy actions, the REST API, the registration callback | database writes; outbound calls to the chosen broker | reachable by a user with the *Manage Subscriptions* permission in a project with the module enabled | **yes** | *(documented, doc/api.md, opening section)* |
| `broker-connections` | Administration, FIWARE Connections; the shared broker HTTP client | database writes; every server-side broker call goes through its HTTP client | the forms are reachable by administrators only; the client is reachable from every component that calls a broker | **yes** | *(documented, `app/controllers/broker_connections_controller.rb` class comment)* |
| `issue-emission` | issue create, update and delete callbacks; project deletion; `GET /fiware/task-context.jsonld`; `GET /fiware/issues/:id/entity` | outbound calls to mapped brokers | reachable by any user who can save an issue in a project that opted in; the context document is public | **yes** | *(documented, doc/issue_emission.md, Enabling emission)* |
| `federation-view` | `GET /fiware/issues/:id/federation`; sibling lookups when an issue is created | outbound queries to the subscription's broker; the Rails cache | reachable by any user who can see an issue that came from a broker | **yes** | *(documented, `app/controllers/federation_controller.rb` class comment)* |

## 1.3 Out of scope (explicit non-goals)

- **`redmine-core`**: Redmine itself: sign-in, sessions, API keys, CSRF checks, roles and workflow, issue saving, wiki rendering, attachment storage, mail. A flaw there goes to Redmine. *(documented, README.md, Requirements)*
- **`redmine-gtt`**: The `redmine_gtt` plugin: geometry storage, GeoJSON conversion and the map. A flaw there goes to that project. *(documented, README.md, Requirements)*
- **`context-broker`**: The broker and its access rules, including who may read or write entities and subscriptions on it. *(maintainer, 2026-12)*
- **`maintenance-scripts`**: The scripts in `doc/scripts`: helpers an operator runs by hand with their own token, and a fake broker and seed data for release checks. *(documented, doc/broker_scripts.md, opening section)*
- **`tests-and-ci`**: The test suites and the GitHub workflows. They are not installed features. *(maintainer, 2026-12)*

## 1.4 Trust boundaries and data flow

Four kinds of input cross into the plugin. A broker's notification is trusted
as a message only after its webhook secret matched; the entities inside stay
untrusted *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)*. A browser or API request is
trusted for exactly what Redmine grants that user *(documented, doc/api.md, opening section)*.
An answer from a broker is data from other organizations and is checked before
it becomes a link *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` safe_url comment)*. A downloaded attachment is checked for
source, address, type and size *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)*.

| Component | Boundary crossed | Provenance |
| --- | --- | --- |
| `notification-endpoint` | broker or anyone on the network to Redmine: nothing is trusted before the webhook secret matches | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| `notification-processing` | entity author to Redmine issue: the message is authenticated, its content is not | *(maintainer, 2026-12)* |
| `attachment-download` | Redmine to a remote file host: source, address, type and size are checked | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| `subscription-management` | signed-in user to subscription: Redmine permissions decide | *(documented, doc/api.md, opening section)* |
| `broker-connections` | administrator to stored broker token: the token enters and is not shown again | *(documented, doc/project_settings.md, The FIWARE tab)* |
| `issue-emission` | Redmine to broker: issue data leaves only after the operator and the project opted in | *(documented, doc/issue_emission.md, Enabling emission)* |
| `federation-view` | other organizations to an issue reader: links are checked and text is escaped | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` safe_url comment)* |

```mermaid
flowchart LR
  author[Entity author] --> broker[Context broker]
  other[Other organization] --> broker
  broker -- notification with webhook secret --> endpoint[notification-endpoint]
  endpoint --> processing[notification-processing]
  processing --> download[attachment-download]
  download -- https, allowlisted hosts --> files[File host]
  processing --> redmine[(Redmine issues)]
  manager[Subscription manager] --> subs[subscription-management]
  admin[Administrator] --> conn[broker-connections]
  subs --> conn
  conn -- broker token --> broker
  redmine --> emission[issue-emission]
  emission -- mapped fields --> broker
  reader[Issue reader] --> view[federation-view]
  view -- query --> broker
```

## 1.5 Assumptions about the environment

- **Runtime**: Redmine 6.0 or higher with the Rails and Ruby versions it
  supports, PostgreSQL with PostGIS *(documented, README.md, Requirements)*.
- **Several processes**: Redmine may run several processes and threads. Two
  notifications can be handled at the same time *(maintainer, 2026-12)*.
- **Reachability**: the broker can reach Redmine at its configured host name
  *(documented, doc/subscription_template.md, Publishing)*.

What the plugin does to its host:

| Effect | Stance | Components | Conditions | Provenance |
| --- | --- | --- | --- | --- |
| `child-processes` | absent | all | no `system`, `spawn`, `exec`, backticks, `Open3` or `IO.popen` in the shipped Ruby | *(maintainer, 2026-12)* |
| `x-dynamic-code` | absent | all | no string is evaluated as code; `class_eval` is used only with fixed blocks that extend Redmine models at boot | *(maintainer, 2026-12)* |
| `environment-variables` | absent | all | the shipped Ruby reads no environment variable | *(maintainer, 2026-12)* |
| `network-sockets` | conditional | `attachment-download`, `subscription-management`, `broker-connections`, `issue-emission`, `federation-view` | outbound HTTP to configured brokers, and `https` downloads from allowlisted hosts; nothing listens on a port of its own | *(maintainer, 2026-12)* |
| `filesystem` | conditional | `attachment-download` | a download is streamed to a temporary file before Redmine stores it as an attachment; no other file is written by the plugin | *(maintainer, 2026-12)* |
| `process-global-state` | present | `notification-endpoint`, `notification-processing`, `issue-emission`, `federation-view` | the current user is set for the length of a notification request, a thread-local flag stops echo emission, a database lock is held while an entity is handled, and sibling lookups are cached for 60 seconds | *(documented, `lib/redmine_gtt_fiware/emitter.rb` suppress comment)* |
| `logging` | present | all | failures are logged with issue numbers, entity ids, attachment URLs, connection names and error answers of a broker, in full when publishing | *(maintainer, 2026-12)* |

## 1.6 Build-time and configuration variants

The plugin has no build variants. These settings change what the model claims.

| Setting | Default | Security-relevant? | Stance | Affects | Note | Provenance |
| --- | --- | --- | --- | --- | --- | --- |
| Redmine REST web service | off in a fresh Redmine | yes | supported | `subscription-management-permission` (preserves) | needed for the REST API and API keys; the same permission applies | *(documented, doc/api.md, opening section)* |
| Project module *GTT FIWARE* | off | yes | supported | `subscription-management-permission` (preserves), `acts-as-configured-member` (preserves) | shows the FIWARE tab and makes the permission effective; without it notifications are refused | *(documented, doc/project_settings.md, Modules; `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| Project module *GTT FIWARE Issue Emission* | off | yes | supported | `emission-is-opt-in` (preserves) | the project-level decision to share issues; switching it off leaves what was published on the broker | *(documented, doc/project_settings.md, Modules; doc/issue_emission.md, Enabling emission)* |
| Role permission *Manage Subscriptions* | granted to no role | yes | supported | `subscription-management-permission` (preserves) | whoever holds it configures what is created in the project and as whom | *(documented, doc/subscription_template.md, Issue details)* |
| Instance identifier | blank (emission off) | yes | supported | `emission-is-opt-in` (preserves) | part of every emitted id; keep it stable | *(documented, doc/plugin_settings.md, Issue Emission)* |
| Tracker mapping and its field checkboxes, per connection | none; every optional field off | yes | supported | `only-enabled-fields-published` (preserves) | decides which trackers and fields are published | *(documented, doc/issue_emission.md, What is published)* |
| Authentication mode: *Stored*, *Relayed* or *Browser* | *Stored* | yes | supported | `stored-token-not-shown` (preserves), `token-only-in-stored-mode` (preserves), `stored-token-only-for-own-subscriptions` (preserves) | decides where the broker token comes from; saving another mode removes a stored token | *(documented, doc/broker_connections.md, Fields)* |
| Redmine `database_cipher_key` in `configuration.yml` | unset in a fresh Redmine | yes | supported | `token-encrypted-with-cipher-key` (voids) | without it Redmine stores the token as plain text | *(documented, `app/models/broker_connection.rb` class comment)* |
| Additional allowed attachment hosts | none; the broker host is always allowed | yes | supported | `attachment-host-allowlist` (narrows) | every host listed becomes a download source | *(documented, doc/plugin_settings.md, Notification Attachment Downloads)* |
| Allowed attachment content types | images, PDF, plain text, CSV, JSON | yes | supported | `attachment-type-and-size-limit` (narrows) | wildcards such as `image/*` are accepted | *(documented, doc/plugin_settings.md, Notification Attachment Downloads)* |
| Redmine's maximum attachment size | 5 MB in a fresh Redmine | yes | supported | `attachment-type-and-size-limit` (narrows) | with 0 the plugin stops at 25 MB, and Redmine then refuses the file | *(maintainer, 2026-12)* |
| Redmine host name and protocol | `localhost:3000`, `http` | yes | supported | `stored-token-only-for-own-subscriptions` (narrows) | callback URLs and the context document are built from it; with a stored token and a broker that hides the webhook secret, *Unpublish* and *Synchronize* work only while they are filled in and unchanged | *(documented, doc/subscription_template.md, Publishing and Subscription options)* |
| A broker URL with `http` | allowed | yes | supported | no claimed property | tokens and issue data then travel in clear | *(maintainer, 2026-12)* |

## 1.7 Assumptions about inputs

"None" in the fifth column means the plugin handles the value itself, under
the named property.

| Entry point | Input operand | Attacker-controllable? | Control kind | Caller must enforce | Provenance |
| --- | --- | --- | --- | --- | --- |
| POST notification (`notification-endpoint`) | subscription number in the path | **yes** | resource-name | none: no-subscription-existence-leak | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| POST notification (`notification-endpoint`) | webhook secret header | **yes** | x-identity | none: webhook-secret-required | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| POST notification (`notification-endpoint`) | body size and rate | **yes** | size, rate | limit body size and request rate in front of Redmine (`limit-requests-at-the-edge`) | *(maintainer, 2026-12)* |
| notified entity (`notification-processing`) | entity id and type | **yes** | data | none: templates-are-data | *(maintainer, 2026-12)* |
| notified entity (`notification-processing`) | attribute values used in text templates | **yes** | data, size | treat text in issues created from a broker as written by a stranger (`treat-entity-text-as-untrusted`) | *(maintainer, 2026-12)* |
| notified entity (`notification-processing`) | location value | **yes** | data, object-topology | run a supported release of `redmine_gtt`, which converts the geometry (`keep-redmine-gtt-current`) | *(maintainer, 2026-12)* |
| notified entity (`notification-processing`) | refersTo, progress and statusLabel in a federation watch | **yes** | data | treat text in issues created from a broker as written by a stranger (`treat-entity-text-as-untrusted`) | *(maintainer, 2026-12)* |
| notified entity (`notification-processing`) | attribute values used in custom fields | **yes** | data | none: acts-as-configured-member | *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` apply_custom_field_values comment)* |
| attachment specification (`attachment-download`) | attachment URL | **yes** | resource-name | none: attachment-host-allowlist | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| attachment specification (`attachment-download`) | DNS answer for the host | **yes** | resource-name | none: attachment-address-check | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| attachment specification (`attachment-download`) | response body and content type | **yes** | data, size | none: attachment-type-and-size-limit | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| attachment specification (`attachment-download`) | file name and description | **yes** | data, resource-name | treat text in issues created from a broker as written by a stranger (`treat-entity-text-as-untrusted`) | *(maintainer, 2026-12)* |
| attachment specification (`attachment-download`) | allowed hosts and content types | no (trusted) | resource-name | list only hosts whose content you accept in Redmine (`list-only-hosts-you-trust`) | *(documented, doc/plugin_settings.md, Notification Attachment Downloads)* |
| subscription form and REST API (`subscription-management`) | project and subscription ids | **yes** | resource-name | none: subscription-management-permission | *(documented, doc/api.md, opening section)* |
| subscription form and REST API (`subscription-management`) | member, category, version and tracker ids | **yes** | resource-name | none: associations-stay-in-project | *(documented, `app/models/subscription_template.rb` associations_must_belong_to_project comment)* |
| subscription form and REST API (`subscription-management`) | text and geometry templates | **yes** | data | none: templates-are-data | *(maintainer, 2026-12)* |
| subscription form and REST API (`subscription-management`) | id of the broker subscription | **yes** | resource-name | none: subscription-id-stays-in-its-url, stored-token-only-for-own-subscriptions | *(documented, `app/models/subscription_template.rb` SUBSCRIPTION_ID_PATTERN comment)* |
| subscription form and REST API (`subscription-management`) | values shown in the copied curl command | **yes** | data | none: copied-command-quoted | *(documented, `app/views/subscription_templates/copy.js.erb` shellQuote comment)* |
| subscription form and REST API (`subscription-management`) | broker token typed for one request | no (trusted) | x-identity | serve Redmine over https, because a relayed token passes through it (`serve-redmine-over-https`) | *(maintainer, 2026-12)* |
| subscription form and REST API (`subscription-management`) | choice of connection and member | no (trusted) | x-identity | grant *Manage Subscriptions* only to people you trust with the connections and the members of the project (`grant-subscription-management-deliberately`) | *(maintainer, 2026-12)* |
| registration callback (`subscription-management`) | API key | **yes** | x-identity | none: subscription-management-permission | *(documented, `config/routes.rb` registration comment)* |
| registration callback (`subscription-management`) | id of the broker subscription | **yes** | resource-name | none: subscription-id-stays-in-its-url, stored-token-only-for-own-subscriptions | *(documented, `app/models/subscription_template.rb` SUBSCRIPTION_ID_PATTERN comment)* |
| sample entity for the preview (`subscription-management`) | entity type typed in the form | **yes** | data | none: subscription-management-permission | *(documented, `app/controllers/subscription_templates_controller.rb` preview comment)* |
| sample entity for the preview (`subscription-management`) | entity returned by the broker | **yes** | data, size | configure only brokers you trust to answer in reasonable size and time (`choose-brokers-you-trust`) | *(maintainer, 2026-12)* |
| connection form (`broker-connections`) | broker URL, tenant, header name, throttling | no (trusted) | resource-name, data | configure only brokers you trust to answer in reasonable size and time (`choose-brokers-you-trust`) | *(maintainer, 2026-12)* |
| connection form (`broker-connections`) | broker token | no (trusted) | x-identity | set `database_cipher_key` before storing a token (`set-the-cipher-key`) | *(documented, `app/models/broker_connection.rb` class comment)* |
| issue save (`issue-emission`) | issue field values | **yes** | data | none: only-enabled-fields-published | *(documented, doc/issue_emission.md, What is published)* |
| issue save (`issue-emission`) | private flag | **yes** | x-policy | none: private-issue-not-sent | *(documented, doc/issue_emission.md, Enabling emission)* |
| issue save (`issue-emission`) | project and tracker of the issue, and its deletion | **yes** | x-policy | none: withdrawn-when-no-longer-published | *(documented, doc/issue_emission.md, Enabling emission)* |
| issue save (`issue-emission`) | tracker mapping and instance identifier | no (trusted) | x-policy | map only trackers and fields that everyone with access to the broker may read (`map-only-what-may-be-shared`) | *(documented, doc/issue_emission.md, Enabling emission)* |
| GET issue entity (`issue-emission`) | issue id | **yes** | resource-name | none: entity-needs-issue-visibility | *(documented, doc/issue_emission.md, Issues as NGSI-LD on demand)* |
| GET context document (`issue-emission`) | request without parameters | **yes** | rate | limit body size and request rate in front of Redmine (`limit-requests-at-the-edge`) | *(maintainer, 2026-12)* |
| GET federation panel (`federation-view`) | issue id | **yes** | resource-name | none: panel-needs-issue-visibility | *(documented, `app/controllers/federation_controller.rb` find_issue comment)* |
| GET federation panel (`federation-view`) | entity id stored on the issue | **yes** | data | none: entity-id-cannot-alter-query | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` QUERYABLE_URN_PATTERN comment)* |
| GET federation panel (`federation-view`) | entities of other organizations | **yes** | data | none: broker-links-are-http | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` safe_url comment)* |

### Contract dimensions

`x-outbound-requests` is this model's own dimension: which addresses a
component may be made to call.

| Component | Dimension | Status | Conditions / boundary | Routes to | Provenance |
| --- | --- | --- | --- | --- | --- |
| `notification-endpoint` | `numeric-domain` | not-applicable | the only number is a record id | none | *(maintainer, 2026-12)* |
| `notification-endpoint` | `failure-atomicity` | claimed | entities of one notification | §1.11 `one-entity-does-not-stop-others` | *(documented, `app/controllers/subscription_issues_controller.rb` process_entity comment)* |
| `notification-endpoint` | `recursive-cyclic-topology` | disclaimed | nesting is limited only by the JSON parser | §1.12 `notification-size-limit` | *(maintainer, 2026-12)* |
| `notification-endpoint` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `notification-endpoint` | `serialization-reconstruction` | not-applicable | the body is parsed as plain JSON data | none | *(maintainer, 2026-12)* |
| `notification-endpoint` | `reference-lifecycle` | disclaimed | deliveries that arrive after the subscription changed | §1.12 `status-check-on-delivery` | *(maintainer, 2026-12)* |
| `notification-endpoint` | `concurrency-reentrancy` | not-applicable | the endpoint keeps no state; see `notification-processing` | none | *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` with_entity_lock comment)* |
| `notification-endpoint` | `resource-complexity` | disclaimed | size, entity count | §1.12 `notification-size-limit` | *(maintainer, 2026-12)* |
| `notification-endpoint` | `x-outbound-requests` | not-applicable | makes no outbound call itself | none | *(maintainer, 2026-12)* |
| `notification-processing` | `numeric-domain` | disclaimed | numbers are rendered as text; Redmine validates typed fields | §1.12 `number-range-checks` | *(maintainer, 2026-12)* |
| `notification-processing` | `failure-atomicity` | claimed | each entity on its own; a batch is not one transaction | §1.11 `one-entity-does-not-stop-others` | *(documented, `app/controllers/subscription_issues_controller.rb` process_entity comment)* |
| `notification-processing` | `recursive-cyclic-topology` | disclaimed | nesting is limited only by the JSON parser | §1.12 `notification-size-limit` | *(maintainer, 2026-12)* |
| `notification-processing` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `notification-processing` | `serialization-reconstruction` | claimed | templates and values are data | §1.11 `templates-are-data` | *(maintainer, 2026-12)* |
| `notification-processing` | `reference-lifecycle` | claimed | the member, its user and the module are checked for each notification; the issue: `updates-need-a-visible-issue` | §1.11 `acts-as-configured-member` | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| `notification-processing` | `concurrency-reentrancy` | claimed | threshold above 0; an issue edited during an update: `updates-need-a-visible-issue` | §1.11 `one-issue-inside-the-window` | *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` with_entity_lock comment)* |
| `notification-processing` | `resource-complexity` | disclaimed | entity count, text length | §1.12 `notification-size-limit` | *(maintainer, 2026-12)* |
| `notification-processing` | `x-outbound-requests` | not-applicable | outbound calls belong to the two components it calls | none | *(maintainer, 2026-12)* |
| `attachment-download` | `numeric-domain` | not-applicable | no numeric input besides the length header | none | *(maintainer, 2026-12)* |
| `attachment-download` | `failure-atomicity` | disclaimed | a failed file is skipped and the issue is saved | §1.12 `complete-processing-report` | *(maintainer, 2026-12)* |
| `attachment-download` | `recursive-cyclic-topology` | not-applicable | no nested input | none | *(maintainer, 2026-12)* |
| `attachment-download` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `attachment-download` | `serialization-reconstruction` | not-applicable | the file is stored, not parsed | none | *(maintainer, 2026-12)* |
| `attachment-download` | `reference-lifecycle` | not-applicable | temporary file only | none | *(maintainer, 2026-12)* |
| `attachment-download` | `concurrency-reentrancy` | not-applicable | no shared state | none | *(maintainer, 2026-12)* |
| `attachment-download` | `resource-complexity` | claimed | per file | §1.11 `attachment-type-and-size-limit` | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| `attachment-download` | `x-outbound-requests` | claimed | every download | §1.11 `attachment-address-check` | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| `subscription-management` | `numeric-domain` | disclaimed | thresholds and throttling accept large values | §1.12 `number-range-checks` | *(maintainer, 2026-12)* |
| `subscription-management` | `failure-atomicity` | disclaimed | the broker call and the stored state are two steps | §1.12 `broker-kept-in-step` | *(maintainer, 2026-12)* |
| `subscription-management` | `recursive-cyclic-topology` | not-applicable | one level of settings | none | *(maintainer, 2026-12)* |
| `subscription-management` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `subscription-management` | `serialization-reconstruction` | claimed | stored templates | §1.11 `templates-are-data` | *(maintainer, 2026-12)* |
| `subscription-management` | `reference-lifecycle` | disclaimed | a published subscription that is edited or deleted | §1.12 `broker-kept-in-step` | *(maintainer, 2026-12)* |
| `subscription-management` | `concurrency-reentrancy` | disclaimed | two people publishing at the same moment | §1.12 `simultaneous-changes` | *(maintainer, 2026-12)* |
| `subscription-management` | `resource-complexity` | disclaimed | broker calls per user | §1.12 `replay-and-rate-limits` | *(maintainer, 2026-12)* |
| `subscription-management` | `x-outbound-requests` | disclaimed | which broker a project may call | §1.12 `per-project-connections` | *(maintainer, 2026-12)* |
| `broker-connections` | `numeric-domain` | not-applicable | throttling is a checked whole number | none | *(maintainer, 2026-12)* |
| `broker-connections` | `failure-atomicity` | disclaimed | the connection and its tracker mappings are saved one after the other | §1.12 `broker-kept-in-step` | *(maintainer, 2026-12)* |
| `broker-connections` | `recursive-cyclic-topology` | not-applicable | no nested input | none | *(maintainer, 2026-12)* |
| `broker-connections` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `broker-connections` | `serialization-reconstruction` | not-applicable | plain columns | none | *(maintainer, 2026-12)* |
| `broker-connections` | `reference-lifecycle` | not-applicable | a connection in use by a subscription cannot be deleted | none | *(maintainer, 2026-12)* |
| `broker-connections` | `concurrency-reentrancy` | not-applicable | no shared state between calls | none | *(maintainer, 2026-12)* |
| `broker-connections` | `resource-complexity` | claimed | per call | §1.11 `broker-call-timeouts` | *(documented, `lib/redmine_gtt_fiware/broker_http.rb` OPEN_TIMEOUT comment)* |
| `broker-connections` | `x-outbound-requests` | disclaimed | broker URL | §1.12 `broker-address-restrictions` | *(maintainer, 2026-12)* |
| `issue-emission` | `numeric-domain` | not-applicable | numbers are formatted, not computed on | none | *(documented, doc/issue_emission.md, What is published)* |
| `issue-emission` | `failure-atomicity` | disclaimed | per issue and broker | §1.12 `emission-delivery` | *(maintainer, 2026-12)* |
| `issue-emission` | `recursive-cyclic-topology` | not-applicable | a parent is published as a reference, not nested | none | *(documented, doc/issue_emission.md, What is published)* |
| `issue-emission` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `issue-emission` | `serialization-reconstruction` | not-applicable | writes JSON-LD and does not rebuild objects | none | *(maintainer, 2026-12)* |
| `issue-emission` | `reference-lifecycle` | claimed | an entity is removed when its issue is no longer published | §1.11 `withdrawn-when-no-longer-published` | *(documented, doc/issue_emission.md, Enabling emission)* |
| `issue-emission` | `concurrency-reentrancy` | disclaimed | two saves of one issue at the same moment | §1.12 `simultaneous-changes` | *(maintainer, 2026-12)* |
| `issue-emission` | `resource-complexity` | claimed | per call | §1.11 `broker-call-timeouts` | *(documented, `lib/redmine_gtt_fiware/broker_http.rb` OPEN_TIMEOUT comment)* |
| `issue-emission` | `x-outbound-requests` | claimed | only mapped connections are called | §1.11 `emission-is-opt-in` | *(documented, doc/issue_emission.md, Enabling emission)* |
| `federation-view` | `numeric-domain` | not-applicable | no numeric input | none | *(maintainer, 2026-12)* |
| `federation-view` | `failure-atomicity` | not-applicable | read-only | none | *(maintainer, 2026-12)* |
| `federation-view` | `recursive-cyclic-topology` | not-applicable | flat values only | none | *(maintainer, 2026-12)* |
| `federation-view` | `callback-execution` | not-applicable | accepts no code or callback | none | *(maintainer, 2026-12)* |
| `federation-view` | `serialization-reconstruction` | not-applicable | values are read from plain JSON | none | *(maintainer, 2026-12)* |
| `federation-view` | `reference-lifecycle` | not-applicable | a lookup is cached for 60 seconds | none | *(maintainer, 2026-12)* |
| `federation-view` | `concurrency-reentrancy` | not-applicable | no shared state besides the cache | none | *(maintainer, 2026-12)* |
| `federation-view` | `resource-complexity` | claimed | per call | §1.11 `broker-call-timeouts` | *(documented, `lib/redmine_gtt_fiware/broker_http.rb` OPEN_TIMEOUT comment)* |
| `federation-view` | `x-outbound-requests` | claimed | query text | §1.11 `entity-id-cannot-alter-query` | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` QUERYABLE_URN_PATTERN comment)* |

## 1.8 Assumptions about outputs

| Output channel | Component | Taint | Holds | Downstream must not assume | Provenance |
| --- | --- | --- | --- | --- | --- |
| issues, notes and custom field values | `notification-processing` | same-as-input | the author is the configured member (`acts-as-configured-member`) | that the text or the location is true, or safe outside Redmine's own rendering | *(maintainer, 2026-12)* |
| attachments | `attachment-download` | constrained | type and size are within the limits (`attachment-type-and-size-limit`) | that a file is harmless or that its type label is honest | *(maintainer, 2026-12)* |
| notification answer | `notification-endpoint` | constrained | a refused request learns nothing about the subscription (`no-subscription-existence-leak`) | that a 200 means every entity became an issue | *(maintainer, 2026-12)* |
| subscriptions sent to the broker | `subscription-management` | constrained | no claim | that the broker keeps the webhook secret from its other users | *(documented, doc/subscription_template.md, Publishing)* |
| broker requests with a token | `broker-connections` | constrained | no extra headers (`no-header-injection`) | that the connection is encrypted; that depends on the broker URL | *(maintainer, 2026-12)* |
| emitted entities | `issue-emission` | same-as-input | only configured fields (`only-enabled-fields-published`) | that text is safe to render | *(documented, doc/issue_emission.md, Enabling emission)* |
| context document | `issue-emission` | constrained | no issue data (`context-has-no-issue-data`) | that names in it are confidential | *(documented, `app/controllers/fiware_contexts_controller.rb` class comment)* |
| federation panel and sibling notes | `federation-view` | constrained | links are http or https (`broker-links-are-http`) | that the named organization wrote the entity | *(maintainer, 2026-12)* |
| log lines | `notification-processing` | same-as-input | no claim | that log lines are free of entity ids, URLs or broker text | *(maintainer, 2026-12)* |

## 1.9 Assumptions about dependencies

The plugin adds one Ruby gem, `deface`, and otherwise relies on what Redmine
and `redmine_gtt` bring *(documented, `Gemfile`)*. A dependency that breaks its own promise
while the plugin uses it correctly is `OUT-OF-MODEL: dependency-contract`.

| Dependency | Relied on for | Properties relied on | Provenance |
| --- | --- | --- | --- |
| `redmine-core` | sessions, API keys, CSRF checks, permissions, issue visibility, escaping and wiki rendering, attachment storage, `Redmine::Ciphering` | `authentication`, `authorization`, `csrf-protection`, `issue-visibility`, `wiki-output-sanitization`, `attachment-storage`, `ciphering` | *(documented, README.md, Requirements)* |
| `redmine_gtt` | converting GeoJSON to a geometry and storing it | `geojson-conversion` | *(documented, README.md, Requirements)* |
| `deface` | inserting the plugin's parts into Redmine pages at boot | `view-overrides` | *(documented, `Gemfile`)* |
| `rgeo` | comparing a position with the project boundary | `geometry-predicates` | *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` fence_contains? comment)* |
| `postgresql-postgis` | storing issues and geometries, and locks between processes | `bound-parameters`, `transactions`, `advisory-locks` | *(documented, README.md, Requirements)* |
| `ruby-net-http-and-openssl` | HTTP requests and certificate checks | `tls-verification`, `connection-pinning` | *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)* |
| `context-broker-software` | keeping subscriptions and entities, and showing the webhook secret only in its own notifications and to callers whose token may read the subscription | `subscription-delivery`, `tenant-separation` | *(documented, doc/subscription_template.md, Subscription options and Publishing)* |

## 1.10 Adversary model

| Actor | In scope? | Capabilities held | Capabilities excluded | Goals | Provenance |
| --- | --- | --- | --- | --- | --- |
| Unauthenticated HTTP client | **yes** | any request to any route; reads the context document | knows no webhook secret and holds no Redmine account | create or change issues; learn about subscriptions; exhaust the service | *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)* |
| Entity author | **yes** | writes any value into an entity that a subscription watches, without a Redmine account | does not know the webhook secret; cannot change the subscription | inject content or links; make the server fetch an address; reach another issue | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` QUERYABLE_URN_PATTERN comment)* |
| Another organization on the same broker | **yes** | publishes work order entities that point at the same source entity | cannot change Redmine settings | misleading notes or links; suppress the creation of an issue | *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` safe_url comment)* |
| Signed-in user without *Manage Subscriptions* | **yes** | a session or API key; what Redmine grants | no subscription management | read or change subscriptions; read an issue they cannot see; learn a token | *(documented, doc/api.md, opening section)* |
| Subscription manager | **yes** | everything *Manage Subscriptions* allows in their own projects | not an administrator; no such permission in other projects | learn a stored token; act in a project where they hold no permission | *(maintainer, 2026-12)* |
| Redmine administrator | no (trusted) | settings, connections, mappings, roles | not applicable | not applicable | *(maintainer, 2026-12)* |
| Server or database operator | no (trusted) | files, database, keys, logs | not applicable | not applicable | *(maintainer, 2026-12)* |
| Broker operator | no (trusted) | reads and changes everything on the broker, including subscriptions and their webhook secrets | not applicable | not applicable | *(maintainer, 2026-12)* |

## 1.11 Security properties the project provides

Each property names its conditions, violation symptom, tier, what voids it
and its provenance. This list says what the project claims today. A report
about something no section covers is a `MODEL-GAP` and leads to a revision
(§1.16).

- **`webhook-secret-required`** (`notification-endpoint`): a notification is processed only when its header carries the webhook secret of the subscription named in the URL; a blank secret on either side never matches, and the comparison takes constant time (`app/models/subscription_template.rb:204`). *Violation symptom*: `x-auth-bypass`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)*
- **`no-subscription-existence-leak`** (`notification-endpoint`): a missing subscription and a wrong secret both answer the same 401, so the endpoint does not reveal which subscription numbers exist. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration; equal response time is not claimed (§1.12 `equal-response-time`). *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)*
- **`acts-as-configured-member`** (`notification-endpoint`, `notification-processing`): after the secret is accepted the request runs as the user behind the subscription's *Create issues as* member (`app/controllers/subscription_issues_controller.rb:151`); that user is the author, must be active and must hold *Add issues* in the project, the *GTT FIWARE* module must be enabled there, and custom field values are applied with their field permissions. *Violation symptom*: `x-privilege-escalation`. *Tier*: security-critical. *Voided by*: choosing an administrator as the member, which §1.14 advises against. *(documented, `app/controllers/subscription_issues_controller.rb` authenticate_webhook comment)*
- **`templates-are-data`** (`notification-processing`, `subscription-management`): a `${...}` placeholder is a lookup in the entity, replaced once; the plugin runs neither a template nor an entity value as code, and a placeholder inside an entity value is not expanded (`lib/redmine_gtt_fiware/template_renderer.rb:16`). *Violation symptom*: `x-code-injection`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(maintainer, 2026-12)*
- **`updates-need-a-visible-issue`** (`notification-processing`): a notification, also one of a federation watch, updates an existing issue only when the configured member can see it, or is its author and it is still in the project of the subscription (`lib/redmine_gtt_fiware/notification_processor.rb:129`); when somebody edits, moves or deletes the issue during the update, this is noticed and checked once more, and the update is given up when it changes again (`lib/redmine_gtt_fiware/notification_processor.rb:275`). The note about other organizations on a new issue follows the same rule. The check is about seeing the issue; the member needs no permission to edit it. *Violation symptom*: `x-privilege-escalation`. *Tier*: security-critical. *Voided by*: a role or membership that changes while the notification is processed; nothing in configuration. *(documented, doc/subscription_template.md, Issue details; doc/federation.md, Awareness when an issue is created and Status updates from other organizations; `lib/redmine_gtt_fiware/notification_processor.rb` updatable?, add_sibling_note and save_unchanged comments)*
- **`one-issue-inside-the-window`** (`notification-processing`): with a threshold above 0, and unless the subscription is a federation watch, notifications for one entity and subscription are handled one after the other, also when they arrive at the same moment, so they create one issue inside the threshold window (`lib/redmine_gtt_fiware/notification_processor.rb:97`). *Violation symptom*: `x-duplicate-issue`. *Tier*: correctness-only. *Voided by*: a threshold of 0; a connection pooler in transaction mode, because the lock belongs to the database session; the first issue being moved, deleted or hidden from the member. *(documented, `lib/redmine_gtt_fiware/notification_processor.rb` with_entity_lock comment)*
- **`one-entity-does-not-stop-others`** (`notification-endpoint`, `notification-processing`): once the body was read as valid JSON, an entity that raises an error is logged and skipped, and the other entities of the same notification are still handled (`app/controllers/subscription_issues_controller.rb:81`). *Violation symptom*: `x-lost-entity`. *Tier*: correctness-only. *Voided by*: nothing in configuration; an entity without a usable id is dropped without a log line. *(documented, `app/controllers/subscription_issues_controller.rb` process_entity comment)*
- **`attachment-host-allowlist`** (`attachment-download`): a file is downloaded only over `https` and only from the broker's host or a host an administrator listed; redirects are not followed. *Violation symptom*: `x-ssrf`. *Tier*: security-critical. *Voided by*: a listed host that serves content for others. *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)*
- **`attachment-address-check`** (`attachment-download`): every address the host resolves to is checked before connecting, addresses recognised as non-public are refused (`lib/redmine_gtt_fiware/attachment_fetcher.rb:143`), and the connection is pinned to the checked address. *Violation symptom*: `x-ssrf`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)*
- **`attachment-type-and-size-limit`** (`attachment-download`): the answer's content type must be on the allowed list, and the download stops once it passes Redmine's attachment size limit, or 25 MB when that setting is 0. Threshold: that size for each file; the number of files is the number the subscription defines. *Violation symptom*: `unbounded-allocation`. *Tier*: security-critical. *Voided by*: wider settings for either limit (`lib/redmine_gtt_fiware/attachment_fetcher.rb:84`, §1.6). *(documented, `lib/redmine_gtt_fiware/attachment_fetcher.rb` class comment)*
- **`subscription-management-permission`** (`subscription-management`): listing, reading, changing, previewing, publishing and deleting subscriptions, in the browser and over the REST API, needs *Manage Subscriptions* in the project and the module enabled there; the registration callback checks the same permission for the user its API key belongs to. *Violation symptom*: `x-auth-bypass`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/api.md, opening section)*
- **`associations-stay-in-project`** (`subscription-management`): a subscription can only name a member and an issue category of its own project, a version shared with it and, when the tracker is chosen, a tracker the project uses (`app/models/subscription_template.rb:364`). *Violation symptom*: `x-cross-project-reference`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `app/models/subscription_template.rb` associations_must_belong_to_project comment)*
- **`stored-token-only-for-own-subscriptions`** (`subscription-management`): with a token stored on the connection, *Unpublish* and *Synchronize* read the subscription from the broker first and go on only when it was published from this template; the webhook secret decides, or, when the broker does not show the secret and the Redmine host name setting is filled in, the callback URL (`lib/redmine_gtt_fiware/subscription_request.rb:49`). Both actions still tell whether an id exists on the broker. *Violation symptom*: `x-cross-project-reference`. *Tier*: security-critical. *Voided by*: a second Redmine that runs on a copy of this database; a subscription whose secret the broker does not show, or that has none, when another Redmine published it with the same callback URL (same host name and protocol, same template number). *(documented, doc/subscription_template.md, Subscription options; `lib/redmine_gtt_fiware/subscription_request.rb` created_for_template? comment; `lib/redmine_gtt_fiware/subscription_sync.rb` call comment)*
- **`subscription-id-stays-in-its-url`** (`subscription-management`): an id of a broker subscription is stored only when it consists of characters that stay inside one segment of a URL path, and when no other subscription in this Redmine holds it (`app/models/subscription_template.rb:105`). *Violation symptom*: `x-cross-project-reference`. *Tier*: security-critical. *Voided by*: two requests that store the same id at the same moment; ids stored by version 3.4.0 or earlier, which are checked only when they change. *(documented, `app/models/subscription_template.rb` SUBSCRIPTION_ID_PATTERN comment)*
- **`copied-command-quoted`** (`subscription-management`): every value in the copied curl command is quoted for a POSIX shell, so a value cannot add a command (`app/views/subscription_templates/copy.js.erb:7`). *Violation symptom*: `x-command-injection`. *Tier*: security-critical. *Voided by*: pasting it into a shell with other quoting rules, such as the Windows command prompt. *(documented, `app/views/subscription_templates/copy.js.erb` shellQuote comment)*
- **`state-changes-use-post`** (`subscription-management`, `broker-connections`): every action that changes state is a POST, PATCH, PUT or DELETE route covered by Redmine's CSRF check for browser sessions; the two JSON callbacks accept no browser session as proof. *Violation symptom*: `x-csrf`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `config/routes.rb` route comments)*
- **`subscription-values-escaped`** (`subscription-management`): subscription and connection values are escaped inside the JavaScript answers of the publish, unpublish and copy actions, so they cannot run script in the browser of another subscription manager. *Violation symptom*: `xss`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, commit `5632be5` message)*
- **`connections-admin-only`** (`broker-connections`): only an administrator can open the connection pages or create, change or delete a connection (`app/controllers/broker_connections_controller.rb:12`), and connections are not part of the REST API; subscription managers see the names, standards and authentication modes of connections and the broker URLs their project uses. *Violation symptom*: `x-auth-bypass`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/api.md, opening section)*
- **`stored-token-not-shown`** (`broker-connections`, `subscription-management`): a stored broker token is never sent back to a browser: the connection form leaves the field empty (`app/views/broker_connections/_form.html.erb:34`) and the copied command shows `<token>` instead. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration; *Relayed* and *Browser* tokens are typed in the browser by design. *(documented, doc/project_settings.md, The FIWARE tab; `app/controllers/broker_connections_controller.rb` broker_connection_params comment)*
- **`token-only-in-stored-mode`** (`broker-connections`, `issue-emission`, `federation-view`): calls that no user starts, such as emission and federation queries, use a token only when the connection is in *Stored* mode (`app/models/broker_connection.rb:93`), and saving a connection in another mode removes the stored token. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/broker_connections.md, Fields)*
- **`token-encrypted-with-cipher-key`** (`broker-connections`): a stored token is encrypted in the database with Redmine's own ciphering when `database_cipher_key` is set (`app/models/broker_connection.rb:76`). *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: an unset `database_cipher_key` (§1.12 `encryption-without-cipher-key`). *(documented, `app/models/broker_connection.rb` class comment)*
- **`no-header-injection`** (`broker-connections`): the tenant, the service path and the token header name accept only the characters their standards allow, so a connection cannot add extra headers to a broker request. *Violation symptom*: `x-header-injection`. *Tier*: correctness-only. *Voided by*: nothing in configuration. *(documented, `app/models/broker_connection.rb` HEADER_NAME_PATTERN comment)*
- **`broker-call-timeouts`** (`broker-connections`, `issue-emission`, `federation-view`): a broker call gives up after 5 seconds to connect or 10 seconds without data (`lib/redmine_gtt_fiware/broker_http.rb:45`). Threshold: those two numbers for each attempt, and a read or delete may be tried twice; the total time of a slow answer is not bounded. *Violation symptom*: `hang`. *Tier*: correctness-only. *Voided by*: nothing in configuration. *(documented, `lib/redmine_gtt_fiware/broker_http.rb` OPEN_TIMEOUT comment)*
- **`emission-is-opt-in`** (`issue-emission`): no issue is sent to a broker until an administrator set the instance identifier and mapped the tracker on an NGSI-LD connection, and the project enabled the emission module. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/issue_emission.md, Enabling emission)*
- **`private-issue-not-sent`** (`issue-emission`): saving a private issue never sends its content to a broker (`lib/redmine_gtt_fiware/emitter.rb:162`). Updating or deleting one sends only the request to delete its entity, which holds the instance identifier and the issue number. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/issue_emission.md, Enabling emission)*
- **`withdrawn-when-no-longer-published`** (`issue-emission`): when a published issue becomes private, moves to a project or tracker that is not published on a connection, or is deleted, alone or with its project, the plugin asks the broker to delete its entity (`lib/redmine_gtt_fiware/emitter.rb:83`). *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: a broker that cannot be reached or refuses, settings changed in between (both §1.12 `entities-left-on-the-broker`), and two saves of one issue at the same moment (§1.12 `simultaneous-changes`). *(documented, doc/issue_emission.md, Enabling emission)*
- **`only-enabled-fields-published`** (`issue-emission`): an emitted entity carries the always-published terms the documentation lists, plus only the optional fields and custom fields the tracker mapping switches on. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, doc/issue_emission.md, What is published)*
- **`entity-needs-issue-visibility`** (`issue-emission`): `GET /fiware/issues/:id/entity` answers 404 for an issue the caller cannot see, as for a missing one (`app/controllers/fiware_entities_controller.rb:40`). *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `test/functional/fiware_entities_controller_test.rb`, visibility test)*
- **`entity-respects-its-reader`** (`issue-emission`): the entity that `GET /fiware/issues/:id/entity` returns leaves out custom fields the caller may not see and a parent issue the caller cannot see (`lib/redmine_gtt_fiware/issue_entity.rb:174`). *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration; an entity sent to a broker follows the tracker mapping instead. *(documented, `lib/redmine_gtt_fiware/issue_entity.rb` viewer comment)*
- **`context-has-no-issue-data`** (`issue-emission`): the public context document contains only what an administrator configured for publication, never issue data. *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `app/controllers/fiware_contexts_controller.rb` class comment)*
- **`emission-failure-does-not-block`** (`issue-emission`): a broker that fails or refuses is logged and the issue is saved normally. *Violation symptom*: `crash`. *Tier*: correctness-only. *Voided by*: nothing in configuration. *(documented, doc/issue_emission.md, Enabling emission)*
- **`panel-needs-issue-visibility`** (`federation-view`): the panel answers 404 unless the caller can see the issue (`app/controllers/federation_controller.rb:32`). *Violation symptom*: `info-leak`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `app/controllers/federation_controller.rb` find_issue comment)*
- **`entity-id-cannot-alter-query`** (`federation-view`): an entity id is put into a broker query only when it contains characters that cannot end the quoted value or change the query (`lib/redmine_gtt_fiware/federation_siblings.rb:57`). *Violation symptom*: `x-query-injection`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` QUERYABLE_URN_PATTERN comment)*
- **`broker-links-are-http`** (`federation-view`): a link taken from another organization's entity is shown only when it is an `http` or `https` URL, and the panel escapes every other value. *Violation symptom*: `xss`. *Tier*: security-critical. *Voided by*: nothing in configuration. *(documented, `lib/redmine_gtt_fiware/federation_siblings.rb` safe_url comment)*

### Worked routing examples

De-identified from the backtest, to show the §1.1 algorithm in use.

| Reported | Sink | Attacker needs | Symptom | Routes to | Licensed by |
| --- | --- | --- | --- | --- | --- |
| A notification makes Redmine fetch a file from an internal address | attachment URL | write access to an entity | x-ssrf | `VALID` | `attachment-address-check` |
| An unknown caller creates an issue without the webhook secret | `POST /fiware/subscription_template/:id/notification` | network reach | x-auth-bypass | `VALID` | `webhook-secret-required` |
| The context document is readable without sign-in | `GET /fiware/task-context.jsonld` | network reach | info-leak | `KNOWN-NON-FINDING` **(closed)** | `public-context-document` via `context-names-confidentiality` |
| A flood of notifications slows Redmine down | `POST /fiware/subscription_template/:id/notification` | the webhook secret | x-availability | `BY-DESIGN: property-disclaimed` **(closed)** | `replay-and-rate-limits` |

## 1.12 Security properties the project does *not* provide

Tier is the worst impact of a report the disclaimer would close. "Stated"
means that the documentation or the maintainer names the limit, so the row can
close a report that matches it exactly.

| ID | The plugin does not provide | Components | Conditions / boundary | Tier | False friend? | Provenance |
| --- | --- | --- | --- | --- | --- | --- |
| `entity-authenticity` | Any proof that an entity is true, or of who wrote it. | `notification-processing`, `federation-view` | the secret shows that the message came through the subscription, not who wrote the entity; the authorship checks of `acts-as-configured-member` are not covered by this row | security-critical | yes: the webhook secret authenticates the channel, not the content | *(maintainer, 2026-12)* |
| `webhook-secret-hidden-from-managers-and-broker` | Hiding the webhook secret from the broker that must send it or from people who may manage the subscription. | `subscription-management`, `notification-endpoint` | the secret is included when publishing; other project members and other projects are not covered by this row | security-critical | no | *(maintainer, 2026-12)* |
| `replay-and-rate-limits` | Replay detection for notifications, or a rate limit on any route. | `notification-endpoint`, `subscription-management`, `issue-emission`, `federation-view` | stated | security-critical | yes: throttling is a request to the broker, not a limit the plugin enforces | *(maintainer, 2026-12)* |
| `notification-size-limit` | A limit on the size of a notification, on the number of entities in it, on its nesting, or on the length of rendered text. | `notification-endpoint`, `notification-processing` | stated; the web server in front sets the limit | security-critical | no | *(maintainer, 2026-12)* |
| `one-issue-per-entity` | One issue per entity. A notification outside the threshold window creates another issue, and a threshold of 0 creates one every time. | `notification-processing` | stated; a second issue inside the window is not covered by this row | correctness-only | no | *(documented, doc/subscription_template.md, Issue details)* |
| `entity-text-escaping` | Escaping or filtering of entity text before it is stored in a subject, description, note or custom field. | `notification-processing` | stated: Redmine escapes and formats it as it does text typed by a user | security-critical | no | *(maintainer, 2026-12)* |
| `per-project-connections` | Limits on which projects may use a connection. A user who manages subscriptions in any project can choose any connection. | `subscription-management`, `broker-connections` | stated; the token itself stays covered by `stored-token-not-shown`, and reading or removing a broker subscription that was not published from the template by `stored-token-only-for-own-subscriptions` | security-critical | yes: a subscription belongs to a project, a connection does not | *(maintainer, 2026-12)* |
| `limits-on-member-choice` | Limits on which project member a subscription manager may choose as the author. | `subscription-management` | stated; members of other projects stay covered by `associations-stay-in-project` | security-critical | no | *(maintainer, 2026-12)* |
| `encryption-without-cipher-key` | Encryption of a stored token when Redmine's `database_cipher_key` is unset. | `broker-connections` | stated: plain text is the fallback | security-critical | yes: the *Stored* mode reads as always encrypted | *(documented, `app/models/broker_connection.rb` class comment)* |
| `broker-address-restrictions` | Restrictions on where a broker URL may point. An administrator may name an internal address, because brokers often run on a private network. | `broker-connections` | stated; attachment downloads stay covered by `attachment-address-check` | security-critical | no | *(maintainer, 2026-12)* |
| `broker-answer-size-limit` | A limit on the size of a broker's answer. | `broker-connections`, `subscription-management`, `federation-view` | stated; attachment downloads stay covered by `attachment-type-and-size-limit` | security-critical | no | *(maintainer, 2026-12)* |
| `transport-security` | Confidentiality or integrity of notifications and broker calls made over plain `http`. | `notification-endpoint`, `broker-connections`, `issue-emission`, `federation-view` | stated; attachment downloads require `https` | security-critical | no | *(maintainer, 2026-12)* |
| `emission-delivery` | Automatic retry of a failed broker call. The failure is logged. | `issue-emission` | one failed call that creates or updates an entity; a failed removal belongs to `entities-left-on-the-broker` | correctness-only | no | *(maintainer, 2026-12)* |
| `entities-left-on-the-broker` | Removal of entities that were left on the broker: those of issues that were private, moved or deleted under version 3.4.0 or earlier; those whose removal failed; those of a project or tracker whose publishing was switched off; those of an archived project; and those published before the instance identifier or the connection was changed or deleted. | `issue-emission` | stated: the documentation gives a command for private issues, and the operator deletes the others on the broker; a failed removal is repeated only when a private issue is updated again | security-critical | yes: switching publishing off stops new data, it does not take back what was sent | *(documented, doc/issue_emission.md, Enabling emission)* |
| `confidentiality-on-the-broker` | Control over the broker's own access rules. | `issue-emission` | stated: other systems on the broker can read what is published; what the plugin publishes stays covered by §1.11 | security-critical | no | *(documented, doc/issue_emission.md, opening section)* |
| `assignee-anonymity` | Anonymity of a published assignee. The id is stable and points at one user. | `issue-emission` | stated: the id is published instead of the name, and only when switched on | correctness-only | yes: an id without a name is still personal data to anyone who can resolve it | *(documented, doc/issue_emission.md, What is published)* |
| `context-names-confidentiality` | Confidentiality of the subtype names, custom field terms, and the names of mapped trackers and published custom fields in the public context document. | `issue-emission` | stated: the document is public on purpose | correctness-only | no | *(documented, `app/controllers/fiware_contexts_controller.rb` class comment)* |
| `status-check-on-delivery` | A check of the stored status or expiry when a notification arrives. Both are sent to the broker when the subscription is published; a subscription set to inactive afterwards still creates issues while the broker keeps sending. | `notification-endpoint` | stated: a deleted subscription is refused, and the stored member, module and mapping decide | correctness-only | yes: the status looks like a switch for incoming notifications | *(maintainer, 2026-12)* |
| `complete-processing-report` | A full report of what was not processed. A 200 answer does not mean that every entity became an issue, and a file that could not be downloaded is skipped while the issue is saved. | `notification-endpoint`, `attachment-download` | stated: failures are in the log | correctness-only | no | *(maintainer, 2026-12)* |
| `number-range-checks` | Checks for unusual numbers beyond those of Redmine, for example very large values in thresholds or in typed custom fields. | `notification-processing`, `subscription-management` | stated: Redmine validates typed fields | correctness-only | no | *(maintainer, 2026-12)* |
| `broker-kept-in-step` | Changes on the broker when a published subscription is edited or deleted in Redmine, or saving a connection and its tracker mappings in one step. | `subscription-management`, `broker-connections` | stated: unpublish before deleting; after editing, unpublish and publish again | correctness-only | no | *(maintainer, 2026-12)* |
| `simultaneous-changes` | A fixed order when two people publish one subscription, or save one issue, at the same moment. The later call to reach the broker decides what is on it. | `subscription-management`, `issue-emission` | stated; simultaneous notifications stay covered by `one-issue-inside-the-window` | security-critical | no | *(maintainer, 2026-12)* |
| `equal-response-time` | Equal response time for an existing and a missing subscription or issue. | `notification-endpoint`, `issue-emission`, `federation-view` | stated | correctness-only | no | *(maintainer, 2026-12)* |

Well-known attack classes left to the integrator: **misleading content** in
issue text from a broker, **flooding** of the notification endpoint, and
**eavesdropping** on plain `http` connections *(maintainer, 2026-12)*.

## 1.13 Downstream responsibilities

What the operator, the administrators and the subscription managers must do:

- **Limit body size and request rate** in front of Redmine. (`limit-requests-at-the-edge`) *(maintainer, 2026-12)*
- **Use `https`** for Redmine and for every broker URL, and set the Redmine host name and protocol to the public address. (`serve-and-call-over-https`) *(maintainer, 2026-12)*
- **Set `database_cipher_key`** before storing a broker token. (`set-the-cipher-key`) *(documented, `app/models/broker_connection.rb` class comment)*
- **Grant *Manage Subscriptions* deliberately.** It decides what is created in the project, as which member, and through which connection. (`grant-subscription-management-deliberately`) *(maintainer, 2026-12)*
- **Use a dedicated user** with just the needed permissions for *Create issues as*, not an administrator. (`use-a-dedicated-member`) *(documented, doc/subscription_template.md, Issue details)*
- **Connect only to brokers you trust**, and give the token no more rights than the plugin needs. A stored token has to be able to read subscriptions. (`choose-brokers-you-trust`) *(maintainer, 2026-12)*
- **Map only trackers and fields that may be shared** with everyone who can read the broker. (`map-only-what-may-be-shared`) *(documented, doc/issue_emission.md, Enabling emission)*
- **Remove old entities from the broker** after an update from version 3.4.0 or earlier, and after switching publishing off or changing the instance identifier or a connection. The documentation of issue emission has a command for private issues. (`remove-entities-left-on-the-broker`) *(documented, doc/issue_emission.md, Enabling emission)*
- **List only hosts you trust** as additional attachment sources. (`list-only-hosts-you-trust`) *(documented, doc/plugin_settings.md, Notification Attachment Downloads)*
- **Treat issues created from a broker as written by a stranger**, also in anything that reads them from Redmine. (`treat-entity-text-as-untrusted`) *(maintainer, 2026-12)*
- **Keep Redmine and `redmine_gtt` up to date.** (`keep-redmine-gtt-current`) *(maintainer, 2026-12)*

## 1.14 Known misuse patterns

- **Choosing an administrator as *Create issues as*** (`administrator-as-issue-member`). Why it looks fine and is not: it always has the needed permissions, and so does every notification. Instead: a dedicated user with just the needed permissions *(documented, doc/subscription_template.md, Issue details)*.
- **Storing a token while `database_cipher_key` is unset** (`stored-token-without-cipher-key`). Why it looks fine and is not: the form accepts it, and the token is plain text in the database and its backups. Instead: set the key first *(documented, `app/models/broker_connection.rb` class comment)*.
- **Switching on *Assignee* or *Description* for a broker that others read** (`publishing-personal-fields`). Why it looks fine and is not: it is one checkbox, and everyone who can read the broker can then read it. Instead: publish only the fields the other side needs *(documented, doc/issue_emission.md, What is published)*.
- **Treating an issue from a notification as a confirmed fact** (`relying-on-an-entity-as-proof`). Why it looks fine and is not: it came through an authenticated channel, but anyone who can write the entity chose its values. Instead: check the source before acting on it *(maintainer, 2026-12)*.

## 1.15 Known non-findings (recurring false positives)

An exact match satisfies every field and the discharging claim.

| ID | Components | Symptom / attack class | What gets reported | Conditions for an exact match | Discharged by | Provenance |
| --- | --- | --- | --- | --- | --- | --- |
| `csrf-on-json-callbacks` | `subscription-management` | x-csrf | a scanner reports that CSRF protection is missing on the registration callback | the route is the JSON registration callback, which accepts an API key and no browser session | `state-changes-use-post` | *(documented, `config/routes.rb` registration comment)* |
| `public-context-document` | `issue-emission` | info-leak | `GET /fiware/task-context.jsonld` answers without sign-in | the answer holds only subtype names, custom field terms, and the names of mapped trackers and published custom fields | `context-names-confidentiality` | *(documented, `app/controllers/fiware_contexts_controller.rb` class comment)* |
| `placeholder-in-copied-command` | `subscription-management` | credential-leak | the copied command contains a token header | the value is the text `<token>` and not a real token | `stored-token-not-shown` | *(documented, doc/project_settings.md, The FIWARE tab)* |

## 1.16 Conditions that would change this model

- a new endpoint, a new kind of notification, or a new outbound call;
- a change to authentication modes, permissions or project modules;
- a new field or entity type that is published;
- a new major version of Redmine, or a change of the supported versions;
- a new open question in §1.18, or a decision that changes a claim;
- a report that fits no disposition in §1.17.

Bind the model again at each release *(maintainer, 2026-12)*. A pull request
that changes an entry point, a permission or an outbound call updates it.

## 1.17 Triage dispositions

| Disposition | Meaning | Licensed by |
| --- | --- | --- |
| `VALID` | Violates a claimed §1.11 property via an in-scope adversary and input. | §1.11, §1.7, §1.10 |
| `VALID-HARDENING` | No §1.11 property violated, but a §1.14 misuse is easy enough to harden. Private; maintainer discretion; usually no CVE. | §1.14 |
| `OUT-OF-MODEL: trusted-input` | Requires attacker control of an operand marked trusted in §1.7 (connections, mappings, plugin settings). | §1.7 |
| `OUT-OF-MODEL: adversary-not-in-scope` | Requires an excluded capability (administrator, server operator, broker operator). | §1.10 |
| `OUT-OF-MODEL: unsupported-component` | Lands in out-of-scope code: Redmine core, `redmine_gtt`, the broker, the maintenance scripts, tests and CI. | §1.3 |
| `OUT-OF-MODEL: non-default-build` | Requires a §1.6 configuration marked unsupported. Non-default alone is insufficient. | §1.6 |
| `OUT-OF-MODEL: dependency-contract` | Root cause is a dependency failing its own contract while the plugin uses it conformantly. Forward upstream. | §1.9 |
| `BY-DESIGN: property-disclaimed` | Concerns a property §1.12 explicitly does not provide. | §1.12 |
| `KNOWN-NON-FINDING` | Matches a §1.15 entry exactly. | §1.15 |
| `MODEL-GAP` | Fits none of the above; triggers §1.16. | §1.16 |

**Precedence, first matching rule wins.** Multiple failed preconditions do not
create a `MODEL-GAP`; this order resolves them.

1. Exact §1.15 known non-finding: `KNOWN-NON-FINDING`.
2. Out-of-scope §1.3 component: `OUT-OF-MODEL: unsupported-component`.
3. Unsupported §1.6 configuration: `OUT-OF-MODEL: non-default-build`.
4. Conformant use of a dependency that broke its own §1.9 contract:
   `OUT-OF-MODEL: dependency-contract`.
5. Requires control of a §1.7 trusted operand: `OUT-OF-MODEL: trusted-input`.
6. Requires an excluded §1.10 capability:
   `OUT-OF-MODEL: adversary-not-in-scope`.
7. Concerns a §1.12 disclaimed property: `BY-DESIGN: property-disclaimed`.
8. Violates a §1.11 claimed property: `VALID`; otherwise an easy-to-prevent
   §1.14 misuse may be `VALID-HARDENING`.
9. No unique supported conclusion: `MODEL-GAP`, triggering §1.16.

**Closure constraint, all statuses.** Any disposition that closes a report
against the reporter (`OUT-OF-MODEL: *`, `BY-DESIGN: *`, `KNOWN-NON-FINDING`)
must be licensed by a **documented** or **maintainer** claim.

- An **inferred** licensing claim only escalates, under either policy.
- This model declares the `strict` policy, so an **assumption** also escalates
  only. Under `relaxed` it could provisionally close a low-blast-radius route,
  citing the open question behind it and re-opening on challenge.
- **Security-critical floor (both policies).** An **assumption** never
  licenses `KNOWN-NON-FINDING`, a security-critical `property-disclaimed`, or
  `dependency-contract`.
- **Silence floor (both policies).** A §1.12 disclaimer whose Conditions cell
  says "absence-based" never closes a security-critical report, a
  `KNOWN-NON-FINDING` or a `dependency-contract` route, even when its tag is
  **documented**. A
  disclaimer that a maintainer confirms in answer to a question becomes a
  stated limit, and its Conditions cell then says so.
- `VALID` and `MODEL-GAP` are fail-safe and are not closes.

Record each outcome as `closed`, `provisional` or `escalated`. An escalated
finding keeps its disposition and goes to the maintainer; it is not a
`MODEL-GAP`.

## 1.18 Open questions for the maintainers

Not applicable: the maintainer accepted the proposed answers to all 12
questions of the draft in 2026-12. `doc/threat-model-questions.md` records the
questions and answers.

## 1.19 Machine-readable companions

`threat-model.yaml` beside this file is a schema-v2 index bound to the
SHA-256 of this prose, and `threat-model.json` is a flat export for
consumers of the plugin's report schema. If they disagree, the prose wins,
then the YAML. Both are generated again after every change of the prose.

The JSON schema has no label for `OUT-OF-MODEL: dependency-contract` and
does not carry the triage policy, so triage reads the prose or the YAML.

## Glossary

- **Threat model**: the written security contract between the plugin and the
  people who run it. It is not a list of bugs.
- **Broker**: a FIWARE context broker, which stores entities and notifies
  subscribers.
- **Webhook secret**: a random value per subscription that the broker sends
  back with each notification.
- **Emission**: publishing issues to a broker.
- **Triager**: whoever decides what an incoming report is.
- **Disposition**: the one outcome a report gets (§1.17).
- **Provenance tag**: who said so. Only **documented** and **maintainer**
  claims can close a report under this model's `strict` policy.
- **Disclaimed property**: something the plugin openly does not promise.
- **False friend**: a feature that looks like protection and is not.
- **Absence-based disclaimer**: a limit written down because nothing promises
  otherwise.
