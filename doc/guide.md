# Administrator guide

## First workflow

1. Open **Administration → Visual Workflow (Preview)** and select **New workflow**.
2. Pick the tracker and a role without transitions, then open the editor. Roles that already have transitions are available under **Edit workflow**.
3. Click **+** on **New issue**. Select one or more existing issue statuses and add them. Create missing statuses in Redmine's **Issue statuses** administration page first.
4. On another card, click **+** to add several destinations, or drag **+** to an existing destination. Drag the card itself to rearrange it.
5. Check the matrix, then choose **Save changes**. Read the additions, removals and project list before confirming.

Unconnected cards are part of the current draft. They disappear on reload. Layout positions are stored in the browser per tracker and role. They do not change another administrator's layout.

## Transition matrix

Rows represent the current status. Columns represent the permitted destination. A tick enables a transition. The **New issue** row sets allowed starting statuses. Click a row label to toggle all its available destinations. Check the change count before saving.

![Transition matrix](matrix.png)

Large workflows open in the matrix automatically. The diagram and matrix show the currently selected rule group. **Author** and **Assignee** are additional permissions. General rules still apply. Use the group selector to review each group.

## Permissions

**Fields permissions** initially lists fields with rules for statuses used by the tracker. This can include statuses from other roles. Counts are per field and rule. To see the complete catalog choose **All fields**.

- **No rule** clears the workflow override. Other Redmine restrictions can still apply.
- **Read-only** prevents editing under this rule.
- **Required** makes the field mandatory under this rule. Fields already required by configuration do not offer a second required flag.
- Hidden custom fields cannot be edited for that role. A project may further limit which fields are available.

For example, to require a due date at resolution, choose **Configure field → Due date**, search for **Resolved**, choose **Required** on that row and apply. **Apply to all results** changes every matching row, including those outside the visible scroll area. Apply updates the draft. Save commits the draft.

**Bulk edit** sets one rule for selected fields and statuses. Hidden fields and incompatible rules are skipped. **Copy permissions** replaces editable field rules in the chosen destinations, including clearing a destination when the source has no rule. Check the changes before saving. The field matrix displays up to 16 statuses per page.

**Rules outside used statuses** shows rules attached to existing statuses outside the tracker's current transitions. Removing a transition does not delete field rules. Database records pointing at deleted statuses or fields are not editable here.

## Projects and copies

The project list considers active projects with issue tracking, tracker availability, role assignments and relevant tracker permissions. It is an estimate. It is not a simulation of a particular user's effective access across several roles. Redmine remains responsible for effective permissions.

**Copy workflow** is a separate operation. Choose the destination tracker, source tracker and role, and destination role. Compare before and after. An existing destination requires an explicit overwrite confirmation. The copy includes transitions, author and assignee conditions and field permissions. The plugin refuses incompatible copies, including those referring to unavailable fields or deleted statuses. Correct the source or destination configuration first. The confirmation expires after 15 minutes.

## Recovering from errors

- If the editor reports a concurrent change, record your intended edits, reload the page, compare the current rules and reapply them. There is no automatic merge.
- If a request times out, inspect the saved configuration before retrying. For very large bulk edits, test smaller groups on staging.
- If the editor is missing, verify administrator access, the directory name and plugin registration in Administration → Plugins. Rebuild stale assets and restart the application.
- A saved change is visible from Redmine's original Workflow screen. Undo and redo apply only to the current draft.
