# frozen_string_literal: true

require File.expand_path('test/test_helper', Dir.pwd)

class VisualWorkflowsControllerTest < Redmine::ControllerTest
  def setup
    User.current = nil
    @request.session[:user_id] = 1
    @tracker = Tracker.find(1)
    WorkflowTransition.where(tracker_id: @tracker.id).delete_all
  end

  def transition(role_id, from, to, flags = {})
    WorkflowTransition.create!({tracker_id: @tracker.id, role_id: role_id,
                                old_status_id: from, new_status_id: to}.merge(flags))
  end

  def overview
    RedmineVisualWorkflow::Overview.new(@tracker)
  end

  def review_token(params)
    post :review_setup, params: {tracker_id: 1}.merge(params)
    assert_response :success
    css_select('input[name=confirmation]').first['value']
  end

  def test_start_then_edit
    get :index, params: {tracker_id: 1, task: 'new'}
    assert_select '#role_id option[value="1"]'
    assert_select 'input[name=start]'
    permissions = WorkflowPermission.where(tracker_id: 1, role_id: 1).ids
    get :index, params: {tracker_id: 1, role_id: 1, view: 'roles', start: '1'}
    body = {tracker_id: '1', role_id: '1', revision: editor_config['revision'],
            changes: [[0, 1, 'always', true], [0, 2, 'always', true]]}
    patch :save_changes, params: body, as: :json, format: :html
    assert_response :success
    assert_equal [1, 2], WorkflowTransition.where(tracker_id: 1, role_id: 1, old_status_id: 0).order(:new_status_id).pluck(:new_status_id)
    assert_equal permissions, WorkflowPermission.where(tracker_id: 1, role_id: 1).ids
    patch :save_changes, params: body, as: :json, format: :html
    assert_response 409
    get :index, params: {tracker_id: 1, task: 'edit'}
    assert_select '#role_id option[value="1"]'
    get :index, params: {tracker_id: 1, task: 'new'}
    assert_select '#role_id option[value="1"]', 0
  end

  def test_copy_requires_overwrite_and_copies_fields_and_conditions
    transition(1, 1, 2, author: true)
    old = transition(2, 2, 3)
    WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: 'description', rule: 'required')
    token = review_token(task: 'copy', source_id: 1, source_role_id: 1, role_id: 2)
    assert_select 'input[name=replace]'
    post :apply_setup, params: {tracker_id: 1, confirmation: token}
    assert_response 409
    assert WorkflowTransition.exists?(old.id)
    post :apply_setup, params: {tracker_id: 1, confirmation: token, replace: '1'}
    assert_response :redirect
    assert_not WorkflowTransition.exists?(old.id)
    [1, 2].each do |role|
      assert WorkflowTransition.exists?(tracker_id: 1, role_id: role, old_status_id: 1, new_status_id: 2, author: true)
      assert WorkflowPermission.exists?(tracker_id: 1, role_id: role, field_name: 'description', rule: 'required')
    end
  end

  def test_copy_rechecks_both_sides
    transition(1, 1, 2)
    options = {task: 'copy', source_id: 1, source_role_id: 1, role_id: 2}
    post :review_setup, params: options.merge(tracker_id: 1, role_id: 1)
    assert_response :redirect
    [1, 2].each do |role|
      token = review_token(options)
      transition(role, 2, 3)
      post :apply_setup, params: {tracker_id: 1, confirmation: token, replace: '1'}
      assert_response 409
      assert_not WorkflowTransition.exists?(tracker_id: 1, role_id: 2, new_status_id: 2)
    end
  end

  def test_copy_rejects_fields_not_enabled_on_the_target
    transition(1, 0, 1)
    WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: '999999', rule: 'readonly')
    assert_no_difference 'WorkflowRule.count' do
      post :review_setup, params: {task: 'copy', source_id: 1, source_role_id: 1, tracker_id: 2, role_id: 2}
      assert_response :redirect
      assert_equal I18n.t(:avw_incompatible), flash[:error]
    end
  end

  def test_rejects_edited_copy_token
    transition(1, 0, 2)
    token = review_token(task: 'copy', source_id: 1, source_role_id: 1, role_id: 2)
    assert_no_difference 'WorkflowRule.count' do
      post :apply_setup, params: {tracker_id: 1, confirmation: token + 'x', replace: '1'}
      assert_response :conflict
    end
  end

  def test_copy_into_an_empty_tracker
    transition(1, 0, 2)
    WorkflowRule.where(tracker_id: 2, role_id: 2).delete_all
    token = review_token(task: 'copy', tracker_id: 2, source_id: 1, source_role_id: 1, role_id: 2)
    assert_select 'input[name=replace]', 0
    post :apply_setup, params: {tracker_id: 2, confirmation: token}
    assert_response :redirect
    assert WorkflowTransition.exists?(tracker_id: 2, role_id: 2, old_status_id: 0, new_status_id: 2)
  end

  def test_locales_expose_the_same_editor_keys
    locale_keys = %w[en es fr].map do |lang|
      path = File.expand_path("../../config/locales/#{lang}.yml", __dir__)
      entries = YAML.safe_load_file(path).fetch(lang)
      [entries.keys.sort, entries.fetch('avw_fields_ui').keys.sort]
    end
    assert_equal locale_keys.first, locale_keys[1]
    assert_equal locale_keys.first, locale_keys[2]
  end

  def test_selection_and_empty_tracker
    get :index
    assert_response :success
    assert_select '#avw_tracker'
    assert_select '#avw table', 0
    get :index, params: {tracker_id: @tracker.id, view: 'roles'}
    assert_response :success
    assert_select '#avw .nodata'
    get :index, params: {tracker_id: 'invalid'}
    assert_response :not_found
  end

  def test_requires_admin
    @request.session[:user_id] = 2
    get :index, params: {tracker_id: @tracker.id, view: 'roles'}
    assert_response :forbidden
  end

  def test_unique_statuses_and_roles_including_conditional_rules
    transition(1, 0, 1)
    transition(1, 1, 2, author: true)
    transition(2, 2, 3, assignee: true)
    transition(2, 4, 4)
    result = overview
    assert_equal [1, 2, 3], result.statuses.map(&:id).sort
    assert_equal [1, 2], result.statuses_for(Role.find(1)).map(&:id).sort
    assert_equal [2, 3], result.statuses_for(Role.find(2)).map(&:id).sort
    get :index, params: {tracker_id: @tracker.id, view: 'roles'}
    assert_response :success
    assert_select '#avw tbody tr', 2
    assert_select '#avw-statuses li', 3
    assert_select '#avw tbody button[data-kind=projects]', 2
  end

  def test_default_project_view_and_members
    transition(1, 1, 2)
    transition(2, 1, 3)
    get :index, params: {tracker_id: 1}
    assert_response :success
    assert_select 'a[aria-current=page]', text: 'By project'
    assert_select 'tbody tr td a', text: 'eCookbook'
    get :index, params: {tracker_id: 1, project_id: 1}
    assert_response :success
    assert_select 'tbody tr', 2
    get :users, params: {tracker_id: 1, project_id: 1, role_id: 1}
    assert_response :success
    assert_select 'a[href=?]', '/users/2'
    assert_select 'a[href=?]', '/users/3', 0
    get :index, params: {tracker_id: 1, project_id: 1, role_id: 1, from: 1}
    assert_response :success
    assert_select '#wf', 1
  end

  def test_role_opens_full_map_in_both_views_and_filters_conditional_rules
    transition(1, 0, 1)
    transition(1, 1, 2)
    transition(1, 1, 2, author: true)
    transition(1, 2, 3, assignee: true)
    transition(2, 2, 4)
    args = {tracker_id: 1, role_id: 1}
    [{view: 'roles'}, {project_id: 1}].each do |context|
      get :index, params: args.merge(context)
      assert_response :success
      assert_select '#wf'
      assert_select '#wf-graph'
      assert_select '#wf-grid'
      assert_equal 4, editor_config['edges'].size
    end
    get :index, params: args.merge(view: 'roles', layer: 'assignee')
    assert_equal 'assignee', editor_config['layer']
    get :index, params: args.merge(view: 'roles', display: 'state')
    assert_select '#wf-add'
  end

  def editor_config
    JSON.parse(css_select('#wf').first['data-config'])
  end

  def test_bulk_changes_and_stale_editor
    transition(1, 1, 2, author: true, assignee: true)
    transition(2, 1, 2)
    args = {tracker_id: '1', role_id: '1'}
    get :index, params: args.merge(view: 'roles')
    revision = editor_config['revision']
    changes = [[0, 1, 'always', true], [1, 2, 'always', true], [1, 2, 'author', false], [2, 3, 'author', true]]
    patch :save_changes, params: args.merge(revision: revision, changes: changes), as: :json, format: :html
    assert_response :success
    assert_equal [[0,1,'always'], [1,2,'always'], [1,2,'assignee'], [2,3,'author']],
                 RedmineVisualWorkflow::Editor.new(@tracker, Role.find(1), overview).edges.to_a.sort
    assert WorkflowTransition.exists?(role_id: 2, tracker_id: 1, old_status_id: 1, new_status_id: 2)
    patch :save_changes, params: args.merge(revision: revision, changes: changes), as: :json, format: :html
    assert_response :conflict
  end

  def test_start_from_empty_and_reject_bad_batch
    args = {tracker_id: '1', role_id: '1'}
    get :index, params: args.merge(view: 'roles', start: '1')
    assert_response :success
    body = args.merge(revision: editor_config['revision'])
    changes = [[0, 1, 'always', true], [1, 2, 'always', true]]
    assert_no_difference 'WorkflowTransition.count' do
      patch :save_changes, params: body.merge(changes: changes + [[1,1,'always',true]]), as: :json, format: :html
      assert_response 422
    end
    assert_difference 'WorkflowTransition.count', 2 do
      patch :save_changes, params: body.merge(changes: changes), as: :json, format: :html
      assert_response :success
    end
    @request.session[:user_id] = 2
    patch :save_changes, params: body.merge(changes: changes), as: :json, format: :html
    assert_response :forbidden
  end

  def test_batch_is_atomic_and_keeps_field_permissions
    transition(1, 0, 1)
    permission = WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: 'subject', rule: 'required')
    args = {tracker_id: '1', role_id: '1'}
    get :index, params: args.merge(view: 'roles')
    changes = [[0, 1, 'always', false], [1, 2, 'author', true], [1, 2, 'assignee', true]]
    data = args.merge(revision: editor_config['revision'], changes: changes)
    WorkflowTransition.stubs(:replace_transitions).with do |*|
      WorkflowTransition.where(tracker_id: 1, role_id: 1).delete_all
      true
    end.returns(nil)
    patch :save_changes, params: data, as: :json, format: :html
    assert_response 422
    assert WorkflowTransition.exists?(tracker_id: 1, role_id: 1, old_status_id: 0, new_status_id: 1)
    WorkflowTransition.unstub(:replace_transitions)
    patch :save_changes, params: data, as: :json, format: :html
    assert_response :success
    assert WorkflowTransition.exists?(tracker_id: 1, role_id: 1, author: true, assignee: true)
    assert_equal 'required', permission.reload.rule
  end

  def field_payload
    transition(1, 0, 1)
    args = {tracker_id: '1', role_id: '1'}
    get :index, params: args.merge(view: 'roles', display: 'fields')
    assert_response :success
    assert_select '#wf-fields'
    assert_equal 'fields', editor_config['display']
    args.merge(revision: editor_config['revision'], changes: [], display: 'fields')
  end

  def test_field_permissions_only_save_keeps_unrelated_rules
    retained = WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 3, field_name: 'subject', rule: 'readonly')
    other = WorkflowPermission.create!(tracker_id: 1, role_id: 2, old_status_id: 1, field_name: 'subject', rule: 'readonly')
    args = field_payload
    assert_equal 'readonly', editor_config['rules']['subject']['3']
    assert_no_difference 'WorkflowTransition.count' do
      patch :save_changes, params: args.merge(field_changes: [[1,'subject','readonly']]), as: :json, format: :html
      assert_response :success
    end
    assert_includes response.parsed_body['location'], 'display=fields'
    assert WorkflowPermission.exists?(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: 'subject', rule: 'readonly')
    assert_equal 'readonly', retained.reload.rule
    assert_equal 'readonly', other.reload.rule
  end

  def test_combined_workflow_update
    existing = WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: 'subject', rule: 'readonly')
    args = field_payload
    field = editor_config['fields'].find { |_,meta| meta['custom'] && !meta['hidden'] && !meta['required'] }.first
    patch :save_changes, params: args.merge(changes: [[1,2,'always',true]], field_changes: [[1,'subject',''],[2,field,'required']]), as: :json, format: :html
    assert_response :success
    assert_not WorkflowPermission.exists?(existing.id)
    assert WorkflowPermission.exists?(tracker_id: 1, role_id: 1, old_status_id: 2, field_name: field, rule: 'required')
    assert WorkflowTransition.exists?(tracker_id: 1, role_id: 1, old_status_id: 1, new_status_id: 2)
  end

  def test_field_rules_are_validated_and_checked_for_staleness
    args = field_payload.merge(changes: [[1,2,'always',true]])
    [[1,'subject','required'],[0,'subject','readonly'],[1,'999999','required'],[1,'subject','unknown']].each do |bad|
      patch :save_changes, params: args.merge(field_changes: [bad]), as: :json, format: :html
      assert_response 422
    end
    WorkflowPermission.create!(tracker_id: 1, role_id: 1, old_status_id: 1, field_name: 'subject', rule: 'readonly')
    patch :save_changes, params: args, as: :json, format: :html
    assert_response :conflict
    assert_not WorkflowTransition.exists?(tracker_id: 1, role_id: 1, old_status_id: 1, new_status_id: 2)
  end

  def test_hidden_custom_field_cannot_be_modified
    field = IssueCustomField.find(1)
    field.update_column(:visible, false)
    field.roles.clear
    args = field_payload
    assert editor_config['fields'][field.id.to_s]['hidden']
    patch :save_changes, params: args.merge(field_changes: [[1, field.id.to_s, 'readonly']]), as: :json, format: :html
    assert_response 422
  end

  def test_transition_failure_rolls_back_field_edits
    args = field_payload
    WorkflowTransition.stubs(:replace_transitions).returns(nil)
    assert_no_difference 'WorkflowPermission.count' do
      patch :save_changes, params: args.merge(changes: [[1,2,'always',true]], field_changes: [[1,'subject','readonly']]), as: :json, format: :html
      assert_response 422
    end
  end

  def test_rejects_an_invalid_project_and_non_admin_writes
    transition(1, 1, 2)
    get :users, params: {tracker_id: 1, project_id: 99999, role_id: 1}
    assert_response :not_found
    @request.session[:user_id] = 2
    patch :save_changes, params: {tracker_id: 1, view: 'roles', role_id: 1, from: 1, to: 2}
    assert_response :forbidden
  end

  def test_project_memberships_and_tracker_scope
    transition(1, 1, 2)
    role = Role.find(1)
    MemberRole.create!(member_id: 2, role_id: 1)
    assert_equal 1, overview.projects_for(role).count { |project| project.id == 1 }
    Project.find(1).update_column(:status, Project::STATUS_CLOSED)
    refute_includes overview.projects_for(role).map(&:id), 1
    role.set_permission_trackers(:edit_issues, [2])
    role.save!
    assert_empty overview.projects
  end

  def test_non_member_role_and_explicit_public_project_override
    transition(4, 0, 1)
    transition(3, 0, 1)
    project = Project.find(1)
    assert_includes overview.projects_for(Role.non_member), project
    Member.create!(project: project, principal: GroupNonMember.find(12), roles: [Role.find(3)])
    result = overview
    refute_includes result.projects_for(Role.non_member), project
    assert_includes result.projects_for(Role.find(3)), project
  end

  def test_tracker_and_module_are_both_required
    transition(1, 0, 1)
    project = Project.find(1)
    assert_includes overview.projects, project
    project.trackers.delete(@tracker)
    refute_includes overview.projects, project
    project.trackers << @tracker
    project.enabled_modules.where(name: 'issue_tracking').delete_all
    refute_includes overview.projects, project
  end

  def test_badges_are_stable_across_trackers_and_disambiguate_initials
    Role.find(1).update_column(:name, 'First Role')
    Role.find(2).update_column(:name, 'Field Reader')
    first = overview
    second = RedmineVisualWorkflow::Overview.new(Tracker.find(2))
    refute_equal first.initials[1], first.initials[2]
    assert_equal first.initials[1], second.initials[1]
    assert_equal first.hue(Role.find(1)), second.hue(Role.find(1))
  end
end

class VisualWorkflowAdministrationTest < Redmine::ControllerTest
  tests AdminController

  def test_visual_workflow_menu_translations
    item = Redmine::MenuManager.items(:admin_menu).children.find { |entry| entry.name == :visual_workflows }
    {en: 'Preview', fr: 'Aperçu', es: 'Vista previa'}.each do |language, label|
      I18n.with_locale(language) { assert_equal "Visual Workflow (#{label})", item.caption }
    end
  end

  def test_separate_admin_menu_entry
    @request.session[:user_id] = 1
    get :index
    assert_response :success
    assert_select '#admin-menu a[href=?]', '/admin/visual_workflows', text: 'Visual Workflow (Preview)', count: 1
    assert_select '#admin-menu a[href=?]', edit_workflows_path, 1
  end
end

class NativeWorkflowIsolationTest < Redmine::ControllerTest
  tests WorkflowsController

  def test_native_pages_have_no_visual_workflow_injections
    @request.session[:user_id] = 1
    %i[edit permissions].each do |action|
      get action, params: {tracker_id: ['1'], role_id: ['1']}
      assert_response :success
      assert_select '#avw-link, #avw-limit, #avw', 0
      assert_select '#content .tabs a[href*="visual_workflows"]', 0
      assert_select 'script[src*="native_workflow_guard"]', 0
      assert_select '#workflow_form' if action == :edit
    end
  end
end
