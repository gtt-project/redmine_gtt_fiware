# Threat model: questions and answers

The draft of the [threat model](../threat-model.md) asked 12 questions. The
maintainer (Daniel Kastl) accepted every proposed answer in 2026-12. The claims
they cover carry *(maintainer, 2026-12)* in the model. Section numbers refer to
the model. A possible improvement named in an answer is not a promise.

## Wave 1: roles, scope, side effects and reporting

- **Q1**: We believe administrators, the server operator and the broker operator are trusted, and that everyone who can write an entity is not. The broker itself, the maintenance scripts, the tests and the workflows are outside this model.
  - Answer: yes, as stated.
  - Applied in: §1.3, §1.9 and §1.10
- **Q2**: We believe *Manage Subscriptions* is a position of trust: its holder may choose any project member as the author and any connection of the instance. The alternative is to claim limits in §1.11 and build them, for example a list of projects per connection.
  - Answer: accept both as stated limits (§1.12), and keep project limits for connections as a possible feature.
  - Applied in: §1.7, §1.10, §1.12 `per-project-connections` and `limits-on-member-choice`, §1.13
- **Q3**: We believe the plugin starts no process, evaluates no text as code, reads no environment variable, writes no file except a temporary download, and calls only configured brokers and allowed attachment hosts. Its log lines may contain entity ids, URLs and error answers of a broker.
  - Answer: yes to all.
  - Applied in: §1.5, §1.7 and §1.8
- **Q10**: How should a security report reach the maintainers? The organization's policy names GitHub private vulnerability reporting, which is switched on for this repository, with hello@gtt-project.org as the fallback. The new `SECURITY.md` repeats that.
  - Answer: keep both channels.
  - Applied in: §1.1 and `SECURITY.md`

## Wave 2: brokers, transport and input

- **Q4**: We believe (a) a broker URL may point to an internal address, because the administrator chooses it, and (b) the size of a broker's answer is not limited. For (b) the alternative is a size limit as a property.
  - Answer: (a) yes; (b) state it as a limit, and treat a size limit as a possible improvement.
  - Applied in: §1.7, §1.12 and §1.13
- **Q5**: We believe plain `http` broker URLs are supported for private networks, and that `https` is the operator's duty. The alternative is to mark `http` as unsupported in §1.6.
  - Answer: supported, with the duty in §1.13.
  - Applied in: §1.6, §1.8, §1.12 and §1.13
- **Q6**: We believe (a) templates and entity values are data and never run, which should be a security-critical property, and (b) Redmine's own validation covers odd numbers in typed fields. We also believe the rows marked not applicable in §1.7 are right.
  - Answer: (a) yes, make `templates-are-data` security-critical; (b) yes, leave numbers to Redmine as a limit in §1.12.
  - Applied in: §1.7 and §1.11
- **Q7**: We believe entity content is stored as it arrives, and that Redmine's escaping and formatting protect the reader. The plugin promises neither the truth of an entity nor its harmlessness in other programs.
  - Answer: yes, as stated limits.
  - Applied in: §1.7, §1.8, §1.12, §1.13 and §1.14

## Wave 3: load, repetition and upkeep

- **Q8**: We believe body size, nesting, entity count and request rate are limited in front of Redmine and not by the plugin. The alternative is a fixed limit on entities per notification as a property.
  - Answer: state it as a limit in §1.12.
  - Applied in: §1.7, §1.12 and §1.13
- **Q9**: With a threshold above 0, version 4.0.0 creates one issue for simultaneous deliveries, and it handles each entity of a notification on its own. The model lists both as properties. What should hold for the rest: (a) deliveries that arrive after the subscription was changed: a deleted subscription is refused and the stored member, module and mapping decide, but the stored status and expiry are not checked again on delivery; (b) a failed attachment is skipped and the issue is saved; (c) a 200 answer does not mean that every entity became an issue; (d) is an equal response time for existing and missing records a goal?
  - Answer: (a) stated limit, and checking the status on delivery is a possible improvement; (b) and (c) yes, as they are; (d) no, a stated limit.
  - Applied in: §1.5, §1.7, §1.8 and §1.12
- **Q12**: Which guarantees should hold towards the broker: (a) a failed call is tried again, also a removal, (b) two people publishing at once create one subscription, (c) editing or deleting a published subscription also changes it on the broker, (d) a connection and its tracker mappings are saved together, (e) the later of two simultaneous saves of an issue decides what is on the broker?
  - Answer: (a) and (b) stated limits for now, except that the removal of a private issue is tried again at its next update; (c), (d) and (e) possible improvements, and stated limits until then.
  - Applied in: §1.7 and §1.12
- **Q11**: Who keeps the model current? We propose that the maintainer binds it again at each release, and that a pull request that changes an entry point, a permission or an outbound call updates it.
  - Answer: yes.
  - Applied in: §1.16
