# Contributing

Use a clean checkout of Redmine 6.0 or 6.1. Place the plugin at `plugins/redmine_visual_workflow`. Do not reuse a live database. Redmine's test framework resets data.

From the Redmine root, with an isolated test database:

```sh
cp plugins/redmine_visual_workflow/.github/sqlite3.yml config/database.yml
bundle install
export RAILS_ENV=test REDMINE_LANG=en
bundle exec rake db:migrate redmine:plugins:migrate
bundle exec rake redmine:plugins:test NAME=redmine_visual_workflow
```

The example overwrites the database configuration in the clean test checkout. The MySQL and PostgreSQL examples are intended only for ephemeral CI services. See the [test workflow](.github/workflows/test.yml).

For UI changes, use sample data. Check keyboard navigation, the diagram, the matrix, the field editor, undo/redo and the final change summary. Verify saved values in both native Redmine screens. Keep English, French and Spanish locale keys in sync. Add regression tests and avoid production data in issues or screenshots.

## Release procedure

1. Update the version in `init.rb`, changelog and installation examples. Run all six CI jobs.
2. Run `script/package` in a clean checkout on Linux. It writes versioned ZIP, tar.gz and SHA-256 files to `../releases`. The plugin directory is the only archive root.
3. Test archive extraction on a fresh instance. Confirm the admin menu entry and native workflow screens.
4. Tag the tested revision with a leading `v` and the plugin version. Upload both archives and the checksum file to a GitHub prerelease while the plugin is in preview. The packaging workflow creates artifacts only.
5. Check release links and use [REDMINE_ORG.textile](REDMINE_ORG.textile) for the plugin directory.
