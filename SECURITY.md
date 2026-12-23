# Security policy

## Reporting a vulnerability

Please do not report a suspected vulnerability in a public issue, discussion
or pull request.

Use GitHub's private vulnerability reporting: open the **Security** tab of
this repository and choose **Report a vulnerability**. Only you and the
maintainers can see the report.

If you cannot use GitHub, write to
[hello@gtt-project.org](mailto:hello@gtt-project.org).

Please include:

- the plugin version or commit, and the Redmine version;
- the NGSI standard and the broker software, if a broker is involved;
- the roles and permissions of the account you used;
- the steps to reproduce the problem, and what an attacker gains from it.

Please leave out real broker tokens, webhook secrets and API keys.

Problems in Redmine itself or in
[redmine_gtt](https://github.com/gtt-project/redmine_gtt) are best reported to
those projects.

## What the project considers in scope

The [threat model](threat-model.md) describes which inputs the plugin does not
trust, which protections it aims to provide, and which it leaves to the
operator or the broker. It is a **draft**: the maintainers have not confirmed
it yet, and its open questions are listed in section 1.18. Until then it helps
to sort a report, but an unconfirmed statement in it is no reason to reject
one.

If you are not sure whether something is in scope, please report it.
