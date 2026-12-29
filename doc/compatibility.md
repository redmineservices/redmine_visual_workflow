# Verification and limitations

## Preview 0.2.0-pre.1

The local compatibility run used Ruby 3.2.8, Rails 7.2.3.1 (Redmine 6) or 8.1.4.1 (Redmine 7) and Redmine with no other plugins installed. Each cell represents a separate run of 28 tests and 168 assertions. No tests were skipped.

| Redmine version | SQLite | MySQL 8.0.44 | PostgreSQL 16.16 |
| --- | --- | --- | --- |
| 6.0.10 | Passed | Passed | Passed |
| 6.1.3 | Passed | Passed | Passed |
| 7.0.4 | Passed | Passed | Passed |

Browser checks used separate Redmine 6.1.3 and 7.0.4 instances with sample data. An administrator added a transition and a required field in one save. The change was read back from both native Redmine screens.

The GitHub workflow targets the Redmine 6 release tags. Check its results for your revision. The test matrix does not certify every patch, database configuration, browser, theme or plugin combination.

## Operational notes

- Try a representative workflow in staging. Editing is restricted to administrators. Normal issue handling remains in Redmine.
- Each save sends the transition and permission differences in one request. A large bulk operation can still exceed proxy limits or time out. No maximum workflow size has been benchmarked.
- Conflicting changes detected since opening the editor require a reload. Coordinate administrators when also using other tools that write workflow rules.
- The editor relies on Redmine model methods. Run the tests after a Redmine upgrade. No support is claimed for Redmine 7 or older major versions.
- Layout uses browser storage when available. Moving cards does not save workflow data. Dense diagrams can be hard to read, so use the matrix for large graphs.
- Project counts are estimates. Check actual access with a representative user, especially when users have multiple roles or custom fields have project-specific visibility.
- There is no permanent audit log, saved draft, automatic merge or rollback button. Always back up the database before deployments and wide changes.
