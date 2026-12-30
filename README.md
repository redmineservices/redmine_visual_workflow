# Redmine Visual Workflow

[![Tests](https://github.com/redmineservices/redmine_visual_workflow/actions/workflows/test.yml/badge.svg)](https://github.com/redmineservices/redmine_visual_workflow/actions/workflows/test.yml)
[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-blue)](LICENSE)

Design issue workflows and field permissions in Redmine. Pick a tracker and a role, connect statuses on a diagram, then switch to a matrix to check the details. Both views share the same draft.

**0.2.0-pre.1 · Preview** · [Redmine Services](https://redmineservices.com) · English, French and Spanish

![Feature workflow for the Developer role](doc/diagram.png)

## What you can do

- Start a workflow from **New issue** or edit an existing role’s transitions. Add several destinations together, drag connections between cards, or select an arrow to remove it.
- Switch between general, author and assignee rules. Use the transition matrix for dense workflows.
- See which fields have rules, filter by status, apply one rule to multiple fields, or copy field permissions between statuses.
- Browse active projects and roles using a tracker. Check the estimated project list before committing changes.
- Undo and redo edits, then review and save transitions and field permissions together. The server receives only the changes and rejects outdated drafts.
- Copy a complete workflow between tracker and role combinations with a separate confirmation.

**Scope matters.** Redmine stores rules by tracker and role. A project is a way to find the workflow. Saving affects every project using that combination, including future projects. Copying a whole workflow replaces the destination's transitions and field permissions.

## Install

Test on a staging instance with a current database backup. This preview targets Redmine 6.0, 6.1 and 7.0. Use the Ruby and database versions supported by your Redmine installation, and a current browser with JavaScript enabled.

1. Download the ZIP or tarball and the checksum file from [Releases](https://github.com/redmineservices/redmine_visual_workflow/releases). Verify your download.
2. Extract into the Redmine `plugins/` directory. The file `plugins/redmine_visual_workflow/init.rb` must exist directly at that path. If using a GitHub auto-generated source archive, rename the versioned folder.
3. Restart or reload Redmine using your normal deployment procedure. If you precompile assets as part of your deployment, rebuild them first.
4. Sign in as an administrator. Open **Administration → Visual Workflow (Preview)**, choose a tracker and select **By role**.

Example from the Redmine root, with the ZIP and checksum file in the same download directory:

```sh
(cd /path/to/downloads && sha256sum --ignore-missing -c redmine_visual_workflow-0.2.0-pre.1.sha256)
unzip /path/to/downloads/redmine_visual_workflow-0.2.0-pre.1.zip -d plugins/
```

The plugin adds no gems, migrations or external services. It leaves the built-in Workflow screens available and uses Redmine's workflow tables. Install only one copy. Keep old versions outside `plugins/`.

## Field permissions

Click a count to see the statuses behind it. Use **Edit** for a single field, **Bulk edit** for several fields or **Field matrix** to compare statuses. Clicking **Fields** on a diagram card opens the same rules for one status.

![Configured field permissions](doc/permissions.png)

## Upgrade or remove

Back up the database. Move the old plugin directory outside `plugins/`, extract the new one if upgrading, rebuild assets if applicable and restart Redmine. Removing the plugin leaves saved rules in Redmine. To reverse a saved edit, change the rules again or use the appropriate database backup. There is no built-in version history.

## Compatibility and support

See [verification and limitations](doc/compatibility.md), the [administrator guide](doc/guide.md) and [release notes](CHANGELOG.md). Report reproducible issues with anonymized examples on [GitHub](https://github.com/redmineservices/redmine_visual_workflow/issues). Use the [private reporting process](SECURITY.md) for security issues.

Distributed under the [GNU GPL version 3 or later](LICENSE). See [NOTICE](NOTICE).


## Redmine Services

[View the screenshot and usage example](https://www.redmineservices.com/en/plugins/visual-workflow.html). For help with mapping transitions and reviewing field permissions across roles, [contact Redmine Services](https://www.redmineservices.com/en/plugins/visual-workflow.html#contact).
