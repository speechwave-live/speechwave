# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to the actual label strings used in this repo's issue tracker.

| Label in mattpocock/skills | Label in our tracker | Meaning                                  |
| -------------------------- | -------------------- | ---------------------------------------- |
| `needs-triage`             | `needs-triage`       | Maintainer needs to evaluate this issue  |
| `needs-info`               | `needs-info`         | Waiting on reporter for more information |
| `ready-for-agent`          | `ready-for-agent`    | Fully specified, ready for an AFK agent  |
| `ready-for-human`          | `ready-for-human`    | Requires human implementation            |
| `wontfix`                  | `wontfix`            | Will not be actioned                     |

When a skill mentions a role (e.g. "apply the AFK-ready triage label"), use the corresponding label string from this table.

Edit the "Label in our tracker" column to match whatever vocabulary you actually use.

## Additional labels

These labels are specific to this repo and don't map to a canonical role. They sit alongside a triage label rather than replacing it.

| Label                | Meaning                                                                                                                                      |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `blocked-on-release` | Don't start until the next release ships. The issue keeps its triage label, so a `ready-for-agent` issue can also be `blocked-on-release`. |

Rules for agents:

- Skip any issue labeled `blocked-on-release` when picking up `ready-for-agent` work, even if it is otherwise fully specified.
- When applying the label, add a comment that says why the issue has to wait, such as "needs API v2 clients to migrate first".
- The label also exists in the Chrome extension repo, for extension work that waits on a server release. The extension repo has its own copy of these rules in `docs/agents/triage-labels.md`.
- After a release ships, list the blocked issues in both repos with `gh issue list --label blocked-on-release` (add `--repo speechwave-live/chrome-extension` for the extension), remove the label from each one that's now unblocked, and re-check its triage label in case the release changed the plan.
