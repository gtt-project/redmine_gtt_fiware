# Federation

Since version 3.1 the plugin lets organizations that share a context broker
see and react to each other's work. Two organizations work on the same problem
when their work order entities (type `Issue`, which is datamodels.jp's
`Task`, see [issue emission](issue_emission.md)) point at the same source
entity (the
`refersTo` relationship); everything below builds on that.

Federation requires [issue emission](issue_emission.md) to be configured,
including a public host name: entities emitted without one are not visible to
other organizations' queries.

## Awareness when an issue is created

Each subscription has a **Federation** policy (Subscription options):

- **Off** (default): no federation behaviour.
- **Annotate**: the issue is created as usual, and a note lists the other
  organizations that already have a work order for the same entity, with
  status and a link into their tracker. The note is left out when the issue was
  moved out of the member's reach in the meantime.
- **Suppress**: no issue is created while another organization has an *open*
  work order for the entity. The suppression is logged; nothing appears in the
  tracker.

## The "Also handled by" panel

![The federation panel on an issue](federation_panel.png)

Issues that came from a broker show a panel below the description listing the
other organizations' work orders for the same entity, with status and a link.
The panel loads after the page, so a slow broker never delays the issue page.
It shows only what each organization chose to publish.

## Status updates from other organizations

A subscription with **Federation watch** enabled observes other
organizations' work orders instead of creating issues: when a foreign work
order changes status, a note is added to the local issues that refer to the
same entity ("the work order by nexco-east is now Closed").

To set one up: create a subscription on an NGSI-LD connection, check *Federation
watch*, set the entity filter to type `Task` and the watched attributes to
`progress`, then publish it. A watch subscription always uses the task
vocabulary's context (`https://datamodels.jp/context/task/v1.jsonld`), in
which the work orders that instances emit as `Issue` are named `Task`. The
subscription's own entities never trigger notes (they are recognized by the
instance identifier in their ids), and an unchanged status is not repeated. A
note is only added to issues that the member of the subscription can see or
created.

## Notes

- A `Task` counts as open while its `progress` is `needs-action` or
  `in-process`; notes show the status as open or closed next to the other
  organization's own status name.
- Sibling lookups and the panel use entity queries, which run server-side with
  the connection's stored token.
- Organizations are identified by the instance identifier in the entity id.
- Matching is by entity, not by subtype: a `RoadDamageReport` and a
  `WorkOrder` for the same entity count as the same problem, and the notes
  show the subtype so people can judge.
